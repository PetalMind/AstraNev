import SwiftUI
import AVFoundation
#if os(iOS)
import UIKit
#endif

extension ContentView {
    var journeyPanel: some View {
#if os(iOS)
        journeyNavigationPanel()
#else
        desktopJourneyPanel
#endif
    }

    @ViewBuilder
    var journeyNavigationGuidanceOverlay: some View {
#if os(iOS)
        if isNavigating {
            Group {
                if showsRoadManeuverTimeline || isOnRoadDrivingLeg {
                    VStack(alignment: .leading, spacing: 0) {
                        currentStepGuidanceCard

                        if navigationStore.state.gpsQuality == .noSignal {
                            Label("Ustalanie bieżącej pozycji…", systemImage: "location.slash")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Color.astraWarning)
                                .padding(.horizontal, 18)
                                .padding(.bottom, 10)
                        }

                        if showsCurrentStepLaneGuidance {
                            laneGuidance
                        }

                        if showsNextStepGuidancePreview {
                            AstraRowDivider(inset: 18).padding(.trailing, 18)
                            journeyNextStepPreview
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: AstraGlass.Radius.sheet, style: .continuous))
                    .astraPanel(radius: AstraGlass.Radius.sheet, density: 0.6)
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .onChange(of: currentStepGuidanceInput, initial: true) { _, input in
                currentStepGuidancePresentation = input?.retainingPhase(from: currentStepGuidancePresentation)
            }
        }
#else
        EmptyView()
#endif
    }

    var isCurrentStepGuidanceExpanded: Bool {
#if os(iOS)
        if navigationStore.state.status == .rerouting || currentStepGuidancePhase >= .lanes { return true }
        if let currentStepExpandedOverride { return currentStepExpandedOverride }
        return currentStepGuidancePhase >= .preparation
#else
        if let currentStepExpandedOverride { return currentStepExpandedOverride }
        return navigationStore.state.status == .rerouting || currentStepGuidanceDistance <= 1_000
#endif
    }

#if os(iOS)
    private var currentStepGuidanceInput: CurrentStepGuidancePresentation? {
        let state = navigationStore.state
        guard isNavigating, state.status != .rerouting,
              let route = state.route, let progress = state.progress,
              progress.geometryRouteID == route.id else { return nil }
        let quality = state.guidanceQuality ?? progress.nextManeuver.map {
            GuidanceQualityEngine.evaluate(maneuver: $0, followingDistance: nil,
                speed: state.location?.speed ?? 0, mode: state.transportMode)
        }
        let distance = currentStepGuidanceDistance
        let phase: CurrentStepGuidancePresentation.Phase
        if !distance.isFinite || distance < 0 { phase = .distant }
        else if distance <= (quality?.immediateDistance ?? 25) { phase = .immediate }
        else if distance <= (quality?.laneDistance ?? 80) { phase = .lanes }
        else if distance <= (quality?.preparationDistance ?? 200) { phase = .preparation }
        else { phase = .distant }
        return CurrentStepGuidancePresentation(routeID: route.id, maneuverID: progress.nextManeuver?.id,
            mode: state.transportMode, phase: phase)
    }

    private var currentStepGuidancePhase: CurrentStepGuidancePresentation.Phase {
        currentStepGuidanceInput?.retainingPhase(from: currentStepGuidancePresentation).phase ?? .distant
    }

    var currentStepGuidanceIsImmediate: Bool { currentStepGuidancePhase == .immediate }

    private var showsCurrentStepLaneGuidance: Bool {
        isOnRoadDrivingLeg && navigationStore.state.status != .rerouting
            && navigationStore.state.laneGuidance != nil && currentStepGuidancePhase >= .lanes
    }

    private var showsNextStepGuidancePreview: Bool {
        guard isCurrentStepGuidanceExpanded, !showsCurrentStepLaneGuidance,
              navigationStore.state.status != .rerouting, currentStepGuidancePhase < .immediate,
              let next = nextRoadManeuverAfterCurrent else { return false }
        let speed = navigationStore.state.location?.speed ?? 0
        let nearby = next.distance.map { $0 <= max(120, (speed.isFinite ? max(0, speed) : 0) * 10) } ?? false
        return currentStepExpandedOverride == true || nearby
    }
#endif

    @ViewBuilder
    var currentStepGuidanceCard: some View {
        Group {
            if isCurrentStepGuidanceExpanded {
                maneuverCard
                    .contentShape(Rectangle())
                    .onTapGesture {
#if os(iOS)
                        guard currentStepGuidancePhase < .lanes,
                              navigationStore.state.status != .rerouting else { return }
#endif
                        withAnimation(reduceMotion ? nil : AstraGlass.spring) {
                            currentStepExpandedOverride = false
                        }
                    }
#if os(iOS)
                    .accessibilityAddTraits(currentStepGuidancePhase < .lanes ? .isButton : [])
                    .accessibilityHint(currentStepGuidancePhase < .lanes
                        ? "Stuknij, aby zwinąć informacje o kroku" : "")
#else
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Stuknij, aby zwinąć informacje o kroku")
#endif
                    .transition(.opacity)
            } else {
                compactCurrentStepGuidance
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : AstraGlass.spring, value: isCurrentStepGuidanceExpanded)
    }

    private var currentStepGuidanceDistance: Double {
        if let distance = navigationStore.state.progress?.distanceToNextManeuver, distance.isFinite {
            return distance
        }
        return navigationStore.state.progress?.remainingDistance ?? .infinity
    }

#if os(iOS)
    private var currentStepGuidanceDistanceText: String {
        let value = currentStepGuidanceDistance
        return value.isFinite && value >= 0 ? distance(value) : "—"
    }
#endif

    private var compactCurrentStepGuidance: some View {
        let maneuver = navigationStore.state.progress?.nextManeuver
        let instruction = maneuver?.displayInstruction ?? "Kontynuuj do celu"

        return Button {
            withAnimation(reduceMotion ? nil : AstraGlass.spring) {
                currentStepExpandedOverride = true
            }
        } label: {
            HStack(spacing: 13) {
                ManeuverLens(maneuver: maneuver, size: 48)

                VStack(alignment: .leading, spacing: 1) {
#if os(iOS)
                    Text(currentStepGuidanceDistanceText)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
#endif
                    Text(instruction)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    if let streetLine = maneuver?.streetLine {
                        Text(streetLine)
                            .font(.footnote)
                            .foregroundStyle(Color.naviTextSecondary)
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(Color.naviTextPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

                AstraChevron(symbol: "chevron.down")
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.astraPress)
#if os(iOS)
        .accessibilityLabel("\(currentStepGuidanceDistanceText), \(instruction)")
#else
        .accessibilityLabel(instruction)
#endif
        .accessibilityHint("Rozwiń informacje o kroku")
    }

    @ViewBuilder
    func journeyNavigationPanel(maxHeight: CGFloat = 560, bottomInset: CGFloat = 0) -> some View {
#if os(iOS)
        if navigationStore.state.transportMode == .car {
            drivingNavigationPanel(maxHeight: maxHeight, bottomInset: bottomInset)
        } else {
            standardJourneyNavigationPanel(maxHeight: maxHeight, bottomInset: bottomInset)
        }
#else
        standardJourneyNavigationPanel(maxHeight: maxHeight, bottomInset: 0)
#endif
    }

#if os(iOS)
    private func drivingNavigationPanel(maxHeight: CGFloat, bottomInset: CGFloat) -> some View {
        NavigationBottomSheet(detent: $navigationPanelDetent,
                              maximumHeight: maxHeight,
                              accessibilityLabel: "Opcje podróży",
                              isDragging: $isMapBottomSheetDragging,
                              isTrackingFinger: $isNavigationPanelTrackingFinger,
                              mediumHeightFraction: 0.52,
                              minimumMediumHeight: 350,
                              fitsPeekToHeader: true,
                              bottomContentInset: max(0, bottomInset - 8),
                              floatsAboveEdges: true,
                              pinnedHeader: { _, _ in
            drivingNavigationSummary(compact: maxHeight < 300)
        }) { detent, progress in
            // Ten sam układ we wszystkich wysokościach: przeciąganie tylko odsłania
            // kolejne szczegóły pod przypiętym podsumowaniem.
            VStack(alignment: .leading, spacing: AstraGlass.Space.section) {
                VStack(alignment: .leading, spacing: 10) {
                    drivingNavigationDestination
                    routeTrafficDelaySummary
                }
                drivingNavigationPrimaryActions

                VStack(alignment: .leading, spacing: AstraGlass.Space.medium) {
                    AstraSectionHeader("Trasa i mapa")
                    drivingNavigationRouteOptions
                }

                if let confidence = navigationStore.state.etaConfidence, confidence.level == .blocked {
                    AstraNotice(confidence.explanation, symbol: "info.circle")
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 20)
            // Przeciąganie nie może uruchomić akcji na odsłanianych kontrolkach,
            // a ukryte szczegóły nie trafiają do kolejności VoiceOver.
            .allowsHitTesting(detent != .peek && !isMapBottomSheetDragging)
            .accessibilityHidden(detent == .peek || isMapBottomSheetDragging || progress <= 0)
        } footer: { _, _ in
            AstraActionButton("Zakończ nawigację", symbol: "stop.fill", kind: .destructive) {
                navigationStore.stop()
            }
            .disabled(isMapBottomSheetDragging)
            .accessibilityHint("Kończy bieżącą podróż i prowadzenie do celu")
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
    }

    private func drivingNavigationSummary(compact: Bool) -> some View {
        let remainingTime = journeyRemainingTime
        let remainingDistance = navigationStore.state.progress?.remainingDistance
        let arrival = remainingTime.map {
            PolishRegionalFormat.time(navigationStore.state.estimatedArrival
                ?? Date().addingTimeInterval(max(0, $0)))
        } ?? "—"
        let duration = remainingTime.map(time) ?? "—"
        let remaining = remainingDistance.map(distance) ?? "—"
        let traffic = journeyTrafficNote

        return Button {
            // Puszczenie palca po przeciągnięciu nie może dodatkowo przełączyć panelu.
            guard !isMapBottomSheetDragging else { return }
            withAnimation(reduceMotion ? nil : AstraGlass.spring) {
                navigationPanelDetent = navigationPanelDetent == .expanded ? .peek
                    : (navigationPanelDetent == .peek ? .medium : .expanded)
            }
        } label: {
            HStack(alignment: .lastTextBaseline, spacing: compact ? 10 : 16) {
                AstraMetric(value: arrival, caption: "Przyjazd", tint: .accentColor,
                            emphasis: compact ? .regular : .hero)
                    .layoutPriority(1)
                AstraMetric(value: remainingTime.map(journeyMetricTime) ?? "—",
                            caption: traffic?.caption ?? "Pozostało", tint: traffic?.tint,
                            emphasis: compact ? .compact : .regular)
                    .frame(maxWidth: .infinity, alignment: .leading)
                AstraMetric(value: remaining, caption: "Do celu", emphasis: compact ? .compact : .regular)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Przyjazd o \(arrival), pozostało \(duration), do celu \(remaining)"
            + (traffic.map { ". \($0.spoken)" } ?? ""))
        .accessibilityHint(navigationPanelDetent == .expanded
            ? "Zwiń opcje podróży" : "Rozwiń opcje podróży")
        .padding(.horizontal, 22)
        .padding(.bottom, compact ? 4 : 12)
    }

    private var drivingNavigationDestination: some View {
        let following = currentJourneyLeg?.following
        return AstraRow(currentJourneyLeg?.current.name ?? navigationStore.state.destination?.name ?? "Cel",
                        subtitle: following.map { "Następnie: \($0.name)" } ?? "Cel podróży",
                        symbol: following == nil ? "flag.checkered" : "mappin.and.ellipse",
                        filledIcon: true) { EmptyView() }
            .astraCard(padding: 14)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(following == nil ? "Cel podróży" : "Najbliższy przystanek")
            .accessibilityValue([currentJourneyLeg?.current.name ?? navigationStore.state.destination?.name,
                                 following.map { "następnie \($0.name)" }].compactMap { $0 }.joined(separator: ", "))
    }

    private var drivingNavigationPrimaryActions: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Menu {
                    ForEach(activeJourneyNearbyCategories) { category in
                        Button(category.title, systemImage: category.symbol) {
                            presentNearbyAfterMenuDismissal(category)
                        }
                    }
                } label: {
                    AstraTileLabel(title: "Po trasie", symbol: "magnifyingglass", prominent: true)
                }
                Button {
                    addingWaypoint = true
                    appRouter.present(.search)
                } label: {
                    AstraTileLabel(title: "Dodaj przystanek", symbol: "plus.circle.fill")
                }
                .disabled(navigationStore.state.waypoints.count >= 8)
                .accessibilityHint(navigationStore.state.waypoints.count >= 8
                    ? "Osiągnięto limit ośmiu przystanków" : "Wyszukaj miejsce i dodaj je do trasy")
            }
            Button { presentNearby(.parking, nearDestination: true) } label: {
                AstraTileLabel(title: "Parking przy celu", symbol: "parkingsign", tint: .astraInfo)
            }
        }
        .buttonStyle(.astraPress)
    }

    private var drivingNavigationRouteOptions: some View {
        VStack(spacing: 10) {
            if upcomingRoadManeuvers.count > 1 {
                Button {
                    withAnimation(reduceMotion ? nil : AstraGlass.spring) {
                        journeyGuidanceExpanded.toggle()
                        if journeyGuidanceExpanded { navigationPanelDetent = .expanded }
                    }
                } label: {
                    AstraRow("Kolejne manewry", symbol: "arrow.triangle.turn.up.right.diamond.fill",
                             tint: .astraRoute) {
                        AstraChevron(symbol: journeyGuidanceExpanded ? "chevron.up" : "chevron.down")
                    }
                }
                .accessibilityHint(journeyGuidanceExpanded
                    ? "Ukryj listę kolejnych manewrów" : "Pokaż listę kolejnych manewrów")
                if journeyGuidanceExpanded {
                    journeyRoadManeuverTimeline
                }
                AstraRowDivider()
            }

            Button { appRouter.present(.trafficDetails) } label: {
                AstraRow("Ruch na żywo", symbol: "car.2.fill", tint: .astraWarning)
            }
            AstraRowDivider()
            Menu {
                mapLayerMenuActions
            } label: {
                AstraRow("Wygląd i warstwy", symbol: "square.3.layers.3d", tint: .astraSuccess) {
                    AstraChevron(symbol: "chevron.up.chevron.down")
                }
            }
            .accessibilityLabel("Wygląd i warstwy mapy")
        }
        .buttonStyle(.astraPress)
        .astraCard(padding: 14)
    }

#endif

    private func standardJourneyNavigationPanel(maxHeight: CGFloat, bottomInset: CGFloat) -> some View {
        NavigationBottomSheet(detent: $navigationPanelDetent,
                              maximumHeight: maxHeight,
                              accessibilityLabel: "Panel prowadzenia",
                              isDragging: $isMapBottomSheetDragging,
                              mediumHeightFraction: navigationStore.state.transportMode == .transit ? 0.62 : 0.30,
                              minimumPeekHeight: navigationStore.state.transportMode == .transit ? 156 : nil,
                              minimumMediumHeight: navigationStore.state.transportMode == .transit ? 400 : 380,
                              resizesFromContent: false,
                              fitsPeekContent: true,
                              floatsAboveEdges: true) { detent, _ in
            Group {
                if navigationStore.state.transportMode == .transit {
                    transitJourneyPanelContent(detent: detent)
                } else {
                    roadJourneyPanelContent(detent: detent)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, detent == .peek ? max(2, bottomInset - 8) : 14)
        } footer: { detent, _ in
            if detent != .peek {
                VStack(spacing: 10) {
                    if detent == .expanded { journeyNavigationPrimaryActions }
                    AstraActionButton("Zakończ nawigację", symbol: "stop.fill", kind: .destructive) {
                        navigationStore.stop()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, max(18, bottomInset))
            }
        }
    }

    @ViewBuilder
    private func transitJourneyPanelContent(detent: NavigationBottomSheetDetent) -> some View {
        if let transitLeg = activeTransitLeg {
            if detent == .peek {
                transitCompactNavigationSummary(transitLeg)
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    transitNavigationStepPanel(transitLeg, expanded: detent == .expanded)

                    if detent == .expanded {
                        if let journey = navigationStore.state.route?.journey {
                            AstraRow(navigationStore.state.destination?.name ?? journey.legs.last?.to ?? "Cel",
                                     subtitle: "Cel podróży", symbol: "flag.checkered", filledIcon: true) {
                                AstraMetric(value: PolishRegionalFormat.time(journey.arrival),
                                            caption: "Przyjazd", emphasis: .compact, alignment: .trailing)
                            }
                            .astraCard(padding: 14)
                        }

                        VStack(alignment: .leading, spacing: 14) {
                            Button {
                                withAnimation(reduceMotion ? nil : AstraGlass.spring) {
                                    showsFullTransitItinerary.toggle()
                                }
                            } label: {
                                AstraRow(showsFullTransitItinerary ? "Ukryj pełny przebieg" : "Pokaż pełny przebieg",
                                         symbol: "point.topleft.down.to.point.bottomright.curvepath") {
                                    AstraChevron(symbol: showsFullTransitItinerary ? "chevron.up" : "chevron.down")
                                }
                            }
                            .buttonStyle(.astraPress)

                            if showsFullTransitItinerary {
                                transitJourneyTimeline
                            }
                        }
                        .astraCard(padding: 14)
                    }

                    journeyNavigationQuickActions
                }
            }
        } else {
            AstraEmptyState("Brak aktywnego etapu",
                            message: "Nie ma teraz szczegółów kolejnego odcinka podróży.",
                            symbol: "tram.fill")
        }
    }

    private func roadJourneyPanelContent(detent: NavigationBottomSheetDetent) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if detent == .expanded && isOnRoadDrivingLeg {
                navigationRoadAlertsPanel
            }
            journeyNavigationSummaryRow(detent: detent)
#if os(iOS)
            routeTrafficDelaySummary
#endif
            if detent == .expanded, navigationStore.state.transportMode == .car,
               let confidence = navigationStore.state.etaConfidence, confidence.level == .blocked {
                AstraNotice(confidence.explanation, symbol: "info.circle")
            }

            if detent == .expanded {
                journeyDestinationRow
            }

            if detent != .peek {
#if os(iOS)
                if showsRoadManeuverTimeline, upcomingRoadManeuvers.count > 1 {
                    VStack(alignment: .leading, spacing: 12) {
                        Button {
                            withAnimation(reduceMotion ? nil : AstraGlass.spring) {
                                journeyGuidanceExpanded.toggle()
                            }
                        } label: {
                            AstraRow(journeyGuidanceExpanded ? "Ukryj kroki" : "Pokaż wszystkie kroki",
                                     symbol: "arrow.triangle.turn.up.right.diamond.fill", tint: .astraRoute) {
                                AstraChevron(symbol: journeyGuidanceExpanded ? "chevron.up" : "chevron.down")
                            }
                        }
                        .buttonStyle(.astraPress)

                        if journeyGuidanceExpanded {
                            journeyRoadManeuverTimeline
                        }
                    }
                    .astraCard(padding: 14)
                }
#endif
                journeyNavigationQuickActions
            }
        }
    }

    func transitWalkingRemainingTime(for leg: JourneyLeg, at date: Date) -> TimeInterval? {
        guard leg.mode.uppercased() == "WALK", leg.hasResolvedWalkingGeometry else { return nil }
        if let tracking = transitProgress(for: leg),
           tracking.distanceToLegEnd.isFinite, tracking.distanceToLegEnd >= 0 {
            return tracking.distanceToLegEnd / 1.25
        }
        let scheduled = leg.arrival.timeIntervalSince(date)
        return scheduled.isFinite ? max(0, scheduled) : nil
    }

    private func transitCompactNavigationSummary(_ leg: JourneyLeg) -> some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
            let remainingStops = transitProgress(for: leg)?.stopsUntilAlighting
            let arrival = activeTransitArrival(for: leg)
            let boarding = leg.mode.uppercased() != "WALK" && transitProgress(for: leg)?.isOnVehicle != true
            let firstStop = leg.transitStops.min { $0.sequence < $1.sequence }
            let departure = firstStop.flatMap { liveTransitStop($0.stopID, for: leg)?.departure }
                ?? firstStop?.departure ?? leg.departure
            let walkingTime = transitWalkingRemainingTime(for: leg, at: context.date)
            let remainingTime = max(0, arrival.timeIntervalSince(context.date))

            HStack(spacing: 13) {
                transitNavigationLineBadge(for: leg)
                VStack(alignment: .leading, spacing: 3) {
                    Text(transitNavigationInstruction(for: leg))
                        .font(.headline)
                        .foregroundStyle(Color.naviTextPrimary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(leg.mode.uppercased() == "WALK"
                         ? (walkingTime.map { "Pieszo · około \(compactRouteTime($0))" } ?? "Dojście: trasa niedostępna")
                         : boarding ? "Odjazd \(PolishRegionalFormat.time(departure))"
                         : "\(remainingStops.map { transitStopCountText($0) + " · " } ?? "")\(compactRouteTime(remainingTime))")
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    private func transitNavigationStepPanel(_ leg: JourneyLeg, expanded: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
            let tracking = transitProgress(for: leg)
            let walking = leg.mode.uppercased() == "WALK"
            let boarding = !walking && tracking?.isOnVehicle != true
            let orderedStops = leg.transitStops.sorted { $0.sequence < $1.sequence }
            let departure = orderedStops.first.flatMap { liveTransitStop($0.stopID, for: leg)?.departure }
                ?? orderedStops.first?.departure ?? leg.departure
            let arrival = activeTransitArrival(for: leg)
            let nextStop = upcomingTransitStops(for: leg, at: context.date, tracking: tracking).first

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 13) {
                    transitNavigationLineBadge(for: leg)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(walking ? "Dojście pieszo" : boarding ? "Wsiądź na przystanku" : "Wysiądź na przystanku")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        Text(boarding ? leg.from : leg.to)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Color.naviTextPrimary)
                        if !walking {
                            Text("Kierunek: \(leg.direction ?? leg.to)")
                                .font(.subheadline)
                                .foregroundStyle(Color.naviTextSecondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }

                if walking {
                    transitWalkingStepDetails(leg, at: context.date)
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        AstraMetric(value: boarding ? PolishRegionalFormat.time(departure)
                                        : compactRouteTime(max(0, arrival.timeIntervalSince(context.date))),
                                    caption: boarding ? "Odjazd" : "Do wysiadki", emphasis: .hero)
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 6) {
                            if boarding {
                                Text(departure > context.date
                                     ? "Za \(transitETA(departure, now: context.date))" : "Sprawdź odjazd na przystanku")
                                    .font(.headline)
                            } else if let remainingStops = tracking?.stopsUntilAlighting {
                                Text(transitStopCountText(remainingStops)).font(.headline)
                            }
                            if let journey = navigationStore.state.route?.journey {
                                Text(transitTimeSourceLabel(for: leg, in: journey))
                                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                            }
                        }
                        .multilineTextAlignment(.trailing)
                    }
                    .astraCard(tint: .accentColor)

                    if let delay = displayedTransitDelay(for: leg), abs(delay) >= 30 {
                        AstraBadge(title: delayLabel(TimeInterval(delay)), symbol: "clock.badge.exclamationmark",
                                   tint: transitDelayColor(delay))
                    }
                    if !boarding, let nextStop {
                        AstraRow(nextStop.name, subtitle: "Następny przystanek",
                                 symbol: "smallcircle.filled.circle") { EmptyView() }
                    }
                }

                if expanded {
                    transitNavigationStopTimeline(
                        origin: leg.from, originTime: departure,
                        destination: leg.to, destinationTime: arrival,
                        rideDescription: walking ? "Dojście pieszo" : "Przejazd do przystanku wysiadania")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder
    private func transitWalkingStepDetails(_ leg: JourneyLeg, at date: Date) -> some View {
        AstraBadge(title: transitWalkingRemainingTime(for: leg, at: date)
                       .map { "Około \(compactRouteTime($0)) pieszo" } ?? "Dojście: trasa niedostępna",
                   symbol: "figure.walk")
        if let legs = navigationStore.state.route?.journey?.legs,
           let index = legs.firstIndex(where: { $0.id == leg.id }),
           let nextRide = legs.dropFirst(index + 1).first(where: { $0.mode.uppercased() != "WALK" }) {
            HStack(spacing: 13) {
                transitNavigationLineBadge(for: nextRide)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Następnie: \(nextRide.direction ?? nextRide.to)")
                        .font(.subheadline.weight(.semibold))
                    Text("Odjazd \(PolishRegionalFormat.time(nextRide.departure))")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Color.naviTextSecondary)
                }
            }
            .astraCard(padding: 14)
            .accessibilityElement(children: .combine)
        }
    }

    private func transitNavigationStopTimeline(origin: String,
                                               originTime: Date,
                                               destination: String,
                                               destinationTime: Date,
                                               rideDescription: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 4) {
                Circle().strokeBorder(Color.accentColor, lineWidth: 3).frame(width: 14, height: 14)
                Capsule().fill(Color.accentColor.gradient).frame(width: 4).frame(minHeight: 44)
                Circle().fill(Color.accentColor).frame(width: 14, height: 14)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                transitNavigationStopRow(origin, time: originTime, label: "Początek etapu")
                Text(rideDescription)
                    .font(.footnote)
                    .foregroundStyle(Color.naviTextSecondary)
                transitNavigationStopRow(destination, time: destinationTime, label: "Koniec etapu")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .astraCard()
    }

    private func transitNavigationStopRow(_ name: String, time: Date, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name).font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            Text(PolishRegionalFormat.time(time))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.naviTextSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(name), \(PolishRegionalFormat.time(time))")
    }

    @ViewBuilder
    private func transitNavigationLineBadge(for leg: JourneyLeg) -> some View {
        if let line = leg.line, !line.isEmpty {
            AstraLineBadge(line: line,
                           color: mapTransitColor(leg.lineColorHex ?? NaviAstraColorPalette.transitFallback),
                           symbol: transitLegSymbol(for: leg), large: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Linia \(line)")
        } else {
            AstraIconTile(symbol: transitLegSymbol(for: leg), size: 44, filled: true)
        }
    }

    private func transitNavigationInstruction(for leg: JourneyLeg) -> String {
        if leg.mode.uppercased() == "WALK" { return "Idź do \(leg.to)" }
        if transitProgress(for: leg)?.isOnVehicle != true { return "Wsiądź na \(leg.from)" }
        return "Wysiądź na \(leg.to)"
    }

    private func activeTransitArrival(for leg: JourneyLeg) -> Date {
        guard let finalStop = leg.transitStops.max(by: { $0.sequence < $1.sequence }) else {
            return leg.arrival
        }
        return liveTransitStop(finalStop.stopID, for: leg)?.arrival ?? finalStop.arrival
    }

    private func journeyNavigationSummaryRow(detent: NavigationBottomSheetDetent) -> some View {
        let remainingTime = journeyRemainingTime
        let remainingDistance = navigationStore.state.progress?.remainingDistance

        return Button {
            guard !isMapBottomSheetDragging else { return }
            navigationPanelDetent = detent == .expanded ? .medium : .expanded
        } label: {
            HStack(alignment: .lastTextBaseline, spacing: 16) {
                AstraMetric(value: remainingTime.map(arrivalTime) ?? "—", caption: "Przyjazd",
                            tint: .accentColor, emphasis: .hero)
                    .layoutPriority(1)
                AstraMetric(value: remainingTime.map(journeyMetricTime) ?? "—", caption: "Pozostało")
                    .frame(maxWidth: .infinity, alignment: .leading)
                AstraMetric(value: remainingDistance.map(distance) ?? "—", caption: "Do celu")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(journeyETAAccessibilityLabel(time: remainingTime, distance: remainingDistance))
        .accessibilityHint(detent == .expanded ? "Zwiń panel prowadzenia" : "Rozwiń panel prowadzenia")
    }

    private var journeyNavigationQuickActions: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 10)], spacing: 10) {
            Menu {
                mapLayerMenuActions
            } label: {
                AstraTileLabel(title: "Wygląd i warstwy", symbol: "square.3.layers.3d", tint: .astraSuccess)
            }
            .accessibilityLabel("Wygląd i warstwy mapy")

            if supportsActiveTripTrafficDetails {
                Button { appRouter.present(.trafficDetails) } label: {
                    AstraTileLabel(title: "Ruch na żywo", symbol: "car.2.fill", tint: .astraWarning)
                }
            }

            if supportsActiveTripDestinationParking {
                Button { presentNearby(.parking, nearDestination: true) } label: {
                    AstraTileLabel(title: "Parking przy celu", symbol: "parkingsign", tint: .astraInfo)
                }
            }
        }
        .buttonStyle(.astraPress)
    }

    private var journeyNavigationPrimaryActions: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(activeJourneyNearbyCategories) { category in
                    Button(category.title, systemImage: category.symbol) {
                        presentNearbyAfterMenuDismissal(category)
                    }
                }
            } label: {
                AstraActionLabel(title: "Po trasie", symbol: "magnifyingglass")
            }

            if supportsActiveTripWaypoints {
                Button {
                    addingWaypoint = true
                    appRouter.present(.search)
                } label: {
                    AstraActionLabel(title: "Dodaj przystanek", symbol: "plus", kind: .secondary)
                }
                .disabled(navigationStore.state.waypoints.count >= 8)
            }
        }
        .buttonStyle(.astraPress)
    }

    @ViewBuilder
    private var journeyNextStepPreview: some View {
        if showsRoadManeuverTimeline, let next = nextRoadManeuverAfterCurrent {
            HStack(spacing: 12) {
                ManeuverLens(maneuver: next.maneuver, size: 36, filled: false)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Następnie: \(next.maneuver.displayInstruction)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.naviTextPrimary)
                        .lineLimit(2)
                    if let streetLine = next.maneuver.streetLine {
                        Text(streetLine)
                            .font(.caption)
                            .foregroundStyle(Color.naviTextSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let stepDistance = next.distance, stepDistance > 0 {
                    Text("potem za \(distance(stepDistance))")
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.naviTextSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Następnie: \(next.maneuver.displayInstruction)\(next.distance.map { ", po bieżącym manewrze za \(distance($0))" } ?? "")")
        }
    }

    private var nextRoadManeuverAfterCurrent: (maneuver: Maneuver, distance: Double?)? {
        guard let route = navigationStore.state.route,
              let progress = navigationStore.state.progress,
              progress.geometryRouteID == route.id,
              let current = progress.nextManeuver,
              let currentIndex = route.maneuvers.firstIndex(where: { $0.id == current.id }),
              route.maneuvers.indices.contains(currentIndex + 1) else { return nil }

        let next = route.maneuvers[currentIndex + 1]
        return (next, routeDistance(from: current.shapeIndex,
                                    through: next.shapeIndex,
                                    on: route.coordinates))
    }

    /// Krótki zapis, który mieści się w kolumnie podsumowania także przy trasach dłuższych niż godzina.
    private func journeyMetricTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "—" }
        let totalMinutes = max(1, Int(ceil(seconds / 60)))
        guard totalMinutes >= 60 else { return "\(totalMinutes) min" }
        return totalMinutes % 60 == 0 ? "\(totalMinutes / 60) h" : "\(totalMinutes / 60) h \(totalMinutes % 60) min"
    }

    private var journeyRemainingTime: TimeInterval? {
        if navigationStore.state.transportMode == .transit,
           let arrival = navigationStore.state.route?.journey?.arrival {
            return max(0, arrival.timeIntervalSinceNow)
        }
        return navigationStore.state.progress?.remainingTime
    }

    private var showsRoadManeuverTimeline: Bool {
        switch navigationStore.state.transportMode {
        case .car, .walking, .bicycle: true
        case .transit: false
        }
    }

    private var upcomingRoadManeuvers: [Maneuver] {
        guard let route = navigationStore.state.route, !route.maneuvers.isEmpty else { return [] }
        guard let progress = navigationStore.state.progress,
              progress.geometryRouteID == route.id else { return route.maneuvers }
        guard let nextManeuver = progress.nextManeuver,
              let index = route.maneuvers.firstIndex(where: { $0.id == nextManeuver.id }) else { return [] }
        return Array(route.maneuvers.dropFirst(index))
    }

    private var journeyRoadManeuverStartShapeIndex: Int {
        guard let route = navigationStore.state.route,
              let progress = navigationStore.state.progress,
              progress.geometryRouteID == route.id,
              let current = progress.nextManeuver else { return 0 }
        return current.shapeIndex
    }

    @ViewBuilder
    private var journeyRoadManeuverTimeline: some View {
        if let route = navigationStore.state.route {
            let upcoming = upcomingRoadManeuvers
            let maneuvers = Array(upcoming.dropFirst())
            VStack(alignment: .leading, spacing: 14) {
                if route.maneuvers.isEmpty {
                    AstraNotice("Instrukcje manewrów niedostępne", symbol: "info.circle")
                } else if !maneuvers.isEmpty {
                    // Lista przewija się razem z panelem. Osobne przewijanie w środku
                    // zwijało panel podczas powrotu na początek listy.
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(maneuvers.enumerated()), id: \.element.id) { index, maneuver in
                            let previousShapeIndex = index == 0
                                ? (upcoming.first?.shapeIndex ?? journeyRoadManeuverStartShapeIndex)
                                : maneuvers[index - 1].shapeIndex
                            journeyRoadManeuverRow(
                                maneuver,
                                distanceToStep: routeDistance(
                                    from: previousShapeIndex,
                                    through: maneuver.shapeIndex,
                                    on: route.coordinates))
                        }
                    }
                }
                RouteInformationView(route: route).id(route.id)
            }
        }
    }

