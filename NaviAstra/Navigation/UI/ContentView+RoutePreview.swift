import SwiftUI
import AVFoundation
import UIKit

extension ContentView {
    var maneuverCard: some View {
        let maneuver = navigationStore.state.progress?.nextManeuver
        let maneuverDistance = navigationStore.state.progress?.distanceToNextManeuver ?? .infinity
        let guidanceDistance = maneuverDistance.isFinite
            ? maneuverDistance
            : (navigationStore.state.progress?.remainingDistance ?? .infinity)
        let isImmediate = currentStepGuidanceIsImmediate
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 15) {
                ManeuverLens(maneuver: maneuver, size: 68)

                VStack(alignment: .leading, spacing: 2) {
                    Text(navigationStore.state.status == .rerouting
                         ? "Przeliczanie trasy…"
                         : (isImmediate ? "Teraz" : (guidanceDistance.isFinite ? distance(guidanceDistance) : "—")))
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(isImmediate ? Color.accentColor : Color.naviTextPrimary)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    Text(maneuver?.displayInstruction ?? "Kontynuuj do celu")
                        .font(.headline)
                        .foregroundStyle(Color.naviTextPrimary)
                        .lineLimit(2)

                    if let streetLine = maneuver?.streetLine {
                        Text(streetLine)
                            .font(.subheadline)
                            .foregroundStyle(Color.naviTextSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 6) {
                    if MapDisplayPriorityEngine.hasStopSign(atManeuverIn: maneuverDistance,
                                                            state: navigationStore.state) {
                        RoadSignView(symbol: .stop, size: 40)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Znak STOP")
                    }
                    if guidanceDistance.isFinite, guidanceDistance <= 25 {
                        Text(distance(guidanceDistance))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.naviTextSecondary)
                    }
                }
            }

            if let notices = maneuver?.information?.notices, !notices.isEmpty {
                Label(notices.joined(separator: " · "), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.astraWarning)
            }

            if let maneuver = navigationStore.state.progress?.nextManeuver,
               let exitNumber = maneuver.exitNumber {
                AstraBadge(title: ["Zjazd \(exitNumber)", maneuver.exitRoad,
                                   maneuver.exitToward.map { "kierunek \($0)" }]
                               .compactMap { $0 }.joined(separator: " · "),
                           symbol: "arrow.up.right.square", tint: .astraRoute)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // This dock belongs to the measured map panel, so the camera keeps the route above it.
    var navigationRoadAlertsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            if nextNavigationRoadSafetyAlert != nil {
                navigationRoadSafetyBanner.astraPlate()
            }
            navigationTrafficIncidentBanner
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    var navigationTrafficIncidentBanner: some View {
        if isNavigating, navigationStore.state.transportMode == .car,
           let progress = navigationStore.state.progress,
           let incident = nextRouteTrafficIncident,
           let alert = incident.visualAlert,
           let incidentDistance = incident.distanceAlongRoute {
            let remainingDistance = max(0, incidentDistance - progress.traveledDistance)
            let incidentDetails = trafficIncidentDetails(incident)
            NavigationAlertDisclosure(
                title: alert.title,
                distanceText: distance(remainingDistance),
                distance: remainingDistance,
                details: incidentDetails,
                tint: incident.isRoadClosure ? .astraDanger : .astraWarning,
                cornerRadius: AstraGlass.Radius.tile,
                symbol: AstraIconTile(symbol: alert.symbolName,
                                      tint: incident.isRoadClosure ? .astraDanger : .astraWarning,
                                      size: 34, filled: true))
                .id("\(navigationStore.state.route?.id.uuidString ?? "no-route")-\(incident.id)")
        }
    }

    private func trafficIncidentDetails(_ incident: TrafficIncident) -> [String] {
        var details = [incident.severity.mapLabel] + incident.detailDescriptions
        if let delay = incident.routingDelaySeconds, delay > 0 {
            details.append("Opóźnienie około \(max(1, Int((Double(delay) / 60).rounded()))) min")
        }
        details += incident.community?.labels ?? []
        details.append("Źródło: " + incident.sources.map(\.title).joined(separator: ", "))
        if let updated = incident.sourceUpdatedAt {
            details.append("Stan źródła: " + updated.formatted(.dateTime.locale(Locale(identifier: "pl_PL")).day().month().hour().minute()))
        }
        return details
    }

    var nextRouteTrafficIncident: TrafficIncident? {
        guard let route = navigationStore.state.route,
              let progress = navigationStore.state.progress,
              progress.geometryRouteID == route.id else { return nil }
        let traveledDistance = progress.traveledDistance
        return SafetyAlertEngine.alerts(in: navigationStore.state.traffic?.incidents ?? [])
            .filter { incident in
                guard incident.visualAlert != nil, let distance = incident.distanceAlongRoute else { return false }
                return distance > traveledDistance && distance <= traveledDistance + 12_000
            }
            .min { ($0.distanceAlongRoute ?? .infinity) < ($1.distanceAlongRoute ?? .infinity) }
    }

    @ViewBuilder
    var laneGuidance: some View {
        if isOnRoadDrivingLeg, navigationStore.state.status != .rerouting,
           let guidance = navigationStore.state.laneGuidance {
            LaneGuidanceRoadView(guidance: guidance)
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
        }
    }

    var destinationCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            AstraSectionHeader("Planowanie trasy", symbol: "arrow.triangle.turn.up.right.diamond.fill") {
                HStack(spacing: 4) {
                    AstraIconButton(destinationExpanded ? "Zwiń" : "Rozwiń",
                                    symbol: destinationExpanded ? "chevron.down" : "chevron.up", size: 36) {
                        withAnimation(reduceMotion ? nil : AstraGlass.spring) { destinationExpanded.toggle() }
                    }
                    AstraIconButton("Zamknij", symbol: "xmark", size: 36) { navigationStore.stop() }
                }
            }
            routeEndpointFields
            AstraActionButton("Wyznacz trasę", symbol: "arrow.triangle.turn.up.right.diamond.fill") {
                Task { await navigationStore.planRoute() }
            }
            if destinationExpanded, let destination = navigationStore.state.destination {
                HStack(spacing: 10) {
                    AstraActionButton("Zapisz", symbol: "heart", kind: .secondary) {
                        isSavingPlace = true
                        favoriteName = destination.name
                    }
                    if let url = URL(string: "https://maps.apple.com/?ll=\(destination.coordinate.latitude),\(destination.coordinate.longitude)") {
                        ShareLink(item: url) {
                            AstraActionLabel(title: "Udostępnij", symbol: "square.and.arrow.up", kind: .secondary)
                        }
                        .buttonStyle(.astraPress)
                    }
                }
                if isSavingPlace {
                    HStack(spacing: 10) {
                        TextField("Nazwa miejsca", text: $favoriteName)
                            .padding(.horizontal, 16)
                            .frame(minHeight: AstraGlass.target)
                            .astraPlate(in: Capsule())
                        Menu("Zapisz jako") {
                            ForEach(PlaceKind.allCases, id: \.self) { kind in
                                Button(kind.title) { saveCurrentPlace(as: kind); isSavingPlace = false }
                            }
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .astraPanel(radius: AstraGlass.Radius.sheet)
        .gesture(DragGesture(minimumDistance: 20).onEnded { value in
            if value.translation.height < -40 { destinationExpanded = true }
            if value.translation.height > 40 { destinationExpanded = false }
        })
    }

    var routeCalculatingCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ProgressView().controlSize(.large)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wyznaczanie trasy…").font(.headline)
                    if let destination = navigationStore.state.destination {
                        Text(destination.name)
                            .font(.subheadline)
                            .foregroundStyle(Color.naviTextSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                AstraIconButton("Anuluj", symbol: "xmark") { navigationStore.stop() }
            }
            if navigationStore.state.destination != nil {
                transportSelector
            }
        }
        .padding(18)
        .astraPanel(radius: AstraGlass.Radius.sheet)
    }

    var routePreviewCard: some View {
        routePlanningSheet(maxHeight: 560, bottomInset: 0)
    }

    var beginRouteButton: some View {
        AstraActionButton(isRouteOriginAwayFromUser ? "Nawiguj do punktu startowego" : "Rozpocznij",
                          symbol: isRouteOriginAwayFromUser ? "location.magnifyingglass" :
                            (navigationStore.state.transportMode == .transit ? "tram.fill" : "location.fill")) {
            if isRouteOriginAwayFromUser {
                navigateToRouteOrigin()
            } else {
                navigationStore.begin()
            }
        }
        .disabled(navigationStore.state.status != .routePreview)
    }

    func navigateToRouteOrigin() {
        guard let point = navigationStore.state.routeOrigin, !point.isCurrentLocation else { return }
        let originDestination = point.destination
        navigationStore.state.routeOrigin = nil
        navigationStore.selectDestination(originDestination)
        Task { await navigationStore.planRoute() }
    }

    var transportSelector: some View {
        HStack(spacing: 4) {
            ForEach(TransportMode.allCases) { mode in
                let isSelected = navigationStore.state.transportMode == mode
                Button {
                    Task { await navigationStore.selectTransportMode(mode) }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: mode.symbol)
                        if isSelected {
                            Text(compactTitle(for: mode)).lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.astraOnAccent : Color.naviTextPrimary)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background {
                        if isSelected {
                            Capsule().fill(Color.accentColor.gradient)
                                .matchedGeometryEffect(id: "selected-transport", in: transportSelectionNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .layoutPriority(isSelected ? 1 : 0)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .astraPlate(in: Capsule())
        .animation(reduceMotion ? nil : AstraGlass.spring, value: navigationStore.state.transportMode)
    }

    var journeyTimeControl: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                isJourneyTimePickerPresented = true
            } label: {
                AstraRow(journeyTimeModeLabel, subtitle: journeyTimeSummary, symbol: journeyTimeModeSymbol,
                         tint: .astraInfo) {
                    Text("Zmień")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .buttonStyle(.astraPress)
            .accessibilityLabel("Czas podróży: \(journeyTimeModeLabel), \(journeyTimeSummary). Zmień")
            .disabled(isJourneyTimeControlDisabled)

            AstraRowDivider()
            planTripButton
        }
        .astraCard(padding: 14)
        .sheet(isPresented: $isJourneyTimePickerPresented) {
            JourneyTimePickerSheet(
                currentMode: navigationStore.state.journeyTimeMode,
                currentTime: navigationStore.state.journeyTargetTime,
                availableModes: availableJourneyTimeModes,
                actionTitle: navigationStore.state.route == nil ? "Wyznacz trasę" : "Przelicz trasę",
                isDisabled: isJourneyTimeControlDisabled
            ) { mode, time in
                navigationStore.setJourneyTimeMode(mode)
                if mode != .now { navigationStore.setJourneyTargetTime(time) }
                Task { await navigationStore.planRoute() }
            }
            .presentationDetents([.height(520)])
            .presentationDragIndicator(.visible)
        }
    }

    var availableJourneyTimeModes: [JourneyTimeMode] {
        [.now, .departAt, .arriveBy]
    }

    var isJourneyTimeControlDisabled: Bool {
        navigationStore.state.destination == nil ||
            (navigationStore.state.status != .routePreview && navigationStore.state.status != .error)
    }

    var journeyTimeModeLabel: String {
        switch navigationStore.state.journeyTimeMode {
        case .now: "Teraz"
        case .departAt: "Odjazd o"
        case .arriveBy: "Przyjazd na"
        }
    }

    var journeyTimeModeSymbol: String {
        switch navigationStore.state.journeyTimeMode {
        case .now: "clock"
        case .departAt: "arrow.up.right"
        case .arriveBy: "mappin"
        }
    }

    var journeyTimeSummary: String {
        guard navigationStore.state.journeyTimeMode != .now else { return navigationStore.state.transportMode == .transit
            ? "Najbliższe dostępne połączenia" : "Wyjazd teraz" }
        return PolishRegionalFormat.dateTime(navigationStore.state.journeyTargetTime)
    }

    func compactTitle(for mode: TransportMode) -> String {
        switch mode {
        case .car: "Auto"
        case .walking: "Pieszo"
        case .bicycle: "Rower"
        case .transit: "Komunikacja"
        }
    }

    @ViewBuilder
    var waypointDetails: some View {
        if !navigationStore.state.waypoints.isEmpty {
            AstraSectionHeader("Przystanki pośrednie",
                               subtitle: "\(navigationStore.state.waypoints.count) z 8 możliwych") {
                if navigationStore.state.waypoints.count >= 2 {
                    Button {
                        Task { await navigationStore.optimizeWaypoints() }
                    } label: {
                        AstraChip(title: "Optymalizuj", symbol: "arrow.triangle.swap")
                    }
                    .buttonStyle(.astraPress)
                    .disabled(navigationStore.state.status != .routePreview)
                }
            }
        }
    }

    func routePreferenceToggle(_ title: String,
                                      keyPath: WritableKeyPath<RoutingPreferences, Bool>) -> some View {
        Toggle(title, isOn: Binding(
            get: { navigationStore.state.routingPreferences[keyPath: keyPath] },
            set: { value in
                var preferences = navigationStore.state.routingPreferences
                preferences[keyPath: keyPath] = value
                Task { await navigationStore.updateRoutingPreferences(preferences) }
            }
        ))
        .font(.body)
        .tint(.accentColor)
        .frame(minHeight: AstraGlass.target)
    }

    func compactRouteTime(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(1, Int(ceil(seconds / 60)))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        guard hours > 0 else { return "\(totalMinutes) min" }
        return "\(hours):\(String(format: "%02d", minutes))"
    }

    func transitMetricTime(_ seconds: TimeInterval) -> String {
        seconds > 0 ? compactRouteTime(seconds) : "0 min"
    }
}

/// Ostrzeżenie na trasie: szklana kapsuła, która po stuknięciu odsłania szczegóły.
struct NavigationAlertDisclosure<Symbol: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let distanceText: String
    let distance: Double
    let details: [String]
    let tint: Color
    let cornerRadius: CGFloat
    let symbol: Symbol

    @State private var isExpanded = false

    private var proximityStage: Int {
        if distance <= 100 { 3 }
        else if distance <= 500 { 2 }
        else if distance <= 1_000 { 1 }
        else { 0 }
    }

    private var stageTint: Color {
        if proximityStage >= 3 { .astraDanger }
        else if proximityStage >= 2 { .astraWarning }
        else { tint }
    }

    private var proximityMessage: String? {
        switch proximityStage {
        case 1: "Ostrzeżenie w zasięgu 1 km"
        case 2: "Przygotuj się — mniej niż 500 m"
        case 3: "Uwaga — mniej niż 100 m"
        default: nil
        }
    }

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : AstraGlass.spring) { isExpanded.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 11) {
                    symbol
                        .frame(minWidth: 34)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.naviTextPrimary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(distanceText)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(proximityStage >= 2 ? stageTint : Color.naviTextPrimary)
                        .contentTransition(.numericText())
                        .fixedSize()
                    AstraChevron(symbol: isExpanded ? "chevron.up" : "chevron.down")
                }

                if isExpanded {
                    VStack(alignment: .leading, spacing: 4) {
                        if let proximityMessage {
                            Text(proximityMessage)
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(stageTint)
                        }
                        ForEach(Array(details.enumerated()), id: \.offset) { item in
                            Text(item.element)
                                .font(.footnote)
                                .foregroundStyle(Color.naviTextSecondary)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 45)
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .astraGlass(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                        tint: stageTint.opacity(proximityStage >= 2 ? 0.34 : 0.18), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel([title, distanceText, proximityMessage].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(isExpanded ? "Rozwinięte" : "Zwinięte")
        .accessibilityHint(isExpanded ? "Stuknij, aby zwinąć ostrzeżenie" : "Stuknij, aby rozwinąć ostrzeżenie")
        .animation(reduceMotion ? nil : AstraGlass.spring, value: proximityStage)
    }
}

private struct JourneyTimePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedMode: JourneyTimeMode
    @State private var selectedTime: Date

    let availableModes: [JourneyTimeMode]
    let actionTitle: String
    let isDisabled: Bool
    let onApply: (JourneyTimeMode, Date) -> Void

    init(
        currentMode: JourneyTimeMode,
        currentTime: Date,
        availableModes: [JourneyTimeMode],
        actionTitle: String,
        isDisabled: Bool,
        onApply: @escaping (JourneyTimeMode, Date) -> Void
    ) {
        self.availableModes = availableModes
        self.actionTitle = actionTitle
        self.isDisabled = isDisabled
        self.onApply = onApply

        let now = Date()
        let mode = availableModes.contains(currentMode) ? currentMode : .now
        let earliest = now.addingTimeInterval(60)
        let latest = now.addingTimeInterval(18 * 60 * 60)
        let time = mode == .now ? now : min(max(currentTime, earliest), latest)
        _selectedMode = State(initialValue: mode)
        _selectedTime = State(initialValue: time)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            AstraSectionHeader("Czas podróży", subtitle: "Wybierz teraz, odjazd lub przyjazd") {
                AstraIconButton("Zamknij wybór czasu", symbol: "xmark", size: 36) { dismiss() }
            }

            AstraSegmentedPicker(title: "Kiedy chcesz podróżować?",
                                 items: availableModes.map { .init(value: $0, title: title(for: $0)) },
                                 selection: $selectedMode)
                .onChange(of: selectedMode) { _, mode in
                    guard mode != .now, selectedTime < Date().addingTimeInterval(60) else { return }
                    selectedTime = Date().addingTimeInterval(3_600)
                }

            Group {
                if selectedMode == .now {
                    AstraEmptyState("Szukaj połączeń na teraz",
                                    message: "Pokażemy najbliższe dostępne odjazdy.", symbol: "clock.fill")
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Wybierz datę i godzinę \(selectedMode == .departAt ? "odjazdu" : "przyjazdu")")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.naviTextSecondary)
                            .padding(.horizontal, 16)
                            .padding(.top, 14)
                        journeyDateTimePicker
                            .frame(maxWidth: .infinity)
                            .clipped()
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 232)
            .astraPlate(radius: AstraGlass.Radius.card)

            Spacer(minLength: 0)

            AstraActionButton(actionTitle, symbol: "magnifyingglass") {
                onApply(selectedMode, selectedTime)
                dismiss()
            }
            .disabled(isDisabled)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .frame(maxWidth: 500, minHeight: 490, maxHeight: .infinity, alignment: .top)
        .environment(\.locale, Locale(identifier: "pl_PL"))
    }

    @ViewBuilder
    private var journeyDateTimePicker: some View {
        DatePicker(
            selectedMode == .departAt ? "Data i godzina odjazdu" : "Data i godzina przyjazdu",
            selection: $selectedTime,
            in: Date()...Date().addingTimeInterval(18 * 60 * 60),
            displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.wheel)
            .labelsHidden()
            .tint(Color.accentColor)
    }

    private func title(for mode: JourneyTimeMode) -> String {
        switch mode {
        case .now: "Teraz"
        case .departAt: "Odjazd"
        case .arriveBy: "Przyjazd"
        }
    }
}
