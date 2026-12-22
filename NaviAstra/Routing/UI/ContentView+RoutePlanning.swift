import SwiftUI

/// Znacznik początku lub końca trasy.
private struct RoutePlanningEndpointMarker: View {
    let symbolName: String
    var isCurrentLocation = false
    var isDestination = false

    var body: some View {
        AstraIconTile(symbol: symbolName,
                      tint: isDestination ? .accentColor : (isCurrentLocation ? .astraLocation : .astraRoute),
                      size: 34, filled: true)
    }
}

extension ContentView {
    private var routePlanningOptions: [NavigationRoute] {
        var routes = navigationStore.state.routeOptions
        if routes.isEmpty, let route = navigationStore.state.route {
            routes = [route]
        }
        let selectedID = navigationStore.state.route?.id
        let now = Date()
        return routes.sorted { lhs, rhs in
            let lhsIsSelected = lhs.id == selectedID
            let rhsIsSelected = rhs.id == selectedID
            if lhsIsSelected != rhsIsSelected { return lhsIsSelected }
            return lhs.previewTravelTime(at: now) < rhs.previewTravelTime(at: now)
        }
    }

    private var routePlanningCarouselRoutes: [NavigationRoute] {
        var routes = navigationStore.state.routeOptions
        if let selected = navigationStore.state.route,
           !routes.contains(where: { $0.id == selected.id }) {
            routes.insert(selected, at: 0)
        }
        return routes
    }

#if os(iOS)
    private func routeVariantDescription(_ route: NavigationRoute) -> RouteVariantDescriptions.Description {
        RouteVariantDescriptions.describe(routePlanningCarouselRoutes, mode: navigationStore.state.transportMode)[route.id]
            ?? .init()
    }

    private func routeVariantCaption(_ description: RouteVariantDescriptions.Description, compact: Bool) -> some View {
        Text(compact ? description.compactTitle : description.title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .fixedSize(horizontal: false, vertical: true)
    }
#endif

    private var routeStopIdentifiers: [String] {
        ["route-origin"] + navigationStore.state.waypoints.map { $0.id.uuidString } + ["route-destination"]
    }

    func acceptRouteStopDrop(_ sourceID: String, targetID: String, insertAfterTarget: Bool) -> Bool {
        defer { routeStopDropTargetID = nil }
        guard navigationStore.state.status == .routePreview,
              sourceID != targetID else { return false }

        if (sourceID == "route-origin" && targetID == "route-destination") ||
            (sourceID == "route-destination" && targetID == "route-origin") {
            swapRouteEndpoints()
            routeStopReorderFeedbackToken += 1
            return true
        }

        let stopIDs = routeStopIdentifiers
        guard let sourceIndex = stopIDs.firstIndex(of: sourceID),
              let targetIndex = stopIDs.firstIndex(of: targetID) else { return false }
        let insertionIndex = targetIndex + (insertAfterTarget ? 1 : 0)
        let finalIndex = insertionIndex - (sourceIndex < insertionIndex ? 1 : 0)
        guard sourceIndex != finalIndex else { return true }
        Task { await navigationStore.reorderRouteStop(sourceID, to: finalIndex) }
        routeStopReorderFeedbackToken += 1
        return true
    }

    func updateRouteStopDropTarget(_ identifier: String, isTargeted: Bool) {
        if isTargeted {
            routeStopDropTargetID = identifier
        } else if routeStopDropTargetID == identifier {
            routeStopDropTargetID = nil
        }
    }

    private func moveRouteStopForAccessibility(_ sourceID: String, by offset: Int) {
        guard let sourceIndex = routeStopIdentifiers.firstIndex(of: sourceID),
              routeStopIdentifiers.indices.contains(sourceIndex + offset) else { return }
        let targetID = routeStopIdentifiers[sourceIndex + offset]
        _ = acceptRouteStopDrop(sourceID,
                                targetID: targetID,
                                insertAfterTarget: offset > 0)
    }

    @ViewBuilder
    func routeStopDragHandle(identifier: String, label: String, darkStyle: Bool = false) -> some View {
        if navigationStore.state.status == .routePreview {
            Image(systemName: "line.3.horizontal")
                .font(.body.weight(.semibold))
                .foregroundStyle(routeStopDropTargetID == identifier ? Color.accentColor : Color.naviTextSecondary)
                .frame(width: AstraGlass.target, height: AstraGlass.target)
                .contentShape(Rectangle())
                .draggable(identifier) { routeStopDragPreview(label: label) }
                .accessibilityLabel("Zmień kolejność: \(label)")
                .accessibilityHint("Przeciągnij uchwyt na pozycję docelową. Możesz też użyć dostępnych akcji.")
                .accessibilityActions {
                    if let index = routeStopIdentifiers.firstIndex(of: identifier) {
                        if index > 0 {
                            Button("Bliżej punktu startowego") {
                                moveRouteStopForAccessibility(identifier, by: -1)
                            }
                        }
                        if index + 1 < routeStopIdentifiers.count {
                            Button("Bliżej celu") {
                                moveRouteStopForAccessibility(identifier, by: 1)
                            }
                        }
                    }
                }
        } else {
            Image(systemName: "line.3.horizontal")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.naviTextSecondary.opacity(0.35))
                .frame(width: AstraGlass.target, height: AstraGlass.target)
                .accessibilityHidden(true)
        }
    }

