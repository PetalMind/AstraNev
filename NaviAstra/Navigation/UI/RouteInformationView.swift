import SwiftUI
import Charts
import OSLog

struct RouteInformationView: View {
    private static let logger = Logger(subsystem: "NaviAstra", category: "RouteInformation")
    /// Cechy z danych tras i ich nazwy dla kierowcy.
    private struct RoadFeature {
        let source: String
        let title: String
    }
    private static let roadFeatures = [
        RoadFeature(source: "Zamknięcie zgłoszone przez serwer", title: "Zamknięty odcinek"),
        RoadFeature(source: "Opłaty", title: "Odcinki płatne"),
        RoadFeature(source: "Nawierzchnia nieutwardzona lub nierówna", title: "Nierówna nawierzchnia"),
        RoadFeature(source: "Tunel", title: "Tunele"),
        RoadFeature(source: "Most", title: "Mosty")
    ]
    let route: NavigationRoute
    @State private var expanded = false
    @State private var showsRoads = false
    @State private var showsElevation = false
    @State private var details: DetailedRouteInformation?
    @State private var loading = false
    @State private var failure: String?
    @State private var retry = 0
    @State private var loadID = UUID()

    var body: some View {
        if let information = route.information {
            AstraDisclosure(title: information.scopeDescription ?? "Szczegóły trasy", symbol: "road.lanes",
                            isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 16) {
                    summary(information)
                    detailedContent
                        .task(id: retry) { await load(information.source) }
                    VStack(alignment: .leading, spacing: 4) {
                        AstraFootnote("Ograniczenia mogą być niepełne. Kwoty opłat nie są uwzględnione.")
                        Link("© OpenStreetMap", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                            .font(.footnote)
                    }
                }
            }
        }
    }

