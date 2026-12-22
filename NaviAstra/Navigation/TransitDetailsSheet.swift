import SwiftUI

enum TransitSheetSelection: Identifiable {
    case stop(TransitStop)
    case vehicle(TransitVehicle)
    case departure(TransitDeparture)
    case line(TransitLineDetails)

    var id: String {
        switch self {
        case .stop(let stop): "stop-\(stop.id)"
        case .vehicle(let vehicle): "vehicle-\(vehicle.id)"
        case .departure(let departure): "trip-\(departure.id)"
        case .line(let line): "line-\(line.id)"
        }
    }
}

struct TransitDetailsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let selection: TransitSheetSelection
    let transitStore: TransitStore
    let onSelectDeparture: (TransitDeparture) -> Void

    @State private var departures: [TransitDeparture] = []
    @State private var alerts: [String] = []
    @State private var tripDetails: TransitTripDetails?
    @State private var railwayAttribution: String?
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: contentSpacing) {
                    selectionContents
                    if let railwayAttribution {
                        Text(railwayAttribution)
                            .font(.caption2).foregroundStyle(Color.naviTextSecondary)
                    }
                }
                .padding(18)
                .astraReadableColumn()
            }
            .astraSheet()
            .navigationTitle(title)
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
#if os(iOS)
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zamknij", systemImage: "xmark") { dismiss() }
                }
#else
                ToolbarItem(placement: .primaryAction) {
                    Button("Zamknij") { dismiss() }
                }