    private func routeStopDragPreview(label: String) -> some View {
        Label(label, systemImage: "line.3.horizontal")
            .font(.headline)
            .foregroundStyle(Color.naviTextPrimary)
            .lineLimit(1)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Color.astraSolidSurface, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1.5))
    }

    private var routePlanningShareURL: URL? {
        guard let origin = routeOriginPoint, let destination = navigationStore.state.destination else { return nil }
        let originValue = origin.isCurrentLocation
            ? "Current Location"
            : "\(origin.coordinate.latitude),\(origin.coordinate.longitude)"
        let destinationValue = "\(destination.coordinate.latitude),\(destination.coordinate.longitude)"
        let directionsMode: String = switch navigationStore.state.transportMode {
        case .car: "d"
        case .walking: "w"
        case .bicycle: "b"
        case .transit: "r"
        }
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [
            URLQueryItem(name: "saddr", value: originValue),
            URLQueryItem(name: "daddr", value: destinationValue),
            URLQueryItem(name: "dirflg", value: directionsMode)
        ]
        return components?.url
    }

    func routePlanningSheet(maxHeight: CGFloat, bottomInset: CGFloat) -> some View {
        // Re-evaluate the cards when their measurements expire, even when the
        // user leaves the preview open without GPS or network state changes.
        TimelineView(.explicit(routePlanningPreviewRefreshDates)) { _ in
            routePlanningSheetContent(maxHeight: maxHeight, bottomInset: bottomInset)
        }
    }

    private var routePlanningPreviewRefreshDates: [Date] {
        let now = Date()
        let routes = navigationStore.state.routeOptions + (navigationStore.state.route.map { [$0] } ?? [])
        let expirations = routes.compactMap { $0.trafficPreviewEstimate?.updatedAt.addingTimeInterval(120.001) }
            .filter { $0 > now && $0.timeIntervalSince(now).isFinite }
        return [now] + Array(Set(expirations)).sorted()
    }

    private func routePlanningSheetContent(maxHeight: CGFloat, bottomInset: CGFloat) -> some View {
        NavigationBottomSheet(detent: $routePreviewDetent,
                              maximumHeight: maxHeight,
                              accessibilityLabel: "Podgląd trasy",
                              isDragging: $isMapBottomSheetDragging,
                              mediumHeightFraction: 0.72,
                              minimumPeekHeight: navigationStore.state.route != nil || navigationStore.state.status == .error
                                  ? 220 : nil,
                              minimumMediumHeight: 420,
                              resizesFromContent: false,
                              fitsCompactContent: true,
                              floatsAboveEdges: true) { detent, _ in
            Group {
                switch detent {
                case .peek:
                    if maxHeight < 300 || (navigationStore.state.route == nil && navigationStore.state.status != .error) {
                        EmptyView()
                    } else {
                        routePlanningPeek
                    }
                case .medium:
                    VStack(spacing: 12) {
                        routePlanningTransportSelector
                        routePlanningCompactEndpoints
                        if navigationStore.state.route == nil {
                            routePlanningUnavailable
                        }
                    }
                case .expanded:
                    AnyView(routePlanningExpandedContent)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, detent == .peek ? 0 : 8)
        } footer: { detent, _ in
            if detent == .expanded, navigationStore.state.status == .routePreview {
                EmptyView()
            } else {
                routePlanningFooter(bottomInset: bottomInset,
                                    compact: detent != .expanded || maxHeight < 360,
                                    showsSecondaryActions: detent != .peek &&
                                        (detent == .expanded || maxHeight >= 600))
            }
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: routeStopReorderFeedbackToken)
    }

    private var routePlanningExpandedContent: some View {
        VStack(spacing: 14) {
            routePlanningExpandedHeader
            routePlanningTransportSelector
            routePlanningCompactEndpoints
            journeyTimeControl

            if let route = navigationStore.state.route {
                AnyView(routePlanningExpandedRouteOptions(for: route))
                if navigationStore.state.transportMode == .car {
                    routeEnergyPreview(route)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                routePlanningTools
                AnyView(routePlanningDetailsDisclosure(for: route))
            } else {
                routePlanningUnavailable
                routePlanningTools
            }
        }
        .padding(.bottom, 20)
    }

    private var routePlanningTools: some View {
        VStack(spacing: 10) {
            Button { appRouter.present(.routeSettings) } label: {
                AstraRow("Profile i preferencje trasy", symbol: "slider.horizontal.3")
            }
            AstraRowDivider()
            Button { appRouter.present(.routingTools) } label: {
                AstraRow("Zasięg, ślady GPS i obszary omijane", symbol: "map.fill", tint: .astraRoute)
            }
        }
        .buttonStyle(.astraPress)
        .astraCard(padding: 14)
    }

    private func routePlanningDetailsDisclosure(for route: NavigationRoute) -> some View {
        VStack(spacing: 14) {
            Button {
                withAnimation(reduceMotion ? nil : AstraGlass.spring) {
                    routePlanningDetailsExpanded.toggle()
                }
            } label: {
                AstraRow(routePlanningDetailsExpanded ? "Ukryj szczegóły trasy" : "Szczegóły trasy",
                         symbol: "list.bullet.rectangle.portrait", tint: .astraInfo) {
                    AstraChevron(symbol: routePlanningDetailsExpanded ? "chevron.up" : "chevron.down")
                }
                .astraCard(padding: 14)
            }
            .buttonStyle(.astraPress)
            .accessibilityHint(routePlanningDetailsExpanded
                               ? "Ukryj ustawienia i szczegóły trasy"
                               : "Pokaż ustawienia i szczegóły trasy")
            if routePlanningDetailsExpanded {
                routePlanningDetails(for: route, showsManeuvers: false)
                    .transition(.opacity)
            }
        }
    }

    private var routePlanningCompactEndpoints: some View {
        VStack(spacing: 0) {
            routePlanningEndpointRow(
                identifier: "route-origin", dragLabel: "punkt startowy",
                marker: RoutePlanningEndpointMarker(
                    symbolName: routeOriginPoint?.isCurrentLocation == true ? "location.north.fill" : "mappin",
                    isCurrentLocation: routeOriginPoint?.isCurrentLocation == true),
                title: routeOriginPoint?.name ?? "Twoja lokalizacja",
                accessibilityLabel: "Punkt startowy: \(routeOriginPoint?.name ?? "Twoja lokalizacja")",
                action: { appRouter.present(.originPicker) }) {
                    AstraIconButton("Zamień punkt startowy i cel", symbol: "arrow.up.arrow.down", size: 36,
                                    action: swapRouteEndpoints)
                        .disabled(navigationStore.state.destination == nil || routeOriginPoint == nil)
                }

            routeWaypointRows(darkStyle: false)
            routeWaypointConnector(darkStyle: false)

            routePlanningEndpointRow(
                identifier: "route-destination", dragLabel: "cel podróży",
                marker: RoutePlanningEndpointMarker(symbolName: "flag.checkered", isDestination: true),
                title: navigationStore.state.destination?.name ?? "Dokąd?",
                accessibilityLabel: "Cel podróży: \(navigationStore.state.destination?.name ?? "Nie wybrano")",
                action: presentSearch) { EmptyView() }

            AstraRowDivider(inset: 46).padding(.vertical, 6)
            Button {
                selectingRouteOriginInSearch = false
                addingWaypoint = true
                appRouter.present(.search)
            } label: {
                HStack(spacing: 12) {
                    AstraIconTile(symbol: "plus", size: 34)
                    Text("Dodaj przystanek")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: AstraGlass.target)
                .contentShape(Rectangle())
            }
            .buttonStyle(.astraPress)
            .disabled(navigationStore.state.waypoints.count >= 8 || navigationStore.state.status != .routePreview)
            .accessibilityLabel("Dodaj przystanek przed celem podróży")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .astraPlate(radius: AstraGlass.Radius.card)
    }

    private func routePlanningEndpointRow(identifier: String, dragLabel: String, marker: RoutePlanningEndpointMarker,
                                          title: String, accessibilityLabel: String,
                                          action: @escaping () -> Void,
                                          @ViewBuilder accessory: () -> some View) -> some View {
        HStack(spacing: 12) {
            marker

            Button(action: action) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.naviTextPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.astraPress)
            .accessibilityLabel(accessibilityLabel)

            accessory()
            routeStopDragHandle(identifier: identifier, label: dragLabel)
        }
        .dropDestination(for: String.self) { draggedIDs, location in
            guard let draggedID = draggedIDs.first else { return false }
            return acceptRouteStopDrop(draggedID, targetID: identifier, insertAfterTarget: location.y >= 24)
        } isTargeted: { isTargeted in
            updateRouteStopDropTarget(identifier, isTargeted: isTargeted)
        }
        .modifier(RouteStopDropTargetHighlight(isTargeted: routeStopDropTargetID == identifier))
    }

    private var routePlanningExpandedHeader: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Trasa")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Color.naviTextPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let destination = navigationStore.state.destination {
                    Text(destination.name)
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if navigationStore.state.transportMode == .car {
                routePlanningAvoidTollsChip
            }

            if let url = routePlanningShareURL {
                ShareLink(item: url) { AstraIconLabel(symbol: "square.and.arrow.up") }
                    .buttonStyle(.astraPress)
                    .accessibilityLabel("Udostępnij trasę")
            }

            AstraIconButton("Zamknij planowanie trasy", symbol: "xmark") { navigationStore.stop() }
        }
        .padding(.horizontal, 4)
    }

    private var routePlanningAvoidTollsChip: some View {
        let isEnabled = navigationStore.state.routingPreferences.avoidTolls
        return Button {
            var preferences = navigationStore.state.routingPreferences
            preferences.avoidTolls.toggle()
            Task { await navigationStore.updateRoutingPreferences(preferences) }
        } label: {
            AstraChip(title: "Unikaj opłat", selected: isEnabled)
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel("Unikaj dróg płatnych")
        .accessibilityValue(isEnabled ? "Włączone" : "Wyłączone")
    }

    private var routePlanningPeek: some View {
        Button {
            guard !isMapBottomSheetDragging else { return }
            routePreviewDetent = .medium
        } label: {
            AstraRow(navigationStore.state.destination?.name ?? "Podgląd trasy",
                     subtitle: navigationStore.state.status == .error
                        ? navigationStore.state.errorMessage ?? "Nie udało się wyznaczyć trasy."
                        : "Start: \(routeOriginPoint?.name ?? "Twoja lokalizacja")",
                     symbol: navigationStore.state.status == .error ? "exclamationmark.triangle.fill" : "flag.checkered",
                     tint: navigationStore.state.status == .error ? .astraWarning : .accentColor,
                     filledIcon: true) {
                AstraChevron(symbol: "chevron.up")
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 6)
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel(routePlanningPeekAccessibilityLabel)
        .accessibilityHint("Rozwiń panel, aby zobaczyć przystanki i alternatywne trasy")
    }

    private var routePlanningPeekAccessibilityLabel: String {
        let destination = navigationStore.state.destination?.name ?? "wybranego celu"
        guard let route = navigationStore.state.route else {
            if navigationStore.state.status == .error {
                let details = navigationStore.state.errorMessage.map { ". \($0)" } ?? ""
                return "Nie udało się wyznaczyć trasy do \(destination)\(details)"
            }
            return "Trasa do \(destination) jest przygotowywana"
        }
        return "Trasa do \(destination), \(time(route.previewTravelTime)), przyjazd \(routePlanningArrivalTime(route)), \(distance(route.distance))"
    }

    private var routePlanningTransportSelector: some View {
#if os(iOS)
        IOSRouteTransportSelector(selection: navigationStore.state.transportMode) { mode in
            Task { await navigationStore.selectTransportMode(mode) }
        }
#else
        HStack(spacing: 3) {
            ForEach(routePlanningTransportModes) { mode in
                let selected = navigationStore.state.transportMode == mode
                Button {
                    Task { await navigationStore.selectTransportMode(mode) }
                } label: {
                    Image(systemName: mode.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.naviTextSecondary.opacity(selected ? 1 : 0.78))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.13))
                            }
                        }
                        .padding(.vertical, 4)
                        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .modifier(NavigationGlassSurface(radius: 22, interactive: true))
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: navigationStore.state.transportMode)
#endif
    }

    private var routePlanningTransportModes: [TransportMode] {
        [.car, .walking, .transit, .bicycle]
    }

    private func routePlanningArrivalTime(_ route: NavigationRoute) -> String {
        if navigationStore.state.journeyTimeMode != .now, route.freshTrafficPreviewEstimate() == nil,
           let local = route.information?.arrivalLocalTime, local.count >= 16 {
            return String(local.suffix(5))
        }
        let departure = navigationStore.state.journeyTimeMode == .departAt
            ? navigationStore.state.journeyTargetTime : Date()
        let arrival = route.journey?.arrival ?? (navigationStore.state.journeyTimeMode == .arriveBy
            ? navigationStore.state.journeyTargetTime : departure.addingTimeInterval(max(0, route.previewTravelTime)))
        return PolishRegionalFormat.time(arrival)
    }

    private func routePlanningTrafficSummary(for route: NavigationRoute) -> (title: String, symbol: String, color: Color)? {
        guard navigationStore.state.transportMode == .car,
              let traffic = navigationStore.state.traffic else { return nil }
        let segments = traffic.routeFlowSegments.filter { $0.routeID == route.id }
        guard !segments.isEmpty else { return nil }
        let colors = Set(segments.map(\.colorHex))
        let prefix = "Ruch na początku trasy: "
        if segments.contains(where: \.isRoadClosure) {
            return (prefix + "zamknięcie", "nosign", Color(naviHex: NaviAstraColorPalette.closure))
        }
        if colors.contains(RouteColorPalette.trafficHeavy) {
            return (prefix + "duże spowolnienie", "exclamationmark.triangle.fill",
                    Color(naviHex: NaviAstraColorPalette.danger))
        }
        if colors.contains(RouteColorPalette.trafficSlow) {
            return (prefix + "spowolnienia", "car.side.fill", Color(naviHex: NaviAstraColorPalette.trafficSlow))
        }
        if colors.contains(RouteColorPalette.trafficModerate) {
            return (prefix + "umiarkowany", "car.side.fill", Color(naviHex: NaviAstraColorPalette.trafficModerate))
        }
        guard colors.contains(RouteColorPalette.trafficFree) else { return nil }
        return (prefix + "płynny", "leaf.fill", Color(naviHex: RouteColorPalette.trafficFree))
    }

    @ViewBuilder
    private func routePlanningExpandedRouteOptions(for selectedRoute: NavigationRoute) -> some View {
        let now = Date()
        let routes = routePlanningOptions.sorted { $0.previewTravelTime(at: now) < $1.previewTravelTime(at: now) }
        let fastestRouteID = routes.first?.id
        if !routes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                AstraSectionHeader(navigationStore.state.transportMode == .transit ? "Połączenia" : "Warianty trasy")
                    .padding(.horizontal, 4)
                    .padding(.top, 6)
                ForEach(Array(routes.enumerated()), id: \.element.id) { item in
                    routePlanningExpandedRouteCard(
                        item.element,
                        index: item.offset,
                        isSelected: item.element.id == selectedRoute.id,
                        isFastest: item.element.id == fastestRouteID)
                }
            }
        }
    }

    private func routePlanningExpandedRouteCard(_ route: NavigationRoute, index: Int,
                                                isSelected: Bool,
                                                isFastest: Bool) -> some View {
#if os(iOS)
        let description = routeVariantDescription(route)
        return IOSRouteVariantCard(
            title: description.title, duration: time(route.previewTravelTime),
            arrival: routePlanningArrivalTime(route), distance: distance(route.distance),
            explanation: description.explanation,
            accessibilitySummary: "Trasa \(index + 1), \(time(route.previewTravelTime)), \(distance(route.distance))\(routePlanningAccessibilitySummary(route))",
            isSelected: isSelected,
            onSelect: { withAnimation(.easeInOut(duration: 0.25)) { navigationStore.select(route) } }
        ) {
            routeEnergyCostCaption(route)
            if let journey = route.journey {
                routePlanningJourneyOverview(journey, darkStyle: false, compact: true)
            }
        } startAction: {
            routePlanningStartAction {
                startRoutePlanningOption(route)
            }
        }
#else
        return HStack(spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { navigationStore.select(route) }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
#if os(iOS)
                    routeVariantCaption(description, compact: false)
#endif
                    Text(time(route.previewTravelTime))
                        .font(.system(size: 21, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.naviTextPrimary)
                        .lineLimit(1)
                    routeEnergyCostCaption(route)
                    Text("U celu \(routePlanningArrivalTime(route)) · \(distance(route.distance))")
                        .font(.system(size: 14, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.naviTextSecondary.opacity(0.68))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let journey = route.journey {
                        routePlanningJourneyOverview(journey, darkStyle: false, compact: true)
                    }
#if os(iOS)
                    Text(description.explanation)
                        .font(.caption)
                        .foregroundStyle(Color.naviTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
#else
                    if isFastest {
                        Text("Najszybsza")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(naviHex: NaviAstraColorPalette.success))
                    }
#endif
                }
                .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Trasa \(index + 1), \(time(route.previewTravelTime)), \(distance(route.distance))\(routePlanningAccessibilitySummary(route))")
#if os(iOS)
            .accessibilityHint("\(description.title). \(description.explanation) Wybierz ten wariant trasy.")
#endif
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            routePlanningStartAction {
                startRoutePlanningOption(route)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
        .modifier(NavigationStableSurface(radius: 21))
        .overlay {
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.1),
                              lineWidth: isSelected ? 2 : 1)
        }
        .animation(.easeInOut(duration: 0.2), value: isSelected)
#endif
    }

    private func startRoutePlanningOption(_ route: NavigationRoute) {
        guard navigationStore.state.status == .routePreview else { return }
        navigationStore.select(route)
        if isRouteOriginAwayFromUser {
            navigateToRouteOrigin()
        } else {
            navigationStore.begin()
        }
    }

    private func routePlanningDetails(for route: NavigationRoute, showsManeuvers: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            RouteInformationView(route: route).id(route.id)
                .astraCard()
            if showsManeuvers, !route.maneuvers.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    AstraSectionHeader("Przebieg trasy")
                    ForEach(Array(route.maneuvers)) { maneuver in
                        HStack(alignment: .top, spacing: 13) {
                            ManeuverLens(maneuver: maneuver, size: 36, filled: false)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(maneuver.displayInstruction)
                                    .font(.subheadline.weight(.semibold))
                                if let street = maneuver.streetLine {
                                    Text(street)
                                        .font(.footnote)
                                        .foregroundStyle(Color.naviTextSecondary)
                                }
                                ManeuverInformationView(maneuver: maneuver)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .astraCard()
            }

            waypointDetails

            if navigationStore.state.transportMode == .car {
                routePlanningDrivingOptions
                routeTrafficSection
            }

            if !route.chargingStops.isEmpty {
                AnyView(routePlanningChargingStops(route))
            }

            if let journey = route.journey {
                routePlanningJourneyDetails(journey, darkStyle: false)
                    .astraCard()
            }
        }
    }

    private var routePlanningDrivingOptions: some View {
        VStack(alignment: .leading, spacing: 6) {
            AstraSectionHeader("Opcje jazdy")
            routePreferenceToggle("Unikaj autostrad", keyPath: \.avoidHighways)
            AstraRowDivider(inset: 0)
            routePreferenceToggle("Unikaj dróg płatnych", keyPath: \.avoidTolls)
            AstraRowDivider(inset: 0)
            routePreferenceToggle("Unikaj promów", keyPath: \.avoidFerries)
            AstraRowDivider(inset: 0)
            routePreferenceToggle("Unikaj dróg gruntowych", keyPath: \.avoidUnpaved)
            Text("Unikanie autostrad, opłat i promów jest preferencją. Trasa może je zawierać, gdy są potrzebne do dojazdu.")
                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
        }
        .astraCard()
    }

    private var routeTrafficSection: some View {
        VStack(alignment: .leading, spacing: 10) {
#if os(iOS)
            routeTrafficDelaySummary
#endif
            Button { appRouter.present(.trafficDetails) } label: {
                AstraRow("Szczegóły ruchu", symbol: "car.2.fill", tint: .astraWarning)
                    .astraCard(padding: 14)
            }
            .buttonStyle(.astraPress)
        }
    }

    private func routePlanningChargingStops(_ route: NavigationRoute) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            AstraSectionHeader("Ładowanie po drodze",
                               subtitle: "Szacowany czas postojów: \(Int((route.chargingDuration / 60).rounded())) min",
                               symbol: "bolt.car.fill")
            ForEach(route.chargingStops) { stop in
                HStack(alignment: .top, spacing: 13) {
                    AstraIconTile(symbol: "bolt.fill", tint: .astraSuccess, filled: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stop.destination.name).font(.body.weight(.semibold))
                        Text("\(stop.connectorTypes.joined(separator: ", ")) · do \(Int(stop.maximumPowerKW.rounded())) kW · postój \(Int((stop.estimatedChargingTime / 60).rounded())) min")
                            .font(.subheadline)
                            .foregroundStyle(Color.naviTextSecondary)
                        Text(stop.availabilityKnown ? "Status: działająca według OpenStreetMap" : "Dostępność ładowarki nieznana")
                            .font(.footnote)
                            .foregroundStyle(Color.naviTextSecondary)
                        Text(stop.publicAccess == true ? "Dostęp publiczny według OpenStreetMap" : "Dostęp publiczny niepotwierdzony")
                            .font(.footnote)
                            .foregroundStyle(Color.naviTextSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Czas ładowania jest szacunkiem z rezerwą na spadek mocy i podłączenie. Pogoda, zużycie energii i kolejki mogą wydłużyć podróż.")
                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
        }
        .astraCard()
    }

    func routePlanningJourneyOverview(_ journey: Journey,
                                      darkStyle: Bool,
                                      compact: Bool = false) -> some View {
        let rides = journey.legs.filter { $0.mode != "WALK" }
        let realtime = routePlanningRealtimeSummary(for: journey)
        return VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    if rides.isEmpty {
                        AstraBadge(title: "Dojście pieszo", symbol: "figure.walk")
                    }
                    ForEach(Array(rides.enumerated()), id: \.element.id) { index, leg in
                        if index > 0 {
                            Image(systemName: "chevron.compact.right").foregroundStyle(Color.naviTextSecondary)
                        }
                        AstraLineBadge(line: leg.line ?? "Kurs",
                                       color: mapTransitColor(leg.lineColorHex ?? NaviAstraColorPalette.transitFallback),
                                       symbol: routePlanningTransitSymbol(for: leg))
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)

            Text("Wsiadasz \(PolishRegionalFormat.time(rides.first?.departure ?? journey.departure)) · przyjazd \(PolishRegionalFormat.time(journey.arrival))")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(Color.naviTextPrimary)
            Text("Pieszo \(transitMetricTime(journey.walkingDuration)) · \(journey.transferCount) \(transferCaption(journey.transferCount))")
                .font(.footnote)
                .foregroundStyle(Color.naviTextSecondary)
            if let firstRide = rides.first {
                Label("Wsiadanie: \(firstRide.from)", systemImage: "mappin.and.ellipse")
                    .font(.footnote)
                    .foregroundStyle(Color.naviTextSecondary)
            }
            AstraBadge(title: realtime.title, symbol: realtime.symbol, tint: realtime.color)
        }
        .accessibilityElement(children: .combine)
    }

    func routePlanningJourneyDetails(_ journey: Journey, darkStyle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            AstraSectionHeader("Połączenie", subtitle: transitRealtimeStatus(for: journey), symbol: "tram.fill")
            routePlanningJourneyOverview(journey, darkStyle: darkStyle)

            ForEach(Array(journey.alerts.enumerated()), id: \.offset) { _, alert in
                AstraNotice(alert, symbol: "exclamationmark.triangle.fill", tint: .astraWarning)
            }

            VStack(alignment: .leading, spacing: 12) {
                ForEach(journey.legs) { leg in
                    routePlanningJourneyLeg(leg, in: journey)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Oczekiwanie \(transitMetricTime(journey.waitingDuration))")
                if journey.alerts.isEmpty {
                    Text(journey.alertsFeedAvailable
                         ? "Brak aktywnych komunikatów dla tej trasy" : "Komunikaty na trasie niedostępne")
                }
                if let attribution = journey.railwayScheduleAttribution {
                    Text(attribution)
                }
                if journey.scheduleIsCached {
                    Text("Rozkład pobrany z pamięci urządzenia")
                }
            }
            .font(.footnote)
            .foregroundStyle(Color.naviTextSecondary)
        }
    }

    private func routePlanningJourneyLeg(_ leg: JourneyLeg, in journey: Journey) -> some View {
        let isWalking = leg.mode == "WALK"
        let color = isWalking
            ? Color(naviHex: colorScheme == .dark
                ? NaviAstraColorPalette.walkingRouteNight : NaviAstraColorPalette.walkingRouteDay)
            : mapTransitColor(leg.lineColorHex ?? NaviAstraColorPalette.transitFallback)
        return HStack(alignment: .top, spacing: 13) {
            AstraIconTile(symbol: isWalking ? "figure.walk" : routePlanningTransitSymbol(for: leg),
                          tint: color, filled: !isWalking)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    if !isWalking, let line = leg.line {
                        AstraLineBadge(line: line, color: color)
                    } else {
                        Text(isWalking ? (leg.isTransfer ? "Przesiadka pieszo" : "Dojście pieszo") : "Transport publiczny")
                            .font(.subheadline.weight(.semibold))
                    }
                    Spacer(minLength: 4)
                    Text("\(PolishRegionalFormat.time(leg.departure))–\(PolishRegionalFormat.time(leg.arrival))")
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(Color.naviTextSecondary)
                        .lineLimit(1)
                }
                Text("\(leg.from) → \(leg.to)")
                    .font(.subheadline)
                    .foregroundStyle(Color.naviTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(routePlanningLegStatus(leg, in: journey))
                    .font(.footnote)
                    .foregroundStyle(displayedTransitDelay(for: leg).flatMap { abs($0) >= 30 ? transitDelayColor($0) : nil }
                                     ?? Color.naviTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func routePlanningLegStatus(_ leg: JourneyLeg, in journey: Journey) -> String {
        if leg.mode == "WALK" {
            let duration = transitMetricTime(leg.arrival.timeIntervalSince(leg.departure))
            if leg.walkingTimeIsApproximate { return "\(duration) · czas dojścia szacunkowy" }
            return leg.hasResolvedWalkingGeometry ? duration : "\(duration) · przebieg dojścia orientacyjny"
        }
        var parts: [String] = []
        if leg.transitStops.count > 1 { parts.append("\(leg.transitStops.count) przyst.") }
        if let delay = displayedTransitDelay(for: leg), abs(delay) >= 30 {
            parts += [delayLabel(TimeInterval(delay)), transitTimeSourceLabel(for: leg, in: journey)]
        } else if leg.realTime || hasLiveTransitUpdate(for: leg) {
            parts.append(transitTimeSourceLabel(for: leg, in: journey))
        } else {
            parts.append("wg rozkładu")
        }
        return parts.joined(separator: " · ")
    }

    private func routePlanningTransitSymbol(for leg: JourneyLeg) -> String {
        switch leg.mode.uppercased() {
        case "BUS": "bus.fill"
        case "RAIL", "TRAIN": "train.side.front.car"
        default: "tram.fill"
        }
    }

    private func routePlanningRealtimeSummary(for journey: Journey) -> (title: String, symbol: String, color: Color) {
        switch journey.realtimeFreshness {
        case .live: ("Na żywo", "dot.radiowaves.left.and.right", .astraSuccess)
        case .degraded: ("Dane opóźnione", "clock.badge.exclamationmark", .astraWarning)
        case .stale: ("Dane nieaktualne", "clock", .naviTextSecondary)
        case .unavailable: ("Tylko rozkład", "clock", .astraInfo)
        }
    }

    private func routePlanningAccessibilitySummary(_ route: NavigationRoute) -> String {
        guard let journey = route.journey else { return "" }
        let lines = journey.legs.filter { $0.mode != "WALK" }
            .map { $0.line ?? $0.mode }
            .joined(separator: " do ")
        let departure = journey.legs.first(where: { $0.mode != "WALK" })?.departure ?? journey.departure
        let lineSummary = lines.isEmpty ? "dojście pieszo" : "linie \(lines)"
        return ", \(lineSummary), wsiadasz \(PolishRegionalFormat.time(departure)), przyjazd \(PolishRegionalFormat.time(journey.arrival)), pieszo \(transitMetricTime(journey.walkingDuration)), \(journey.transferCount) \(transferCaption(journey.transferCount)), \(routePlanningRealtimeSummary(for: journey).title)"
    }

    @ViewBuilder
    private var routePlanningUnavailable: some View {
        if navigationStore.state.status == .error {
            AstraNotice("Nie udało się wyznaczyć trasy", message: navigationStore.state.errorMessage,
                        symbol: "exclamationmark.triangle.fill", tint: .astraWarning)
        }
    }

    private func routePlanningFooter(bottomInset: CGFloat, compact: Bool,
                                    showsSecondaryActions: Bool) -> some View {
        VStack(spacing: 10) {
            if navigationStore.state.status == .routePreview,
               let route = navigationStore.state.route {
                routePlanningSelectedRouteCard(route, compact: compact)
            } else if navigationStore.state.status == .error {
                AstraActionButton("Spróbuj ponownie", symbol: "arrow.clockwise") {
                    Task { await navigationStore.planRoute() }
                }
            } else if navigationStore.state.status == .routeCalculating {
                AstraLoadingRow(title: navigationStore.state.transportMode == .transit
                                ? "Szukam połączeń…" : "Wyznaczanie trasy…")
            }

            HStack(spacing: 10) {
                routePlanningCancelAction
                if showsSecondaryActions, let url = routePlanningShareURL {
                    ShareLink(item: url) {
                        Label("Udostępnij", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .frame(maxWidth: .infinity, minHeight: AstraGlass.target)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.astraPress)
                    .accessibilityLabel("Udostępnij trasę")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, compact ? 6 : max(12, bottomInset))
    }

    private var routePlanningCancelAction: some View {
        Button {
            navigationStore.stop()
        } label: {
            Label("Anuluj trasę", systemImage: "xmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.astraDanger)
                .frame(maxWidth: .infinity, minHeight: AstraGlass.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel("Anuluj trasę")
    }

    private func routePlanningSelectedRouteCard(_ route: NavigationRoute, compact: Bool) -> some View {
        let routes = routePlanningCarouselRoutes
        let selectedIndex = routes.firstIndex(where: { $0.id == route.id }) ?? 0
#if os(iOS)
        let description = routeVariantDescription(route)
#endif

        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
#if os(iOS)
                routeVariantCaption(description, compact: compact)
#endif
                Text(time(route.previewTravelTime))
                    .font(.system(compact ? .title : .largeTitle, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.naviTextPrimary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text("U celu \(routePlanningArrivalTime(route)) · \(distance(route.distance))")
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(Color.naviTextSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                routeEnergyCostCaption(route)

                if !compact, let traffic = routePlanningTrafficSummary(for: route) {
                    AstraBadge(title: traffic.title, symbol: traffic.symbol, tint: traffic.color)
                }

                if routes.count > 1 {
                    HStack(spacing: 5) {
                        ForEach(routes.indices, id: \.self) { index in
                            Capsule()
                                .fill(index == selectedIndex ? Color.accentColor : Color.primary.opacity(0.2))
                                .frame(width: index == selectedIndex ? 18 : 6, height: 6)
                        }
                    }
                    .padding(.top, 6)
                    .accessibilityHidden(true)
                }
            }

            Spacer(minLength: 0)
            routePlanningStartAction()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .astraPlate(radius: AstraGlass.Radius.card, tint: .accentColor)
        .contentShape(RoundedRectangle(cornerRadius: AstraGlass.Radius.card, style: .continuous))
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            guard routes.count > 1, abs(value.translation.width) > abs(value.translation.height) * 1.25,
                  abs(value.translation.width) >= 36 else { return }
            selectAdjacentRoute(by: value.translation.width < 0 ? 1 : -1)
        })
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Wybrana trasa, \(time(route.previewTravelTime)), przyjazd \(routePlanningArrivalTime(route)), \(distance(route.distance))")
#if os(iOS)
        .accessibilityValue("\(description.title). Trasa \(selectedIndex + 1) z \(routes.count)")
#else
        .accessibilityValue(routes.isEmpty ? "Wybrana trasa" : "Trasa \(selectedIndex + 1) z \(routes.count)")
#endif
        .accessibilityHint(routes.count > 1 ? "Przesuń w lewo lub prawo, aby wybrać inną trasę. Możesz też użyć regulacji VoiceOver." : "")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: selectAdjacentRoute(by: 1)
            case .decrement: selectAdjacentRoute(by: -1)
            @unknown default: break
            }
        }
    }

    private func selectAdjacentRoute(by offset: Int) {
        guard navigationStore.state.status == .routePreview,
              let selectedID = navigationStore.state.route?.id else { return }
        let routes = routePlanningCarouselRoutes
        guard let selectedIndex = routes.firstIndex(where: { $0.id == selectedID }),
              routes.indices.contains(selectedIndex + offset) else { return }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            navigationStore.select(routes[selectedIndex + offset])
        }
    }

    /// Główna akcja planowania: duża soczewka „Start”.
    private func routePlanningStartAction(action: (() -> Void)? = nil) -> some View {
        let canStart = navigationStore.state.status == .routePreview && navigationStore.state.route != nil
        return Button {
            if let action {
                action()
            } else if isRouteOriginAwayFromUser {
                navigateToRouteOrigin()
            } else {
                navigationStore.begin()
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: isRouteOriginAwayFromUser ? "location.magnifyingglass" : "location.north.fill")
                    .font(.title2.weight(.bold))
                Text("Start").font(.headline)
            }
            .foregroundStyle(Color.astraOnAccent)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: 84, height: 84)
            .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.65), .white.opacity(0.05), .white.opacity(0.25)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            }
            .shadow(color: Color.accentColor.opacity(0.3), radius: 12, y: 5)
            .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(.astraPress)
        .disabled(!canStart)
        .accessibilityLabel(isRouteOriginAwayFromUser ? "Nawiguj do punktu startowego" : "Rozpocznij nawigację")
    }

}

struct RouteStopDropTargetHighlight: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isTargeted: Bool

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: AstraGlass.Radius.small, style: .continuous)
                    .fill(Color.accentColor.opacity(isTargeted ? 0.18 : 0))
                    .strokeBorder(Color.accentColor.opacity(isTargeted ? 0.85 : 0), lineWidth: 1.5)
                    .padding(.horizontal, -6)
            }
            .animation(reduceMotion ? nil : AstraGlass.snappy, value: isTargeted)
    }
}