    private func summary(_ information: RouteInformation) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            // Brak wpisu nie dowodzi, że czegoś na trasie nie ma, więc pokazujemy tylko to, co wykryto.
            let present = [(information.toll, "odcinki płatne"), (information.highway, "autostrady"),
                           (information.ferry, "prom"), (information.timeRestrictions, "ograniczenia czasowe")]
                .filter { $0.0 == true }.map { $0.1 }
            if !present.isEmpty { row("Na trasie", present.joined(separator: ", ")) }
            if information.countries.count > 1 { row("Kraje", information.countries.joined(separator: " · ")) }
            if let side = information.destinationSide, side == "left" || side == "right" {
                row("Cel po stronie", side == "left" ? "Lewej" : "Prawej")
            }
            let notices = Array(Set(route.maneuvers.flatMap { $0.information?.notices ?? [] })).sorted()
            ForEach(notices, id: \.self) { AstraNotice($0, symbol: "exclamationmark.triangle.fill", tint: .astraWarning) }
        }
    }

    @ViewBuilder private var detailedContent: some View {
        if loading { AstraLoadingRow(title: "Pobieranie szczegółów odcinków…") }
        if let failure {
            AstraNotice(failure, symbol: "wifi.exclamationmark", tint: .astraWarning) {
                if route.information?.source != nil {
                    AstraActionButton("Spróbuj ponownie", symbol: "arrow.clockwise", kind: .secondary) { retry += 1 }
                }
            }
        }
        if let details {
            if details.completedLegs < details.totalLegs {
                AstraNotice("Nie udało się pobrać wszystkich szczegółów trasy.",
                            symbol: "exclamationmark.triangle.fill", tint: .astraWarning) {
                    AstraActionButton("Ponów pobieranie", symbol: "arrow.clockwise", kind: .secondary) { retry += 1 }
                }
            }
            if !details.sections.isEmpty {
                AstraRowDivider(inset: 0)
                AstraDisclosure(title: "Nawierzchnia i limity", symbol: "road.lanes.curved.right",
                                isExpanded: $showsRoads) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(["Nawierzchnia", "Limit prędkości", "Chodnik", "Pas rowerowy", "Trudność szlaku"], id: \.self) { title in
                            distribution(title, sections: details.sections)
                        }
                        ForEach(Self.roadFeatures, id: \.source) { feature in
                            let length = details.sections.filter { section in section.attributes.contains { $0.title == feature.source && $0.value == "Tak" } }.reduce(0) { $0 + $1.lengthMeters }
                            if length > 0 { row(feature.title, PolishRegionalFormat.distance(length)) }
                        }
                    }
                }
                AstraRowDivider(inset: 0)
                elevation(details)
            }
        }
    }

    private func elevation(_ details: DetailedRouteInformation) -> some View {
        let known = details.elevations.compactMap(\.heightMeters)
        return AstraDisclosure(title: "Profil wysokości", symbol: "mountain.2.fill", isExpanded: $showsElevation) {
            if known.count > 1, let low = known.min(), let high = known.max() {
                VStack(alignment: .leading, spacing: 12) {
                    Chart(chartPoints(details.elevations)) { point in
                        AreaMark(x: .value("Dystans (km)", point.distance / 1000),
                                 yStart: .value("Podstawa (m)", low),
                                 yEnd: .value("Wysokość (m)", point.height), series: .value("Część", point.series))
                            .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.4), Color.accentColor.opacity(0.03)],
                                                            startPoint: .top, endPoint: .bottom))
                            .accessibilityHidden(true)
                        LineMark(x: .value("Dystans (km)", point.distance / 1000),
                                 y: .value("Wysokość (m)", point.height), series: .value("Część", point.series))
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    }
                    .chartYScale(domain: low...max(high, low + 10))
                    .chartYAxisLabel("m n.p.m.")
                    .chartXAxisLabel("km")
                    .frame(height: 160)
                    .accessibilityLabel("Profil wysokości trasy")
                    row("Najniższy / najwyższy punkt", "\(Int(low.rounded())) / \(Int(high.rounded())) m n.p.m.")
                    row("Podejścia / podjazdy", details.ascent.map { "około \(Int($0.rounded())) m" } ?? "Brak pełnych danych")
                    row("Zejścia / zjazdy", details.descent.map { "około \(Int($0.rounded())) m" } ?? "Brak pełnych danych")
                    AstraFootnote("Wysokości i przewyższenia są szacunkowe.")
                }
            } else {
                AstraFootnote("Profil wysokości niedostępny.")
            }
        }
    }

    private struct ElevationPoint: Identifiable {
        var id: Int
        var distance: Double
        var height: Double
        var series: Int
    }

    private func chartPoints(_ samples: [RouteElevationSample]) -> [ElevationPoint] {
        var series = 0
        return samples.enumerated().compactMap { index, sample in
            guard let height = sample.heightMeters else { series += 1; return nil }
            return ElevationPoint(id: index, distance: sample.distanceMeters, height: height, series: series)
        }
    }

    @ViewBuilder
    private func distribution(_ title: String, sections: [RouteRoadSection]) -> some View {
        let groups = Dictionary(grouping: sections) { section in
            section.attributes.first { $0.title == title }?.value ?? "Brak danych"
        }.mapValues { $0.reduce(0) { $0 + $1.lengthMeters } }
        let total = max(1, groups.values.reduce(0, +))
        if groups.keys.contains(where: { $0 != "Brak danych" }) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.subheadline.weight(.semibold))
                ForEach(groups.keys.sorted { (groups[$0] ?? 0) > (groups[$1] ?? 0) }, id: \.self) { value in
                    let length = groups[value] ?? 0
                    VStack(spacing: 4) {
                        row(value, PolishRegionalFormat.distance(length))
                        Gauge(value: length, in: 0...total) { EmptyView() }
                            .gaugeStyle(.accessoryLinearCapacity)
                            .tint(value == "Brak danych" ? Color.naviTextInactive : Color.accentColor)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        AstraValueRow(title, value)
    }

    @MainActor private func load(_ source: RouteInformationSource?) async {
        for warning in route.information?.warnings ?? [] {
            Self.logger.debug("Ostrzeżenie dostawcy trasy: \(warning, privacy: .private)")
        }
        guard let source else { failure = "Szczegóły odcinków niedostępne dla tej trasy."; return }
        let token = UUID()
        loadID = token
        loading = true
        failure = nil
        defer { if loadID == token { loading = false } }
        do {
            let loaded = try await ValhallaRouteInformationProvider.shared.load(source)
            try Task.checkCancellation()
            guard loadID == token else { return }
            for notice in loaded.notices {
                Self.logger.debug("Szczegóły dostawcy trasy: \(notice, privacy: .private)")
            }
            details = loaded
        } catch is CancellationError {
            // Closing details or changing route cancels the request; it isn't a data error.
        } catch {
            Self.logger.error("Pobieranie szczegółów trasy: \(error.localizedDescription, privacy: .private)")
            if loadID == token { failure = "Nie udało się pobrać szczegółów trasy." }
        }
    }
}

struct ManeuverInformationView: View {
    let maneuver: Maneuver

    var body: some View {
        if let information = maneuver.information {
            VStack(alignment: .leading, spacing: 2) {
                if information.distanceMeters != nil || information.duration != nil {
                    Text(stage(information)).foregroundStyle(Color.naviTextSecondary)
                }
                if !information.notices.isEmpty {
                    Text(information.notices.joined(separator: " · ")).foregroundStyle(Color.astraWarning)
                }
            }
            .font(.caption)
        }
    }
    private func stage(_ info: ManeuverInformation) -> String {
        var parts: [String] = []
        if let length = info.distanceMeters {
            parts.append(PolishRegionalFormat.distance(length))
        }
        if let duration = info.duration { parts.append(duration < 60 ? "\(Int(duration.rounded())) s" : "około \(Int((duration / 60).rounded())) min") }
        return "Odcinek: " + parts.joined(separator: " · ")
    }
}