#endif
            }
            .task(id: selection.id) {
                await loadDetails()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    guard !Task.isCancelled else { break }
                    await refreshDetails()
                }
            }
        }
    }

    private var contentSpacing: CGFloat { AstraGlass.Space.large }

    @ViewBuilder
    private var selectionContents: some View {
        switch selection {
        case .stop(let stop):
            stopContents(stop)
        case .vehicle(let vehicle):
            tripContents(vehicle: vehicle)
        case .departure:
            tripContents(vehicle: nil)
        case .line(let line):
            lineHeader(name: line.name, color: line.colorHex, title: modeLabel(line.mode),
                       subtitle: line.directions, mode: line.mode)
            VStack(alignment: .leading, spacing: 14) {
                AstraSectionHeader("Przystanki na trasie", subtitle: "\(line.stops.count)")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(line.stops.indices, id: \.self) { index in
                        TransitStopTrackRow(name: line.stops[index].name, color: transitColor(line.colorHex),
                                            isLast: index == line.stops.count - 1) { EmptyView() }
                    }
                }
            }
            .astraCard()
        }
    }

    private func lineHeader(name: String, color: UInt32, title: String, subtitle: String, mode: String) -> some View {
        HStack(spacing: 14) {
            AstraLineBadge(line: name, color: transitColor(color), symbol: modeSymbol(mode), large: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.weight(.bold))
                if !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline).foregroundStyle(Color.naviTextSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func modeSymbol(_ mode: String) -> String {
        switch modeLabel(mode) {
        case "Pociąg": "train.side.front.car"
        case "Metro", "Tramwaj": "tram.fill"
        case "Prom": "ferry.fill"
        default: "bus.fill"
        }
    }

    private var title: String {
        switch selection {
        case .stop(let stop): stop.name
        case .vehicle(let vehicle): "\(modeLabel(vehicle.mode)) \(vehicle.line)"
        case .departure(let departure): "\(departure.line) → \(departure.destination)"
        case .line(let line): "\(line.mode == "RAIL" ? "Pociąg" : "Linia") \(line.name)"
        }
    }

    private func modeLabel(_ mode: String) -> String {
        switch mode {
        case "RAIL", "REGIONAL_RAIL", "REGIONAL_FAST_RAIL", "SUBURBAN", "SUBURBAN_RAIL",
             "LONG_DISTANCE", "NIGHT_RAIL", "HIGHSPEED_RAIL": "Pociąg"
        case "SUBWAY", "METRO": "Metro"
        case "TRAM": "Tramwaj"
        case "FERRY": "Prom"
        case "COACH": "Autobus dalekobieżny"
        default: "Autobus"
        }
    }

    private var currentStopStatus: String {
        guard case .departure(let departure) = selection else { return "teraz" }
        return eta(at: departure.estimatedDeparture, now: Date())
    }

    private var selectedIsRail: Bool {
        switch selection {
        case .stop(let stop): stop.mapModes.contains(.rail)
        case .vehicle(let vehicle): vehicle.mode == "RAIL"
        case .departure(let departure): departure.mode == "RAIL"
        case .line(let line): line.mode == "RAIL"
        }
    }

    private var selectedAttributionStopID: String? {
        switch selection {
        case .stop(let stop): stop.id
        case .departure(let departure): departure.stopID
        case .vehicle, .line: nil
        }
    }

    @ViewBuilder
    private func stopContents(_ stop: TransitStop) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let address = stop.address, !address.isEmpty {
                Label(address, systemImage: "mappin.and.ellipse")
                    .font(.subheadline).foregroundStyle(Color.naviTextSecondary)
            }
            if stop.mapModes.count > 1 {
                HStack(spacing: 8) {
                    ForEach(stop.mapModes, id: \.self) { mode in
                        AstraBadge(title: mode.title, symbol: mode.symbolName)
                    }
                }
            }
        }
        ForEach(Array(alerts.enumerated()), id: \.offset) { _, detail in alertCard(detail) }
        AstraSectionHeader("Odjazdy", subtitle: isLoading ? nil
                           : departures.contains(where: \.hasRealtime) ? "Czasy z aktualizacji na żywo"
                           : "Brak danych na żywo · pokazano rozkład") {
            if isLoading { ProgressView() }
        }
        if departures.isEmpty, !isLoading {
            AstraEmptyState("Brak odjazdów", message: "Brak kolejnych odjazdów w opublikowanym rozkładzie.",
                            symbol: "clock")
                .astraPlate(radius: AstraGlass.Radius.card)
        }
        ForEach(departures) { departure in
            Button { onSelectDeparture(departure) } label: {
                TransitDepartureRow(departure: departure)
            }
            .buttonStyle(.astraPress)
        }
    }

    @ViewBuilder
    private func tripContents(vehicle: TransitVehicle?) -> some View {
        if let tripDetails {
            lineHeader(name: tripDetails.line, color: tripDetails.colorHex,
                       title: tripDetails.destination.isEmpty ? "Kierunek nieznany" : tripDetails.destination,
                       subtitle: modeLabel(tripDetails.mode), mode: tripDetails.mode)
            VStack(alignment: .leading, spacing: 8) {
                if let actualVehicle = tripDetails.vehicle ?? vehicle {
                    AstraBadge(title: "Pozycja z pojazdu · \(PolishRegionalFormat.time(actualVehicle.updatedAt))",
                               symbol: "location.fill", tint: .astraSuccess)
                } else {
                    AstraBadge(title: "Dane z rozkładu", symbol: "clock", tint: .astraInfo)
                }
                if let headway = tripDetails.frequencyHeadwaySeconds {
                    AstraBadge(title: "\(tripDetails.isFrequencyEstimate ? "Odjazdy orientacyjne" : "Kursy") co \(max(1, Int((Double(headway) / 60).rounded()))) min",
                               symbol: tripDetails.isFrequencyEstimate ? "clock.badge.questionmark" : "clock")
                }
            }
            if let alert = tripDetails.activeAlert { alertCard(alert) }
            tripStops(tripDetails, showsPast: vehicle != nil)
            if isLoading { ProgressView().frame(maxWidth: .infinity).padding() }
        } else if isLoading {
            AstraLoadingRow(title: "Pobieram przebieg kursu…")
        } else {
            AstraEmptyState("Brak szczegółów kursu", message: "Nie udało się pobrać kolejnych przystanków.",
                            symbol: "train.side.front.car")
        }
    }

    private func tripStops(_ details: TransitTripDetails, showsPast: Bool) -> some View {
        let color = transitColor(details.colorHex)
        return VStack(alignment: .leading, spacing: 0) {
            if showsPast {
                ForEach(details.pastStops) { stop in
                    TransitStopTrackRow(name: stop.name, color: color, state: .past, isLast: false) {
                        Text(PolishRegionalFormat.time(stop.arrival))
                    }
                }
            }
            if let currentStopName = details.currentStopName {
                TransitStopTrackRow(name: currentStopName, color: color, state: .current,
                                    isLast: details.nextStops.isEmpty) {
                    Text(currentStopStatus)
                }
            }
            ForEach(Array(details.nextStops.enumerated()), id: \.element.id) { index, stop in
                TransitStopTrackRow(name: stop.name, color: color,
                                    state: index == 0 && details.currentStopName == nil ? .current : .upcoming,
                                    isLast: index == details.nextStops.count - 1) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(PolishRegionalFormat.time(stop.arrival))
                        if let delay = stop.delaySeconds, abs(delay) >= 30 {
                            Text(delayLabel(delay)).fontWeight(.semibold).foregroundStyle(delayColor(delay))
                        } else if stop.isSkipped {
                            Text("pomijany").foregroundStyle(Color.astraDanger)
                        } else if stop.hasRealtime {
                            Text("Na żywo")
                        }
                    }
                }
            }
        }
        .astraCard()
    }

    private func alertCard(_ message: String) -> some View {
        AstraNotice(message, symbol: "exclamationmark.triangle.fill", tint: .astraWarning)
    }

    private func loadDetails() async {
        isLoading = true
        railwayAttribution = selectedIsRail
            ? await transitStore.railwayScheduleAttribution(for: selectedAttributionStopID) : nil
        await refreshDetails()
        isLoading = false
    }

    private func refreshDetails() async {
        switch selection {
        case .stop(let stop):
            async let board = transitStore.departures(at: stop.detailStopIDs)
            async let activeAlerts = transitStore.alerts(for: stop.detailStopIDs)
            let (loadedDepartures, loadedAlerts) = await (board, activeAlerts)
            departures = loadedDepartures
            alerts = loadedAlerts
            tripDetails = nil
        case .vehicle(let vehicle):
            tripDetails = await transitStore.vehicleDetails(id: vehicle.id)
            departures = []
            alerts = []
        case .departure(let departure):
            tripDetails = await transitStore.tripDetails(for: departure)
            departures = []
            alerts = []
        case .line:
            departures = []
            tripDetails = nil
            alerts = []
        }
    }
}

