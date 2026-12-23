import SwiftUI

/// Presentation only: ETA and route selection continue to use RoadRouteETA.
private struct TrafficCongestion: Identifiable {
    let id: String
    var start: Double
    var end: Double
    var colorHex: UInt32
    var travelTime: Double?
    var delay: Double?

    var title: String {
        colorHex == RouteColorPalette.trafficModerate ? "Spowolniony ruch" : "Korek"
    }
}

private struct RouteCongestionSummary {
    var congestion: [TrafficCongestion] = []
    var routeDelay: Double?
    var hasClosure = false
    var partiallyMeasured = true

    static func make(route: NavigationRoute, from start: Double,
                     traffic: TrafficSnapshot?, now: Date) -> Self {
        guard let traffic, (-5...240).contains(now.timeIntervalSince(traffic.updatedAt)) else { return Self() }
        let geometry = RouteProgressGeometry(route)
        let lower = min(geometry.length, max(0, start))
        let colors: Set<UInt32> = [RouteColorPalette.trafficModerate, RouteColorPalette.trafficSlow,
                                  RouteColorPalette.trafficHeavy, RouteColorPalette.trafficStationary]
        func fresh(_ segment: RouteTrafficSegment) -> Bool {
            segment.routeID == route.id && segment.startDistance.isFinite && segment.endDistance.isFinite &&
                segment.endDistance > max(lower, segment.startDistance) &&
                (-5...240).contains(now.timeIntervalSince(segment.measuredAt ?? traffic.updatedAt))
        }
        let measured = traffic.routeFlowSegments.filter(fresh)
        func grouped(_ segments: [RouteTrafficSegment], measured: Bool) -> [TrafficCongestion] {
            var result: [TrafficCongestion] = []
            var cursor = lower
            for segment in segments.sorted(by: { $0.startDistance < $1.startDistance }) {
                let a = max(cursor, segment.startDistance), b = min(geometry.length, segment.endDistance)
                guard b > a else { continue }
                cursor = b
                guard !segment.isRoadClosure, colors.contains(segment.colorHex) else { continue }
                let duration: Double?
                let delay: Double?
                if measured, let speed = segment.currentSpeedKph, speed.isFinite, speed > 0,
                   let freeSpeed = segment.freeFlowSpeedKph, freeSpeed.isFinite, freeSpeed > 0 {
                    let measuredTime = (b - a) / (speed / 3.6)
                    duration = measuredTime
                    delay = max(0, measuredTime - (b - a) / (freeSpeed / 3.6))
                } else {
                    // A stopped flow or a color alone cannot predict when traffic starts moving.
                    duration = nil
                    delay = nil
                }
                if let last = result.last, a <= last.end + 1 {
                    let index = result.count - 1
                    result[index].end = b
                    if last.colorHex == RouteColorPalette.trafficModerate ||
                        segment.colorHex == RouteColorPalette.trafficHeavy {
                        result[index].colorHex = segment.colorHex
                    }
                    result[index].travelTime = last.travelTime.flatMap { t in duration.map { t + $0 } }
                    result[index].delay = last.delay.flatMap { t in delay.map { t + $0 } }
                } else {
                    result.append(TrafficCongestion(id: segment.id, start: a, end: b,
                        colorHex: segment.colorHex, travelTime: duration, delay: delay))
                }
            }
            return result
        }
        let confirmed = grouped(measured, measured: true)
        // Display geometry has a looser road match. It can explain a color, never supply times.
        let displayOnly = grouped(traffic.routeColorSegments.filter(fresh), measured: false).filter { display in
            !confirmed.contains { $0.start < display.end && $0.end > display.start }
        }
        let incidents = traffic.incidentDataAvailable ? traffic.incidents.filter {
            (-5...RouteTrafficMonitor.incidentLifetime).contains(now.timeIntervalSince($0.observedAt ?? traffic.updatedAt)) &&
                RouteTrafficMonitor.incidentProjection($0, geometry: geometry, route: route, at: now)
                    .map { $0.alongRoute > lower + 40 } == true
        } : []
        let prepared = RoadRouteETA.PreparedRoute(route, geometry: geometry)
        let eta = RoadRouteETA.estimate(route, prepared: prepared, from: lower, traffic: traffic)
        let base = RoadRouteETA.estimate(route, prepared: prepared, from: lower, traffic: nil)
        let coverage = TrafficCoverage.measure(route: route, from: lower, traffic: traffic, now: now, geometry: geometry)
        let stoppedFlow = measured.contains { !$0.isRoadClosure && $0.currentSpeedKph == 0 }
        return Self(congestion: (confirmed + displayOnly).sorted { $0.start < $1.start },
            routeDelay: eta.isFinite && !stoppedFlow && (coverage.freshDistance > 0 || incidents.contains { ($0.routingDelaySeconds ?? 0) > 0 })
                ? max(0, eta - base) : nil,
            hasClosure: !eta.isFinite, partiallyMeasured: coverage.routeFraction < 0.99)
    }
}

/// Podsumowanie wymaga przejścia całej trasy, a panel odświeża się przy każdej klatce
/// przeciągania. Wynik zmienia się dopiero z danymi o ruchu, pozycją lub upływem czasu.
final class RouteCongestionCache {
    fileprivate struct Key: Equatable {
        let routeID: UUID
        let trafficUpdatedAt: Date?
        let segmentCounts: [Int]
        let distanceStep: Int
        let timeStep: Int
    }

    fileprivate var key: Key?
    fileprivate var summary = RouteCongestionSummary()
}

