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
        let exitSign = ExitSign(maneuver)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 15) {
                ManeuverLens(maneuver: maneuver, size: 68)

                VStack(alignment: .leading, spacing: 2) {
                    Text(navigationStore.state.status == .rerouting
                         ? "Przeliczanie trasy…"
                         : (isImmediate ? "Teraz" : (guidanceDistance.isFinite ? distance(guidanceDistance) : "—")))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(isImmediate ? Color.accentColor : Color.naviTextPrimary)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    Text(maneuver?.displayInstruction ?? "Kontynuuj do celu")
                        .font(.headline)
                        .foregroundStyle(Color.naviTextPrimary)
                        .lineLimit(2)

                    if exitSign == nil, let streetLine = maneuver?.streetLine {
                        Text(streetLine)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.naviTextPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }

                Spacer(minLength: 0)
                if MapDisplayPriorityEngine.hasStopSign(atManeuverIn: maneuverDistance,
                                                        state: navigationStore.state) {
                    RoadSignView(symbol: .stop, size: 40)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Znak STOP")
                }
            }

            if let exitSign, navigationStore.state.status != .rerouting { ExitSignView(sign: exitSign) }

            if let notices = maneuver?.information?.notices, !notices.isEmpty {
                Label(notices.joined(separator: " · "), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.astraWarning)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Ostrzeżenia nad panelem jazdy: najbliższy znak lub kontrola oraz wypadek albo zamknięcie.
    var drivingAlertCards: some View {
        VStack(alignment: .leading, spacing: 0) {
            navigationRoadSafetyBanner
            if let hazard = navigationStore.state.nextRouteHazard(within: NavigationAlertPolicy.visibleHazardDistance) {
                RouteHazardCard(incident: hazard.incident, distanceText: distance(hazard.distance))
                    .id(hazard.incident.id)
            }
        }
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
            departureReminderControl
        }
        .astraCard(padding: 14)
        .sheet(isPresented: $isJourneyTimePickerPresented) {
            JourneyTimePickerSheet(
                currentMode: navigationStore.state.journeyTimeMode,
                currentTime: navigationStore.state.journeyTargetTime,
                availableModes: availableJourneyTimeModes,
                actionTitle: navigationStore.state.route == nil ? "Wyznacz trasę" : "Przelicz trasę",
                isDisabled: isJourneyTimeControlDisabled,
                nowMessage: journeyNowMessage
            ) { mode, time in
                navigationStore.setJourneyTimeMode(mode)
                if mode != .now { navigationStore.setJourneyTargetTime(time) }
                Task { await navigationStore.planRoute() }
            }
            .presentationDetents([.height(520)])
            .presentationDragIndicator(.visible)
        }
    }

    private var journeyNowMessage: String {
        switch navigationStore.state.transportMode {
        case .transit: "Pokażemy najbliższe odjazdy."
        case .car: "Czas dojazdu uwzględni bieżący ruch, gdy dane są dostępne."
        case .walking, .bicycle: "Czas dojazdu liczymy od tej chwili."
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
        case .departAt: "Wyjazd o"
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
            ? "Najbliższe odjazdy" : "Wyjazd od razu" }
        return PolishRegionalFormat.dayTime(navigationStore.state.journeyTargetTime)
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

private struct JourneyTimePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedMode: JourneyTimeMode
    @State private var selectedTime: Date

    let availableModes: [JourneyTimeMode]
    let actionTitle: String
    let isDisabled: Bool
    let nowMessage: String
    let onApply: (JourneyTimeMode, Date) -> Void

    init(
        currentMode: JourneyTimeMode,
        currentTime: Date,
        availableModes: [JourneyTimeMode],
        actionTitle: String,
        isDisabled: Bool,
        nowMessage: String,
        onApply: @escaping (JourneyTimeMode, Date) -> Void
    ) {
        self.availableModes = availableModes
        self.actionTitle = actionTitle
        self.isDisabled = isDisabled
        self.nowMessage = nowMessage
        self.onApply = onApply

        let now = Date()
        let mode = availableModes.contains(currentMode) ? currentMode : .now
        let earliest = now.addingTimeInterval(60)
        let time = mode == .now ? now : min(max(currentTime, earliest), Self.latestTime(from: now))
        _selectedMode = State(initialValue: mode)
        _selectedTime = State(initialValue: time)
    }

    private static func latestTime(from now: Date) -> Date {
        now.addingTimeInterval(Double(JourneySchedule.horizonDays) * 86_400)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            AstraSectionHeader("Czas podróży") {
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
                    AstraEmptyState("Wyjazd teraz",
                                    message: nowMessage,
                                    symbol: "clock.fill")
                } else {
                    journeyDateTimePicker
                        .frame(maxWidth: .infinity)
                        .clipped()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 232)
            .astraPlate(radius: AstraGlass.Radius.card)

            Spacer(minLength: 0)

            AstraActionButton(actionTitle, symbol: "magnifyingglass") {
                // Koło pokazuje pełne minuty, więc sekundy z chwili otwarcia nie trafiają do planu.
                onApply(selectedMode, Calendar.current.dateInterval(of: .minute, for: selectedTime)?.start ?? selectedTime)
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
            selectedMode == .departAt ? "Data i godzina wyjazdu" : "Data i godzina przyjazdu",
            selection: $selectedTime,
            in: Date()...Self.latestTime(from: Date()),
            displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.wheel)
            .labelsHidden()
            .tint(Color.accentColor)
    }

    private func title(for mode: JourneyTimeMode) -> String {
        switch mode {
        case .now: "Teraz"
        case .departAt: "Wyjazd"
        case .arriveBy: "Przyjazd"
        }
    }
}