private struct TransitDepartureRow: View {
    let departure: TransitDeparture

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
#if os(iOS)
            IOSTransitDepartureContent(departure: departure, now: context.date)
#else
            HStack(spacing: 11) {
                TransitLineBadge(title: departure.line, color: departure.colorHex)
                VStack(alignment: .leading, spacing: 3) {
                    Text(departure.destination).font(.subheadline.weight(.medium)).foregroundStyle(Color.naviTextPrimary).lineLimit(1)
                    HStack(spacing: 5) {
                        Text("rozkład \(PolishRegionalFormat.time(departure.scheduledDeparture))")
                        if departure.hasRealtime { Text("·"); Label("live", systemImage: "dot.radiowaves.left.and.right") }
                    }
                    .font(.caption).foregroundStyle(Color.naviTextSecondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(eta(at: departure.estimatedDeparture, now: context.date))
                        .font(.headline.monospacedDigit()).foregroundStyle(Color.naviTextPrimary)
                    if let delay = departure.delaySeconds, abs(delay) >= 30 {
                        Text(delayLabel(delay)).font(.caption2.weight(.semibold)).foregroundStyle(delayColor(delay))
                    } else {
                        Text(PolishRegionalFormat.time(departure.estimatedDeparture))
                            .font(.caption2.monospacedDigit()).foregroundStyle(Color.naviTextSecondary)
                    }
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
#endif
        }
    }
}

#if os(iOS)
private struct IOSTransitDepartureContent: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let departure: TransitDeparture
    let now: Date

