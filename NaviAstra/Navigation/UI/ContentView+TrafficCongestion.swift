#if os(iOS)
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
            (-5...120).contains(now.timeIntervalSince($0.observedAt ?? traffic.updatedAt)) &&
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

/// Wypadek lub zamknięcie na trasie, dla paska nad prędkościomierzem.
/// Zamknięcia pochodzą z tych samych danych, które uruchamiają objazd.
nonisolated struct RouteHazard: Identifiable, Sendable {
    /// Stała odległość, żeby pasek nie znikał przy hamowaniu.
    static let warningDistance = 5_000.0

    var incident: TrafficIncident
    var start: Double
    var end: Double
    let isClosure: Bool

    var id: String { incident.id }
    var category: TrafficIncidentCategory { isClosure ? .roadClosed : .accident }

    static func all(in snapshot: TrafficSnapshot, on route: NavigationRoute, at now: Date) -> [Self] {
        let geometry = RouteProgressGeometry(route)
        func hazard(_ incident: TrafficIncident, isClosure: Bool) -> Self? {
            guard let first = RouteTrafficMonitor.incidentProjection(incident, geometry: geometry,
                                                                     route: route, at: now) else { return nil }
            // Trasa może drugi raz przejść obok zdarzenia, więc koniec nie wykracza poza jego długość.
            let length = zip(incident.geometry, incident.geometry.dropFirst())
                .reduce(0.0) { $0 + $1.0.distance(to: $1.1) }
            let last = incident.geometry.compactMap { point -> Double? in
                guard let match = geometry.project(point), match.distanceFromRoute <= 20,
                      match.alongRoute <= first.alongRoute + length + 50 else { return nil }
                return match.alongRoute
            }.max() ?? first.alongRoute
            return Self(incident: incident, start: first.alongRoute,
                        end: max(first.alongRoute, last), isClosure: isClosure)
        }

        let reported = Set(snapshot.incidents.map(\.id))
        var closures: [Self] = []
        for next in ConfirmedRoadClosure.evidence(in: snapshot, route: route, now: now)
            .compactMap({ hazard($0.incident, isClosure: true) }).sorted(by: { $0.start < $1.start }) {
            // Pomiar przepływu i zgłoszenie tego samego zamknięcia tworzą jeden pasek.
            if let last = closures.indices.last, next.start <= closures[last].end + 30 {
                closures[last].end = max(closures[last].end, next.end)
                if !reported.contains(closures[last].id), reported.contains(next.id) {
                    closures[last].incident = next.incident
                }
            } else {
                closures.append(next)
            }
        }

        let accidents = snapshot.incidentDataAvailable ? snapshot.incidents.compactMap { incident -> Self? in
            guard !incident.isRoadClosure, incident.cause != .policeCheckpoint,
                  incident.category == .accident || incident.cause == .accident
                    || incident.events.contains(where: { $0.category == .accident }),
                  (-5...120).contains(now.timeIntervalSince(incident.observedAt ?? snapshot.updatedAt)) else { return nil }
            return hazard(incident, isClosure: false)
        } : []
        return (closures + accidents).sorted { $0.start < $1.start }
    }

    static func nearest(in hazards: [Self], after traveled: Double) -> Self? {
        hazards.filter { $0.end > traveled && $0.start <= traveled + warningDistance }
            .min { left, right in
                let a = max(traveled, left.start), b = max(traveled, right.start)
                return a == b ? left.isClosure && !right.isClosure : a < b
            }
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
    fileprivate var hazardKey: Key?
    fileprivate var hazards: [RouteHazard] = []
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

    /// Najbliższy wypadek lub zamknięcie przed autem.
    var upcomingRouteHazard: RouteHazard? {
        let state = navigationStore.state
        guard isNavigating, isOnRoadDrivingLeg, let route = state.route,
              state.routeMatch?.routeID == route.id, let traffic = state.traffic else { return nil }
        let now = Date()
        // Położenie zdarzeń na trasie nie zależy od pozycji auta, dlatego lista jest liczona rzadziej.
        let key = RouteCongestionCache.Key(
            routeID: route.id, trafficUpdatedAt: traffic.updatedAt,
            segmentCounts: [traffic.routeFlowSegments.count, traffic.incidents.count],
            distanceStep: 0, timeStep: Int(now.timeIntervalSinceReferenceDate / 15))
        if routeCongestionCache.hazardKey != key {
            routeCongestionCache.hazards = RouteHazard.all(in: traffic, on: route, at: now)
            routeCongestionCache.hazardKey = key
        }
        return RouteHazard.nearest(in: routeCongestionCache.hazards, after: state.roadAlertRouteDistance)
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
#endif