    private func journeyRoadManeuverRow(_ maneuver: Maneuver, distanceToStep: Double?) -> some View {
        HStack(alignment: .top, spacing: 13) {
            ManeuverLens(maneuver: maneuver, size: 38, filled: false)

            VStack(alignment: .leading, spacing: 2) {
                Text(maneuver.displayInstruction)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.naviTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let streetLine = maneuver.streetLine {
                    Text(streetLine)
                        .font(.footnote)
                        .foregroundStyle(Color.naviTextSecondary)
                        .lineLimit(1)
                }
                ManeuverInformationView(maneuver: maneuver)
            }
            Spacer(minLength: 4)
            if let distanceToStep, distanceToStep > 0 {
                Text(distance(distanceToStep))
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.naviTextSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, minHeight: AstraGlass.target, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func routeDistance(from startIndex: Int, through endIndex: Int,
                               on coordinates: [Coordinate]) -> Double? {
        guard startIndex >= 0, endIndex > startIndex,
              endIndex < coordinates.count else { return nil }
        var totalDistance = 0.0
        for index in startIndex..<endIndex {
            totalDistance += coordinates[index].distance(to: coordinates[index + 1])
        }
        return totalDistance
    }

    private func journeyETAAccessibilityLabel(time remainingTime: TimeInterval?, distance remainingDistance: Double?) -> String {
        switch (remainingTime, remainingDistance) {
        case let (remainingTime?, remainingDistance?):
            "Przyjazd o \(arrivalTime(remainingTime)), pozostało \(distance(remainingDistance)) i \(time(remainingTime))"
        case let (remainingTime?, nil):
            "Przyjazd o \(arrivalTime(remainingTime)), pozostało \(time(remainingTime))"
        case let (nil, remainingDistance?):
            "Pozostało \(distance(remainingDistance))"
        case (nil, nil):
            "Dane przyjazdu niedostępne"
        }
    }

    var journeyDestinationRow: some View {
        AstraRow(activeJourneyTargetText,
                 subtitle: currentJourneyLeg?.following.map { "Po dotarciu: \($0.name)" },
                 symbol: "flag.checkered", filledIcon: true) { EmptyView() }
            .astraCard(padding: 14)
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    var journeyActionsGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 8)], spacing: 8) {
            if activeJourneyNearbyCategories.count == 1,
               let category = activeJourneyNearbyCategories.first {
                Button { presentNearby(category) } label: {
                    journeyActionLabel("\(category.title) po drodze", symbol: category.symbol)
                }
            } else {
                Menu {
                    ForEach(activeJourneyNearbyCategories) { category in
                        Button(category.title, systemImage: category.symbol) {
                            presentNearbyAfterMenuDismissal(category)
                        }
                    }
                } label: {
                    journeyActionLabel("Po trasie", symbol: "magnifyingglass")
                }
            }
#if os(macOS)
            if supportsActiveTripWaypoints {
                Button {
                    addingWaypoint = true
                    appRouter.present(.search)
                } label: {
                    journeyActionLabel("Przystanek", symbol: "plus.circle")
                }
                .disabled(navigationStore.state.waypoints.count >= 8)
            }
            Button {
                navigationStore.showRouteOverview()
                withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                    navigationPanelExpanded = false
                }
            } label: {
                journeyActionLabel("Cała trasa", symbol: "map")
            }
#endif
            if supportsActiveTripRoadPreferences {
                Button {
                    routePlanningStore.loadPreferences(from: navigationStore)
                    appRouter.present(.routeSettings)
                } label: {
                    journeyActionLabel("Opcje trasy",
                                       symbol: "slider.horizontal.3")
                }
            }
            journeyMapLayersMenu
            if supportsActiveTripTrafficDetails {
                Button { appRouter.present(.trafficDetails) } label: {
                    journeyActionLabel("Ruch na żywo", symbol: "car.side")
                }
            }
            if supportsActiveTripDestinationParking {
                Button { presentNearby(.parking, nearDestination: true) } label: {
                    journeyActionLabel("Parking na miejscu", symbol: "parkingsign.circle")
                }
            }
        }
        .buttonStyle(.plain)
    }

    var desktopJourneyPanel: some View {
        VStack(spacing: 12) {
            Button {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                    navigationPanelExpanded.toggle()
                }
            } label: {
                HStack(spacing: 0) {
                    metric(value: time(navigationStore.state.progress?.remainingTime ?? 0), caption: "do celu")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    metric(value: distance(navigationStore.state.progress?.remainingDistance ?? 0), caption: "pozostało")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    metric(value: arrivalTime(navigationStore.state.progress?.remainingTime ?? 0), caption: navigationArrivalCaption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: navigationPanelExpanded ? "chevron.down" : "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.naviTextSecondary)
                        .padding(.leading, 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(navigationPanelExpanded ? "Zwiń panel prowadzenia" : "Rozwiń panel prowadzenia")
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { value in
                if value.translation.height < -35 {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) { navigationPanelExpanded = true }
                } else if value.translation.height > 35 {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) { navigationPanelExpanded = false }
                }
            })

            if navigationStore.state.transportMode == .transit, let transitLeg = activeTransitLeg {
                if transitLeg.mode == "WALK" {
                    transitWalkNavigationCard(transitLeg)
                } else {
                    transitNavigationCard(transitLeg)
                }
            } else if let currentLeg = currentJourneyLeg {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "flag.checkered")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 30, height: 30)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(activeJourneyTargetText)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if let following = currentLeg.following {
                            Text("Po dotarciu: \(following.name)")
                                .font(.caption)
                                .foregroundStyle(Color.naviTextSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityElement(children: .combine)
            }

            if navigationPanelExpanded {
                Divider()
                Text("W trakcie podróży")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                journeyActionsGrid
                if navigationStore.state.transportMode == .transit {
                    transitJourneyTimeline
                }
                Divider()
                Button(role: .destructive) { navigationStore.stop() } label: {
                    Label("Zakończ nawigację", systemImage: "stop.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(Color(naviHex: NaviAstraColorPalette.danger))
                        .background(Color(naviHex: NaviAstraColorPalette.danger).opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .modifier(NavigationGlassSurface(radius: 23))
    }

    func journeyActionLabel(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.naviTextPrimary)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .padding(.horizontal, 12)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
    }

    var currentJourneyLeg: (current: Destination, following: Destination?)? {
        guard let route = navigationStore.state.route, let destination = navigationStore.state.destination else { return nil }
        var stops = navigationStore.state.waypoints + navigationStore.state.evChargingStops
        if !stops.contains(where: { $0.coordinate == destination.coordinate }) { stops.append(destination) }
        let ordered = stops.compactMap { stop -> (Destination, Double)? in
            guard let projection = MapMatcher.project(stop.coordinate, onto: route.coordinates) else { return nil }
            return (stop, projection.alongRoute)
        }.sorted { $0.1 < $1.1 }
        guard !ordered.isEmpty else { return (destination, nil) }
        let routeLength = zip(route.coordinates, route.coordinates.dropFirst())
            .reduce(0.0) { $0 + $1.0.distance(to: $1.1) }
        let progressFraction = route.distance > 0
            ? (navigationStore.state.progress?.traveledDistance ?? 0) / route.distance : 0
        let traveledGeometry = routeLength * max(0, min(1, progressFraction))
        let currentIndex = ordered.firstIndex { $0.1 > traveledGeometry + 30 } ?? (ordered.count - 1)
        return (ordered[currentIndex].0,
                ordered.indices.contains(currentIndex + 1) ? ordered[currentIndex + 1].0 : nil)
    }

    var activeTransitLegIndex: Int? {
        guard let legs = navigationStore.state.route?.journey?.legs, !legs.isEmpty else { return nil }
        if let tracked = navigationStore.state.transitProgress?.legIndex, legs.indices.contains(tracked) {
            return tracked
        }
        return legs.firstIndex { leg in
            let liveArrival = liveTransitTripDetails?.tripID == leg.tripID
                ? liveTransitTripDetails?.nextStops.last?.arrival : nil
            return (liveArrival ?? leg.arrival) > Date()
        } ?? legs.indices.last
    }

    var activeTransitLeg: JourneyLeg? {
        guard let legs = navigationStore.state.route?.journey?.legs,
              let index = activeTransitLegIndex, legs.indices.contains(index) else { return nil }
        return legs[index]
    }

    func transitProgress(for leg: JourneyLeg) -> TransitNavigationProgress? {
        guard let legs = navigationStore.state.route?.journey?.legs,
              let progress = navigationStore.state.transitProgress,
              legs.indices.contains(progress.legIndex),
              legs[progress.legIndex].id == leg.id else { return nil }
        return progress
    }

    func liveTransitDetails(for leg: JourneyLeg) -> TransitTripDetails? {
        guard liveTransitTripDetails?.tripID == leg.tripID else { return nil }
        return liveTransitTripDetails
    }

    func liveTransitStop(_ stopID: String, for leg: JourneyLeg) -> TransitJourneyStop? {
        guard let details = liveTransitDetails(for: leg) else { return nil }
        return details.nextStops.first(where: { $0.stopID == stopID })
            ?? details.pastStops.first(where: { $0.stopID == stopID })
    }

    func displayedTransitDelay(for leg: JourneyLeg) -> Int? {
        let liveAlightingDelay = leg.transitStops.last.flatMap {
            liveTransitStop($0.stopID, for: leg)?.delaySeconds
        }
        let liveUpcomingDelay = liveTransitDetails(for: leg)?.nextStops
            .first(where: { $0.delaySeconds != nil })?.delaySeconds
        return liveAlightingDelay ?? liveUpcomingDelay ?? leg.delaySeconds
    }

    func hasLiveTransitUpdate(for leg: JourneyLeg) -> Bool {
        guard navigationStore.state.route?.journey?.realtimeFreshness == .live else { return false }
        guard let details = liveTransitDetails(for: leg) else { return false }
        return details.nextStops.contains(where: { $0.hasRealtime })
            || details.pastStops.contains(where: { $0.hasRealtime })
    }

    func transitTimeSourceLabel(for leg: JourneyLeg, in journey: Journey) -> String {
        guard leg.realTime || hasLiveTransitUpdate(for: leg) else { return "wg rozkładu" }
        switch journey.realtimeFreshness {
        case .live: return "Na żywo"
        case .degraded: return "Aktualizacja opóźniona"
        case .stale: return "Godzina niepotwierdzona"
        case .unavailable: return "Godzina niepotwierdzona"
        }
    }

    func transitRealtimeStatus(for journey: Journey) -> String {
        if journey.sourceID != nil {
            return journey.realtimeFeedAvailable
                ? "Odjazdy z aktualizacjami"
                : "Odjazdy według rozkładu"
        }
        let time = journey.realtimeFeedUpdatedAt.map { PolishRegionalFormat.time($0) }
        switch journey.realtimeFreshness {
        case .live:
            return "Odjazdy na żywo · \(time ?? "teraz")"
        case .degraded:
            return time.map { "Ostatnia aktualizacja: \($0)" } ?? "Aktualizacja odjazdów opóźniona"
        case .stale:
            return "Odjazdy według rozkładu"
        case .unavailable:
            return "Odjazdy według rozkładu"
        }
    }

    func transitFreshnessIndicator(for journey: Journey) -> some View {
        let presentation = switch journey.realtimeFreshness {
        case .live: ("dot.radiowaves.left.and.right", Color.astraSuccess)
        case .degraded: ("clock.badge.exclamationmark", Color.astraWarning)
        case .stale: ("clock", Color.naviTextInactive)
        case .unavailable: ("minus.circle", Color.astraInfo)
        }
        return AstraBadge(title: transitRealtimeStatus(for: journey), symbol: presentation.0, tint: presentation.1)
            .accessibilityElement(children: .combine)
    }

    func refreshTransitJourneyDetails() async {
        guard navigationStore.state.transportMode == .transit else {
            transitStore.clearJourneySelection()
            navigationStore.updateTransitTripDetails(nil, tripID: nil)
            return
        }
        while !Task.isCancelled {
            await navigationStore.refreshTransitRouteIfNeeded()
            guard !Task.isCancelled else { return }
            let legs = navigationStore.state.route?.journey?.legs ?? []
            let activeIndex = activeTransitLegIndex ?? 0
            let nextRide = legs.indices.first { index in
                index >= activeIndex && legs[index].tripID != nil
            }.map { legs[$0] }
            if let leg = nextRide, let tripID = leg.tripID {
                let tripDetails: TransitTripDetails?
                if tripID.hasPrefix(TransitousTransitDataProvider.tripIDPrefix) {
                    tripDetails = await transitStore.tripDetails(
                        tripID: tripID, fromStopID: leg.transitStops.first?.stopID)
                } else if let serviceDate = leg.serviceDate,
                          let sequence = leg.transitStops.first?.sequence {
                    tripDetails = await transitStore.tripDetails(
                        tripID: tripID, serviceDate: serviceDate, fromStopSequence: sequence,
                        scheduleShiftSeconds: leg.scheduleShiftSeconds,
                        frequencyStartSeconds: leg.frequencyStartSeconds,
                        frequencyHeadwaySeconds: leg.frequencyHeadwaySeconds,
                        isFrequencyEstimate: leg.isFrequencyEstimate)
                } else {
                    tripDetails = nil
                }
                guard !Task.isCancelled else { return }
                navigationStore.updateTransitTripDetails(tripDetails, tripID: tripID)
                let lineDetails: TransitLineDetails?
                if selectedTransitRouteID == leg.routeID, let selectedTransitLine {
                    lineDetails = selectedTransitLine
                } else if let routeID = leg.routeID {
                    lineDetails = await transitStore.lineDetails(for: routeID)
                } else {
                    lineDetails = nil
                }
                transitStore.selectJourney(leg, tripDetails: tripDetails, lineDetails: lineDetails)
            } else {
                transitStore.clearJourneySelection()
                navigationStore.updateTransitTripDetails(nil, tripID: nil)
            }
            try? await Task.sleep(for: .seconds(30))
        }
    }

    func transitWalkNavigationCard(_ leg: JourneyLeg) -> some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
            let remaining = transitWalkingRemainingTime(for: leg, at: context.date)
            let nextRide = navigationStore.state.route?.journey?.legs.first {
                $0.mode != "WALK" && $0.departure >= leg.arrival && $0.from == leg.to
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "figure.walk").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.accentColor).frame(width: 36, height: 36)
                        .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Idź do \(leg.to)").font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(remaining.map { "Pieszo · około \(compactRouteTime($0))" } ?? "Dojście: trasa niedostępna")
                            .font(.caption).foregroundStyle(Color.naviTextSecondary)
                    }
                    Spacer(minLength: 0)
                    if let nextRide {
                        Text(PolishRegionalFormat.time(nextRide.departure))
                            .font(.caption.monospacedDigit()).foregroundStyle(Color.naviTextSecondary)
                    }
                }
                if let nextRide {
                    HStack(spacing: 7) {
                        Text(nextRide.line ?? "MPK").font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 4)
                            .background(mapTransitColor(nextRide.lineColorHex ?? NaviAstraColorPalette.transitFallback), in: RoundedRectangle(cornerRadius: 7))
                        Text("Następnie · \(nextRide.to)").font(.caption).lineLimit(1)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.055), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    func transitNavigationCard(_ leg: JourneyLeg) -> some View {
        TimelineView(.periodic(from: .now, by: 20.0)) { context in
            let tracking = transitProgress(for: leg)
            let upcoming = leg.transitStops.filter { $0.arrival > context.date }
            let liveDetails = liveTransitTripDetails?.tripID == leg.tripID ? liveTransitTripDetails : nil
            let liveUpcoming = liveDetails?.nextStops.filter { $0.arrival > context.date } ?? []
            let alightingStopID = leg.transitStops.last?.stopID
            let liveAlightingStop = (liveDetails?.pastStops ?? []).first(where: { $0.stopID == alightingStopID })
                ?? (liveDetails?.nextStops ?? []).first(where: { $0.stopID == alightingStopID })
            let nextStop = tracking?.nextStop ?? liveUpcoming.first ?? upcoming.first
            let displayedDelay = displayedTransitDelay(for: leg)
            let displayedArrival = liveAlightingStop?.arrival ?? leg.arrival
            let minutesUntilDeparture = max(0, Int(ceil(leg.departure.timeIntervalSince(context.date) / 60)))
            let scheduledProgress = leg.transitStops.isEmpty ? 0 :
                Double(leg.transitStops.count - upcoming.count) / Double(leg.transitStops.count)
            let progress = tracking?.legFraction ?? scheduledProgress
            let stopsRemaining = tracking?.stopsUntilAlighting ?? upcoming.count
            let upcomingStops = upcomingTransitStops(for: leg, at: context.date, tracking: tracking)
            let isStopListExpanded = expandedTransitStopsLegID == leg.id
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text(leg.line ?? "MPK")
                        .font(.headline.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white).frame(minWidth: 42, minHeight: 34)
                        .background(mapTransitColor(leg.lineColorHex ?? NaviAstraColorPalette.transitFallback), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(leg.to).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(minutesUntilDeparture > 0
                             ? "Odjazd za \(transitETA(leg.departure, now: context.date))"
                             : "W podróży · do \(leg.to)")
                            .font(.caption).foregroundStyle(Color.naviTextSecondary)
                    }
                    Spacer(minLength: 0)
                    Text(compactRouteTime(max(0, displayedArrival.timeIntervalSince(context.date))))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                if let nextStop {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.accentColor)
                        Text(minutesUntilDeparture > 0 ? "Wsiądź na \(leg.from)" : "Następny · \(nextStop.name)")
                            .font(.subheadline.weight(.medium)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(minutesUntilDeparture > 0
                             ? PolishRegionalFormat.time(leg.departure)
                             : transitETA(nextStop.arrival, now: context.date))
                            .font(.caption.monospacedDigit()).foregroundStyle(Color.naviTextSecondary)
                    }
                }
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.18))
                        Capsule().fill(Color.accentColor).frame(width: max(8, geometry.size.width * min(1, max(0, progress))))
                        HStack(spacing: 0) {
                            ForEach(leg.transitStops.indices, id: \.self) { index in
                                Circle().fill(Double(index) / Double(max(1, leg.transitStops.count - 1)) <= progress
                                              ? .white : Color.secondary.opacity(0.55))
                                    .frame(width: 5, height: 5)
                                if index < leg.transitStops.count - 1 { Spacer(minLength: 0) }
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                }
                .frame(height: 8)
                if !leg.transitStops.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            expandedTransitStopsLegID = isStopListExpanded ? nil : leg.id
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text("Jeszcze \(transitStopCountText(stopsRemaining)) do \(leg.to)")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 0)
                            Image(systemName: isStopListExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(Color.naviTextSecondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isStopListExpanded
                                        ? "Zwiń listę przystanków do \(leg.to)"
                                        : "Pokaż \(transitStopCountText(stopsRemaining)) do \(leg.to)")

                    if isStopListExpanded {
                        transitUpcomingStopsTimeline(leg, stops: upcomingStops,
                                                     activeStopID: nextStop?.stopID)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                } else {
                    Text("Jeszcze \(transitStopCountText(stopsRemaining)) do \(leg.to)")
                        .font(.caption).foregroundStyle(Color.naviTextSecondary)
                }
                if let delay = displayedDelay, abs(delay) >= 30 {
                    Text("Rozkład \(PolishRegionalFormat.time(leg.departure)) · \(delayLabel(TimeInterval(delay)))")
                        .font(.caption).foregroundStyle(transitDelayColor(delay))
                } else if liveDetails?.nextStops.first?.hasRealtime == true {
                    Label("Aktualizacja na żywo", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption).foregroundStyle(Color.naviTextSecondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.055), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    func upcomingTransitStops(for leg: JourneyLeg, at date: Date,
                              tracking: TransitNavigationProgress?) -> [TransitJourneyStop] {
        let stops = leg.transitStops.sorted { $0.sequence < $1.sequence }
        guard !stops.isEmpty else { return [] }

        let liveNextStopID = liveTransitDetails(for: leg)?.nextStops.first?.stopID
        let nextStopID = tracking?.nextStop?.stopID ?? liveNextStopID
        let firstUpcomingIndex = nextStopID.flatMap { stopID in
            stops.firstIndex(where: { $0.stopID == stopID })
        } ?? stops.firstIndex(where: { $0.arrival > date })
            .map { max($0, leg.departure > date ? 1 : 0) }

        guard let firstUpcomingIndex else { return [] }
        return Array(stops.dropFirst(firstUpcomingIndex))
    }

    func transitStopCountText(_ count: Int) -> String {
        let absoluteCount = abs(count)
        let lastTwoDigits = absoluteCount % 100
        let lastDigit = absoluteCount % 10
        let noun: String
        if absoluteCount == 1 {
            noun = "przystanek"
        } else if (2...4).contains(lastDigit) && !(12...14).contains(lastTwoDigits) {
            noun = "przystanki"
        } else {
            noun = "przystanków"
        }
        return "\(count) \(noun)"
    }

    func transitUpcomingStopsTimeline(_ leg: JourneyLeg, stops: [TransitJourneyStop],
                                     activeStopID: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let journey = navigationStore.state.route?.journey {
                transitFreshnessIndicator(for: journey)
                if let headway = journey.frequencyEstimateHeadwaySeconds {
                    Label("Odjazdy orientacyjne co \(max(1, Int((Double(headway) / 60).rounded()))) min",
                          systemImage: "clock.badge.questionmark")
                        .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                }
            }

            if stops.isEmpty {
                Text("Lista przystanków niedostępna")
                    .font(.footnote)
                    .foregroundStyle(Color.naviTextSecondary)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                        transitUpcomingStopRow(stop, leg: leg, isNext: stop.stopID == activeStopID,
                                               isLast: index == stops.count - 1)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func transitUpcomingStopRow(_ stop: TransitJourneyStop, leg: JourneyLeg,
                                        isNext: Bool, isLast: Bool) -> some View {
        let liveStop = liveTransitStop(stop.stopID, for: leg)
        let color = mapTransitColor(leg.lineColorHex ?? NaviAstraColorPalette.transitFallback)
        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 2) {
                Circle()
                    .fill(isNext ? AnyShapeStyle(color) : AnyShapeStyle(color.opacity(0.35)))
                    .frame(width: isNext ? 13 : 9, height: isNext ? 13 : 9)
                    .frame(width: 13, height: 18)
                if !isLast {
                    Capsule().fill(color.opacity(0.35)).frame(width: 3).frame(minHeight: 18, maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(stop.name)
                        .font(.subheadline.weight(isNext ? .bold : .medium))
                        .foregroundStyle(isNext ? Color.naviTextPrimary : Color.naviTextSecondary)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text(PolishRegionalFormat.time(liveStop?.arrival ?? stop.arrival))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(isNext ? Color.naviTextPrimary : Color.naviTextSecondary)
                }
                HStack(spacing: 6) {
                    if isNext { Text("Następny przystanek") }
                    if let liveStop, liveStop.hasRealtime, let journey = navigationStore.state.route?.journey {
                        Text(transitTimeSourceLabel(for: leg, in: journey))
                    }
                    if let delay = liveStop?.delaySeconds, abs(delay) >= 30 {
                        Text(delayLabel(TimeInterval(delay))).foregroundStyle(transitDelayColor(delay))
                    }
                }
                .font(.caption)
                .foregroundStyle(Color.naviTextSecondary)
                .lineLimit(1)
            }
            .padding(.bottom, isLast ? 0 : 12)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    var transitJourneyTimeline: some View {
        Group {
            if let journey = navigationStore.state.route?.journey {
                VStack(alignment: .leading, spacing: 16) {
                    transitFreshnessIndicator(for: journey)
                    ForEach(journey.legs) { leg in
                        transitTimelineLeg(leg)
                    }
                    ForEach(Array(journey.alerts.enumerated()), id: \.offset) { _, alert in
                        AstraNotice(alert, symbol: "exclamationmark.triangle.fill", tint: .astraWarning)
                    }
                }
            }
        }
    }

    private func transitTimelineLeg(_ leg: JourneyLeg) -> some View {
        let tracking = transitProgress(for: leg)
        let nextStopID = tracking?.nextStop?.stopID
            ?? liveTransitDetails(for: leg)?.nextStops.first?.stopID
        let upcomingStops = upcomingTransitStops(for: leg, at: Date(), tracking: tracking)
        let stopsRemaining = tracking?.stopsUntilAlighting ?? upcomingStops.count
        let isStopsExpanded = expandedTransitTimelineLegID == leg.id
        let color = leg.mode == "WALK" ? Color.accentColor
            : mapTransitColor(leg.lineColorHex ?? NaviAstraColorPalette.transitFallback)

        return HStack(alignment: .top, spacing: 13) {
            AstraIconTile(symbol: transitLegSymbol(for: leg), tint: color, filled: leg.mode != "WALK")
            VStack(alignment: .leading, spacing: 5) {
                if leg.mode == "WALK" {
                    Text("Idź do \(leg.to)")
                        .font(.subheadline.weight(.semibold))
                } else {
                    HStack(spacing: 8) {
                        AstraLineBadge(line: leg.line ?? "Komunikacja", color: color)
                        Text(leg.direction ?? leg.to)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                    }
                    if let operatorName = leg.operatorName, !operatorName.isEmpty {
                        Text(operatorName).font(.caption).foregroundStyle(Color.naviTextSecondary)
                    }
                }
                Text("\(transitLegTimeDescription(leg)) · \(leg.from) → \(leg.to)")
                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                if leg.mode != "WALK", !leg.transitStops.isEmpty {
                    Button {
                        withAnimation(reduceMotion ? nil : AstraGlass.spring) {
                            expandedTransitTimelineLegID = isStopsExpanded ? nil : leg.id
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(transitStopCountText(stopsRemaining))
                            Image(systemName: isStopsExpanded ? "chevron.up" : "chevron.down").imageScale(.small)
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.astraPress)
                    .accessibilityLabel(isStopsExpanded
                                        ? "Zwiń listę przystanków linii \(leg.line ?? "")"
                                        : "Pokaż przystanki linii \(leg.line ?? "")")

                    if isStopsExpanded {
                        transitUpcomingStopsTimeline(
                            leg,
                            stops: upcomingStops,
                            activeStopID: nextStopID ?? upcomingStops.first?.stopID)
                            .transition(.opacity)
                    }
                }
                if let delay = displayedTransitDelay(for: leg), abs(delay) >= 30 {
                    AstraBadge(title: delayLabel(TimeInterval(delay)), symbol: "clock.badge.exclamationmark",
                               tint: transitDelayColor(delay))
                } else if hasLiveTransitUpdate(for: leg) {
                    AstraBadge(title: "Na żywo", symbol: "dot.radiowaves.left.and.right", tint: .astraSuccess)
                }
            }
            Spacer(minLength: 0)
        }
    }

    func transitLegTimeDescription(_ leg: JourneyLeg) -> String {
        func time(_ date: Date) -> String { PolishRegionalFormat.time(date) }
        let departure: String
        if let planned = leg.scheduledDeparture,
           abs(leg.departure.timeIntervalSince(planned)) >= 30 {
            departure = "\(time(planned)) plan. → \(time(leg.departure)) est."
        } else {
            departure = time(leg.departure)
        }
        let arrival: String
        if let planned = leg.scheduledArrival,
           abs(leg.arrival.timeIntervalSince(planned)) >= 30 {
            arrival = "\(time(planned)) plan. → \(time(leg.arrival)) est."
        } else {
            arrival = time(leg.arrival)
        }
        return "\(departure)–\(arrival)"
    }

    func transitLegSymbol(for leg: JourneyLeg) -> String {
        switch leg.mode.uppercased() {
        case "WALK": "figure.walk"
        case "TRAM": "tram.fill"
        case "SUBWAY", "METRO": "tram.fill"
        case "RAIL", "REGIONAL_RAIL", "REGIONAL_FAST_RAIL", "SUBURBAN", "SUBURBAN_RAIL",
             "LONG_DISTANCE", "NIGHT_RAIL", "HIGHSPEED_RAIL": "train.side.front.car"
        case "FERRY": "ferry.fill"
        case "BIKE": "bicycle"
        default: "bus.fill"
        }
    }

    var arrivalCard: some View {
#if os(iOS)
        arrivalSummaryContent
#else
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                Image(systemName: "checkmark")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Color(naviHex: NaviAstraColorPalette.success), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(arrivalTitle)
                        .font(.headline)
                    Text(navigationStore.state.destination?.name ?? "Podróż zakończona")
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                        .lineLimit(1)
                }
                Spacer()
            }

            if let trip = navigationStore.state.lastTrip {
                HStack(spacing: 0) {
                    metric(value: distance(trip.distanceMeters), caption: arrivalDistanceCaption)
                    Spacer()
                    metric(value: time(trip.duration), caption: "czas")
                    Spacer()
                    metric(value: arrivalSummaryMetric.value, caption: arrivalSummaryMetric.caption)
                }
                HStack(spacing: 0) {
                    metric(value: timeAllowingZero(trip.stoppedSeconds), caption: "postój")
                    Spacer()
                    metric(value: "\(trip.rerouteCount)", caption: "przeliczenia")
                    Spacer()
                    if let delay = trip.delaySeconds {
                        metric(value: delayLabel(delay), caption: "względem ETA")
                    } else {
                        metric(value: "—", caption: "względem ETA")
                    }
                }
            }

            if let trip = navigationStore.state.lastTrip, trip.transportMode == .car,
               let estimate = energyStore.estimate(for: trip, trips: placeStore.trips) {
                EnergyCostLabel(estimate: estimate)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .modifier(NavigationGlassSurface(radius: 19))
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
            }

            arrivalDrivingScoreSummary

            arrivalParkedCarPrompt

            Button {
                navigationStore.stop()
            } label: {
                Text("Zamknij podsumowanie")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(17)
        .modifier(NavigationGlassSurface(radius: 25))
#endif
    }

#if os(iOS)
    func arrivalSuccessPanel(summary: some View, bottomInset: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 40, style: .continuous)

        return VStack(spacing: 0) {
            summary
                .scrollBounceBehavior(.basedOnSize)

            AstraActionButton("Zakończ trasę", symbol: "checkmark") {
                navigationStore.stop()
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, max(18, bottomInset))
            .fixedSize(horizontal: false, vertical: true)
        }
        .clipShape(shape)
        .modifier(AstraPanelSurface(shape: shape, density: 0.55))
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }

    private var arrivalSummaryContent: some View {
        VStack(spacing: 18) {
            ArrivalCelebration()
                .frame(height: 112)
                .padding(.top, 14)

            VStack(spacing: 4) {
                Text(arrivalTitle)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                    .foregroundStyle(Color.naviTextPrimary)
                Text(navigationStore.state.lastTrip?.destination.name ?? navigationStore.state.destination?.name ?? "Podróż zakończona")
                    .font(.body)
                    .foregroundStyle(Color.naviTextSecondary)
                    .lineLimit(2)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(ArrivalSectionEntrance(delay: 0.12))

            HStack(alignment: .top, spacing: 8) {
                AstraMetric(value: navigationStore.state.lastTrip.map { distance($0.distanceMeters) } ?? "—",
                            caption: arrivalDistanceCaption,
                            symbol: navigationStore.state.transportMode.symbol, alignment: .center)
                    .frame(maxWidth: .infinity)
                AstraMetric(value: navigationStore.state.lastTrip.map { time($0.duration) } ?? "—",
                            caption: "czas", symbol: "clock", alignment: .center)
                    .frame(maxWidth: .infinity)
                AstraMetric(value: arrivalSummaryMetric.value, caption: arrivalSummaryMetric.caption,
                            symbol: arrivalSummaryMetric.symbol, alignment: .center)
                    .frame(maxWidth: .infinity)
            }
            .astraCard()
            .modifier(ArrivalSectionEntrance(delay: 0.22))

            arrivalDrivingScoreSummary
                .modifier(ArrivalSectionEntrance(delay: 0.30))

            arrivalParkedCarPrompt
                .modifier(ArrivalSectionEntrance(delay: 0.34))

            arrivalMemoryAndActions
                .modifier(ArrivalSectionEntrance(delay: 0.40))
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var arrivalMemoryAndActions: some View {
        VStack(spacing: 12) {
            if let trip = navigationStore.state.lastTrip,
               DrivingLearningEngine.shared.isRemembered(trip.id) {
                AstraBadge(title: "Trasa zapamiętana", symbol: "heart.fill")
            }
            if let trip = navigationStore.state.lastTrip,
               DrivingLearningEngine.shared.canRemember(trip.id),
               let endpoint = URL(string: serverAddress) {
                let suggests = DrivingLearningEngine.shared.shouldSuggest(trip.id)
                AstraNotice(suggests ? "Wybrałeś inny wariant drogi. Zapamiętać go?" : "Możesz zachować tę trasę",
                            symbol: "heart", tint: .accentColor) {
                    HStack(spacing: 10) {
                        AstraActionButton("Zapamiętaj tę trasę", kind: .secondary) {
                            DrivingLearningEngine.shared.remember(trip.id, endpoint: endpoint)
                        }
                        if suggests {
                            Button("Nie teraz") { DrivingLearningEngine.shared.dismissSuggestion(trip.id) }
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: AstraGlass.target)
                        }
                    }
                }
            }
            HStack(alignment: .top, spacing: 10) {
                Button {
                    if !isDestinationFavorite, let destination = navigationStore.state.destination {
                        addFavoriteWithFeedback(destination, failureToast: false)
                    }
                } label: {
                    AstraTileLabel(title: isDestinationFavorite ? "Zapisano" : "Zapisz miejsce",
                                   symbol: isDestinationFavorite ? "checkmark.circle.fill" : "star.fill",
                                   tint: isDestinationFavorite ? .astraSuccess : .accentColor)
                }
                .buttonStyle(.astraPress)
                .accessibilityLabel(isDestinationFavorite ? "Miejsce zapisane w ulubionych" : "Zapisz miejsce")

                arrivalShareAction
            }
        }
    }
#endif

    @ViewBuilder
    private var arrivalDrivingScoreSummary: some View {
        if let trip = navigationStore.state.lastTrip,
           trip.drivingScore != nil || (navigationStore.state.transportMode == .car && trip.arrived) {
            DrivingScoreSummaryCard(trip: trip)
        }
    }

    var arrivalShareAction: some View {
        let label = AstraTileLabel(title: "Udostępnij trasę", symbol: "square.and.arrow.up")
        return Group {
            if let url = arrivalShareURL {
                ShareLink(item: url) { label }
            } else {
                label.opacity(0.45)
            }
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel("Udostępnij trasę")
    }

}