    var body: some View {
        let accessible = dynamicTypeSize.isAccessibilitySize
        let layout = accessible
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 13))
        layout {
            AstraLineBadge(line: departure.line, color: transitColor(departure.colorHex), large: true)
            VStack(alignment: .leading, spacing: 3) {
                Text(departure.destination)
                    .font(.headline)
                    .foregroundStyle(Color.naviTextPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if departure.hasRealtime {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .foregroundStyle(Color.astraSuccess)
                            .accessibilityLabel("Na żywo")
                    }
                    Text("Rozkład: \(PolishRegionalFormat.time(departure.scheduledDeparture))")
                }
                .font(.footnote)
                .foregroundStyle(Color.naviTextSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: accessible ? .leading : .trailing, spacing: 2) {
                Text(eta(at: departure.estimatedDeparture, now: now))
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.naviTextPrimary)
                if let delay = departure.delaySeconds, abs(delay) >= 30 {
                    Text(delayLabel(delay)).font(.footnote.weight(.semibold)).foregroundStyle(delayColor(delay))
                } else {
                    Text(PolishRegionalFormat.time(departure.estimatedDeparture))
                        .font(.footnote.monospacedDigit()).foregroundStyle(Color.naviTextSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .astraCard(padding: 14, radius: AstraGlass.Radius.tile)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Otwórz kolejne przystanki tego kursu")
    }
}
#endif

private struct TransitLineBadge: View {
    let title: String
    let color: UInt32

    var body: some View {
        AstraLineBadge(line: title, color: transitColor(color), large: true)
    }
}

/// Przystanek na kolorowym torze linii.
private struct TransitStopTrackRow<Trailing: View>: View {
    enum Phase { case past, current, upcoming }
    let name: String
    let color: Color
    var state: Phase = .upcoming
    let isLast: Bool
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 2) {
                Group {
                    switch state {
                    case .past: Circle().fill(color.opacity(0.35)).padding(3)
                    case .current: Circle().fill(color)
                    case .upcoming: Circle().strokeBorder(color, lineWidth: 3).padding(1)
                    }
                }
                .frame(width: 16, height: 16)
                .padding(.top, 2)
                if !isLast {
                    Capsule().fill(color.opacity(state == .past ? 0.25 : 0.55))
                        .frame(width: 4).frame(minHeight: 22, maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
            Text(name)
                .font(.body.weight(state == .current ? .bold : .medium))
                .foregroundStyle(state == .past ? Color.naviTextSecondary : Color.naviTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            trailing()
                .font(.footnote.monospacedDigit())
                .foregroundStyle(Color.naviTextSecondary)
        }
        .padding(.bottom, isLast ? 0 : 6)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

private func eta(at departure: Date, now: Date) -> String {
    let minutes = Int(ceil(departure.timeIntervalSince(now) / 60))
    if minutes <= 0 { return "teraz" }
    let hours = minutes / 60
    let remainingMinutes = minutes % 60
    guard hours > 0 else { return "\(minutes) min" }
    guard remainingMinutes > 0 else { return "\(hours) godz." }
    return "\(hours) godz. \(remainingMinutes) min"
}

private func delayLabel(_ seconds: Int) -> String {
    let minutes = max(1, Int((Double(abs(seconds)) / 60).rounded()))
    return seconds > 0 ? "+\(minutes) min" : "−\(minutes) min"
}

private func delayColor(_ seconds: Int) -> Color {
    guard seconds > 0 else { return .secondary }
    let minutes = abs(seconds) / 60
    if minutes > 5 { return Color(naviHex: NaviAstraColorPalette.danger) }
    if minutes >= 3 { return Color(naviHex: NaviAstraColorPalette.warning) }
    return .secondary
}

private func transitColor(_ hex: UInt32) -> Color {
    Color(red: Double((hex >> 16) & 0xff) / 255,
          green: Double((hex >> 8) & 0xff) / 255,
          blue: Double(hex & 0xff) / 255)
}