extension ContentView {
    /// Opóźnienie widoczne także w zwiniętym panelu jazdy.
    var journeyTrafficNote: (caption: String, spoken: String, tint: Color)? {
        guard let summary = congestionSummary(at: Date()) else { return nil }
        if summary.hasClosure {
            return ("Zamknięcie", "Zamknięcie na trasie, czas wymaga przeliczenia", .astraDanger)
        }
        guard let delay = summary.routeDelay, delay >= 60 else { return nil }
        let minutes = Int((delay / 60).rounded())
        return ("+\(minutes) min korki", "Ruch wydłuża trasę o około \(minutes) min", .astraWarning)
    }

    private func congestionSummary(at date: Date) -> RouteCongestionSummary? {
        guard navigationStore.state.transportMode == .car, let route = navigationStore.state.route,
              navigationStore.state.status != .routePreview || navigationStore.state.journeyTimeMode == .now else { return nil }
        let start = navigationStore.state.roadAlertRouteDistance
        let traffic = navigationStore.state.traffic
        let key = RouteCongestionCache.Key(
            routeID: route.id, trafficUpdatedAt: traffic?.updatedAt,
            segmentCounts: [traffic?.routeFlowSegments.count ?? 0, traffic?.routeColorSegments.count ?? 0,
                            traffic?.incidents.count ?? 0],
            distanceStep: start.isFinite ? Int(start / 50) : -1,
            timeStep: Int(date.timeIntervalSinceReferenceDate / 15))
        if routeCongestionCache.key != key {
            routeCongestionCache.summary = .make(route: route, from: start, traffic: traffic, now: date)
            routeCongestionCache.key = key
        }
        return routeCongestionCache.summary
    }

    private func congestionDuration(_ seconds: Double) -> String {
        seconds < 60 ? "mniej niż 1 min" : time(seconds)
    }

    private func congestionDetails(_ congestion: TrafficCongestion) -> [String] {
        let traveled = navigationStore.state.roadAlertRouteDistance
        var details = [congestion.start <= traveled + 10 ? "Jesteś na tym odcinku" : "Za \(distance(congestion.start - traveled))",
                       "Długość odcinka z danymi o spowolnieniu: \(distance(congestion.end - congestion.start))"]
        if let travelTime = congestion.travelTime, let delay = congestion.delay {
            details += ["Szacowany przejazd: \(congestionDuration(travelTime))",
                        "Opóźnienie na odcinku: \(congestionDuration(delay)) względem swobodnego ruchu"]
        } else {
            details.append("Czas przejazdu i opóźnienie na odcinku są niedostępne")
        }
        return details
    }

    var routeTrafficDelaySummary: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let summary = congestionSummary(at: context.date) {
                if summary.hasClosure {
                    AstraNotice("Zamknięcie na trasie — czas wymaga przeliczenia",
                                symbol: "exclamationmark.triangle.fill", tint: .astraDanger)
                } else if let delay = summary.routeDelay, delay > 0 {
                    trafficSummaryButton("Ruch wydłuża trasę o około \(congestionDuration(delay))",
                                         message: summary.partiallyMeasured ? "Na odcinkach z dostępnymi danymi" : nil,
                                         tint: .astraWarning)
                } else if !summary.congestion.isEmpty {
                    trafficSummaryButton("Spowolniony ruch na trasie", message: "Zobacz szczegóły", tint: .astraInfo)
                }
            }
        }
    }

    private func trafficSummaryButton(_ title: String, message: String?, tint: Color) -> some View {
        Button { appRouter.present(.trafficDetails) } label: {
            AstraRow(title, subtitle: message, symbol: "car.2.fill", tint: tint, filledIcon: true)
                .padding(12)
                .astraPlate(tint: tint)
        }
        .buttonStyle(.astraPress)
        .accessibilityHint("Otwiera szczegóły opóźnień na trasie")
    }

    var routeCongestionDetailsCard: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let summary = congestionSummary(at: context.date) {
                VStack(alignment: .leading, spacing: 14) {
                    AstraSectionHeader("Ruch na Twojej trasie", symbol: "car.2.fill")
                    congestionOverview(summary)
                    ForEach(summary.congestion) { congestion in
                        AstraRowDivider(inset: 0)
                        HStack(alignment: .top, spacing: 13) {
                            AstraIconTile(symbol: "car.side.fill", tint: Color(naviHex: congestion.colorHex), filled: true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(congestion.title).font(.headline)
                                ForEach(congestionDetails(congestion), id: \.self) { detail in
                                    Text(detail).font(.subheadline).foregroundStyle(Color.naviTextSecondary)
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Text("Czasy są szacunkowe i zmieniają się wraz z ruchem. Czas rozładowania korka jest nieznany.")
                        .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                }
                .astraCard()
            }
        }
    }

    @ViewBuilder
    private func congestionOverview(_ summary: RouteCongestionSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if summary.hasClosure {
                Label("Zamknięcie na trasie. Czas dojazdu wymaga przeliczenia.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color.astraDanger)
            } else if let delay = summary.routeDelay {
                Text(delay > 0 ? "Wydłużenie trasy: około \(congestionDuration(delay))"
                     : "Pomiary nie wskazują dodatkowego opóźnienia względem czasu bazowego.")
                    .fontWeight(.semibold)
                Text("Porównanie z bazowym czasem trasy na odcinkach z danymi o ruchu.")
                    .foregroundStyle(Color.naviTextSecondary)
                if isNavigating {
                    Text("Wpływ ruchu jest już uwzględniony w przewidywanym czasie dojazdu.")
                        .foregroundStyle(Color.naviTextSecondary)
                }
            } else {
                Text("Brak wiarygodnego pomiaru wydłużenia trasy.")
                    .foregroundStyle(Color.naviTextSecondary)
            }
            if summary.partiallyMeasured {
                Text("Dane obejmują część trasy. Opóźnienia na pozostałych odcinkach są nieznane.")
                    .foregroundStyle(Color.naviTextSecondary)
            }
        }
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
    }
}
