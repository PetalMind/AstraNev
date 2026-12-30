import SwiftUI
import AVFoundation
import UIKit

extension ContentView {
    private var navigationMapScene: MapScene {
        let navigationState = navigationStore.state
        let commands = MapSceneCommands(
            onSearchSelect: { destination in
                if let kind = savedPlaceMapSelectionKind {
                    saveMapSelectedPlace(destination, as: kind)
                } else if selectingRouteOriginOnMap {
                    applyRouteOrigin(destination, source: destination.poi == nil ? .search : .poi)
                } else {
                    selectDestination(destination)
                }
            },
            onPlaceSelect: { places in
                if savedPlaceMapSelectionKind != nil, let place = places.first {
                    navigationStore.focusMap(on: place.destination.coordinate)
                    updateSavedPlaceMapSelection(place.destination.coordinate)
                } else if selectingRouteOriginOnMap, let place = places.first {
                    navigationStore.focusMap(on: place.destination.coordinate)
                    updatePickedRouteOrigin(place.destination.coordinate)
                } else {
                    presentMapPlaces(places)
                }
            },
            onTransitStopSelect: { openTransitStop($0) },
            onTransitVehicleSelect: { openTransitVehicle($0) },
            onParkedCarSelect: { openParkedCarDetails() },
            onRouteSelect: { routeID in
                if isNavigating {
                    navigationStore.requestRouteChange(to: routeID)
                    return
                }
                guard let route = navigationState.routeOptions.first(where: { $0.id == routeID }) else { return }
                navigationStore.select(route)
            },
            onCyclingPathsStatus: { mapStore.cyclingPathsStatus = $0 },
            onRoadPOIStatus: { mapStore.roadPOIStatus = $0 },
            onTransitViewportChange: { transitStore.updateMapStops(in: $0) },
            onMapPan: {
                // Map delegates can call this synchronously during a representable update.
                // Defer SwiftUI state changes until that update has finished.
                DispatchQueue.main.async {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                        if routePreviewDetent != .peek { routePreviewDetent = .peek }
                        if destinationExpanded { destinationExpanded = false }
                        if navigationPanelDetent != .peek { navigationPanelDetent = .peek }
                        if !placeStore.selectedMapPlaces.isEmpty, selectedMapPlaceDetent != .peek {
                            selectedMapPlaceDetent = .peek
                        }
                    }
                    if navigationStore.state.destination == nil, discoverySheetDetent != .peek {
                        discoveryDrawerCollapseRequest += 1
                    }
                }
            },
            onLongPress: { coordinate in
                if savedPlaceMapSelectionKind != nil {
                    navigationStore.focusMap(on: coordinate)
                    updateSavedPlaceMapSelection(coordinate)
                } else if selectingRouteOriginOnMap {
                    navigationStore.focusMap(on: coordinate)
                    updatePickedRouteOrigin(coordinate)
                } else {
                    mapActionCoordinate = coordinate
                    showMapLocationActions = true
                }
            }
        )

        var scene = MapScene(
            navigationState: navigationState,
            energyPolicy: navigationStore.energyPolicy,
            transit: MapSceneTransitData(
                vehicles: navigationState.transitVehicles,
                stops: transitStopsForMap(navigationState.transitStops),
                selectedStopID: selectedTransitStopID,
                selectedRouteID: selectedTransitRouteID,
                selectedTripID: selectedTransitTripID,
                selectedTripStopIDs: transitStopIDsForMap,
                activeStopID: activeTransitStopID,
                alightingStopID: alightingTransitStopID,
                lineCoordinates: transitLineCoordinatesForMap,
                lineColor: selectedTransitLine?.colorHex
            ),
            parkedCar: placeStore.parkedCar,
            settings: navigationMapSettings,
            isSearchPresented: appRouter.sheet == .search,
            routePreviewExpanded: routePreviewExpanded,
            isBottomSheetDragging: isMapBottomSheetDragging,
            viewportPadding: CameraPadding(top: Double(mapHeaderInset), left: 24,
                                           bottom: Double(mapPanelInset), right: 24),
            commands: commands,
            weather: weatherEnabled && scenePhase == .active ? weatherConfiguration : .init(),
            weatherSamples: visibleWeatherSamples,
            selectedPlace: placeStore.selectedMapPlaces.count == 1 ? placeStore.selectedMapPlaces.first : nil
        )
        scene.isBottomSheetTrackingFinger = isNavigationPanelTrackingFinger
        return scene
    }

    @ViewBuilder
    private var transitPreviewBeginRouteOverlay: some View {
        if isTransitRoutePreview && !usesFullBleedNavigationPanel {
            beginRouteButton
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background(.ultraThinMaterial)
        }
    }

    private var shouldShowDiscoveryDrawer: Bool {
        let status = navigationStore.state.status
        return status == .idle || (status == .error && navigationStore.state.destination == nil)
    }

    private var isMapBottomSheetExpanded: Bool {
        if !placeStore.selectedMapPlaces.isEmpty { return selectedMapPlaceDetent == .expanded }
        if shouldShowDiscoveryDrawer { return discoverySheetDetent == .expanded }
        if isIOSRoutePlanningPreview { return routePreviewDetent == .expanded }
        if isNavigating { return navigationPanelDetent == .expanded }
        return false
    }

    private func mapControlStack(in geometry: GeometryProxy) -> some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    header
                    fuelStopMapControl
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                journeyNavigationGuidanceOverlay
                if isNavigating, let offer = navigationStore.state.routeOffer {
                    RouteOfferCard(offer: offer, accept: navigationStore.acceptRouteOffer,
                                   dismiss: navigationStore.dismissRouteOffer)
                        .id(offer.id)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else if isNavigating, navigationStore.state.destinationCard != nil {
                    destinationAdviceCard
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(reduceMotion ? nil : AstraGlass.spring, value: navigationStore.state.routeOffer?.id)
            .animation(reduceMotion ? nil : AstraGlass.spring, value: navigationStore.state.destinationCard)
            .padding(.horizontal, usesFullBleedNavigationPanel ? 16 : 0)
            .onGeometryChange(for: CGFloat.self) {
                max(0, $0.frame(in: .global).maxY - geometry.frame(in: .global).minY) +
                    geometry.safeAreaInsets.top + 20
            } action: { mapHeaderInset = $0 }

            if let message = navigationStore.state.errorMessage ?? placeStore.errorMessage {
                errorNotice(message)
                    .padding(.horizontal, usesFullBleedNavigationPanel ? 16 : 0)
            }

            if isNavigating, isOnRoadDrivingLeg, !isMapBottomSheetExpanded,
               DrivingControlsLayout.isVertical(screenHeight: geometry.size.height) {
                drivingSpeedOverlay(availableHeight: drivingFreeHeight(in: geometry))
                    .padding(.horizontal, 16)
            }

            Spacer(minLength: 16)

            mapBottomControls(in: geometry)
        }
        .frame(width: min(560, max(0, geometry.size.width - (usesFullBleedNavigationPanel ? 0 : 32))))
        .padding(.horizontal, usesFullBleedNavigationPanel ? 0 : 16)
        .padding(.top, 8)
        .padding(.bottom, usesFullBleedNavigationPanel ? -geometry.safeAreaInsets.bottom : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: usesFullBleedNavigationPanel && isNavigating && isOnRoadDrivingLeg ? .bottom : .center)
        .onChange(of: navigationStore.state.route?.id) { _, _ in
            journeyGuidanceExpanded = false
            currentStepExpandedOverride = nil
            routePlanningDetailsExpanded = false
            showsFullTransitItinerary = false
        }
        .onChange(of: navigationStore.state.progress?.nextManeuver?.id) { _, _ in
            journeyGuidanceExpanded = false
            currentStepExpandedOverride = nil
        }
#if DEBUG
        .task { await replayNavigationCameraPanels() }
#endif
        .onChange(of: isNavigating) { _, navigating in
            if navigating, navigationStore.state.transportMode == .car {
                navigationPanelDetent = .peek
            } else if navigating, navigationStore.state.transportMode == .transit {
                navigationPanelDetent = .medium
            } else if navigating {
                navigationPanelDetent = .peek
            } else if !navigating {
                journeyGuidanceExpanded = false
                currentStepExpandedOverride = nil
                currentStepGuidancePresentation = nil
            }
        }
    }

    /// Odsłonięta część mapy między kartą manewru a dolnym panelem i ostrzeżeniami.
    private func drivingFreeHeight(in geometry: GeometryProxy) -> CGFloat {
        let top = mapHeaderInset - geometry.safeAreaInsets.top - 8
        let bottom = mapPanelInset - geometry.safeAreaInsets.bottom
        return geometry.size.height - max(0, top) - max(0, bottom)
    }

    @ViewBuilder
    private func mapBottomControls(in geometry: GeometryProxy) -> some View {
        AnyView(mapBottomControlsBody(in: geometry))
    }

    private func mapBottomControlsBody(in geometry: GeometryProxy) -> some View {
        VStack(spacing: mapBottomControlsSpacing) {
            if isNavigating && isOnRoadDrivingLeg {
                drivingMapDock(maximumAlertsHeight: geometry.size.height < 500 ? 84 : 128,
                               screenHeight: geometry.size.height)
            } else if !isMapBottomSheetExpanded {
                mapControl(compact: geometry.size.height < 500)
                    .padding(.horizontal, usesFullBleedNavigationPanel ? 16 : 0)
            }
            navigationMapPanel(in: geometry)
                .onGeometryChange(for: CGFloat.self) {
                    max(0, geometry.frame(in: .global).maxY - $0.frame(in: .global).minY) +
                        geometry.safeAreaInsets.bottom + (isNavigating ? 8 : 12)
                } action: {
                    if !(usesFullBleedNavigationPanel && isNavigating && isOnRoadDrivingLeg) {
                        mapPanelInset = $0
                    }
                }
        }
        .onGeometryChange(for: CGFloat.self) {
            // Mapa sięga pod dolną krawędź systemową, a `geometry` kończy się nad nią. Bez tej poprawki
            // strzałka stała za nisko i nazwa ulicy wchodziła na dolne kontrolki.
            max(0, geometry.frame(in: .global).maxY - $0.frame(in: .global).minY) +
                geometry.safeAreaInsets.bottom + 8
        } action: {
            if usesFullBleedNavigationPanel && isNavigating && isOnRoadDrivingLeg {
                mapPanelInset = $0
            }
        }
    }

    private var mapBottomControlsSpacing: CGFloat {
        if isNavigating && isOnRoadDrivingLeg && isMapBottomSheetExpanded && drivingRoadAlertsHeight <= 0 {
            return 0
        }
        return 12
    }

    private func drivingMapDock(maximumAlertsHeight: CGFloat, screenHeight: CGFloat) -> some View {
        VStack(spacing: drivingRoadAlertsHeight > 0
                && !DrivingControlsLayout.isVertical(screenHeight: screenHeight) ? 10 : 0) {
            ScrollView(.vertical) {
                drivingAlertCards
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: {
                        drivingRoadAlertsHeight = $0
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.visible)
            .frame(height: min(drivingRoadAlertsHeight, maximumAlertsHeight))
            .astraPanel(density: 0.6)
            .opacity(drivingRoadAlertsHeight > 0 ? 1 : 0)
            .accessibilityHidden(drivingRoadAlertsHeight <= 0)
            // Komunikat stoi obok kolumny przycisków, dzięki czemu nie zmieniają one miejsca.
            .padding(.trailing, isMapBottomSheetExpanded
                ? 0 : DrivingControlsLayout.reservedWidth(screenHeight: screenHeight))
            if !isMapBottomSheetExpanded {
                drivingMapControls(screenHeight: screenHeight)
            }
        }
        .padding(.horizontal, 16)
        .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: {
            drivingMapDockHeight = $0
        }
    }

    @ViewBuilder
    private func navigationMapPanel(in geometry: GeometryProxy) -> some View {
        if !placeStore.selectedMapPlaces.isEmpty {
            selectedMapPlacesBottomSheet(
                maxHeight: min(geometry.size.height * 0.88,
                               max(220, geometry.size.height - mapHeaderInset - 28)),
                bottomInset: geometry.safeAreaInsets.bottom)
        } else {
            standardNavigationMapPanel(in: geometry)
        }
    }

    @ViewBuilder
    private func standardNavigationMapPanel(in geometry: GeometryProxy) -> some View {
        if shouldShowDiscoveryDrawer {
            DiscoveryDrawer(
                maximumHeight: max(160, min(geometry.size.height * 0.88,
                                            geometry.size.height - mapHeaderInset - 28)),
                collapseRequest: discoveryDrawerCollapseRequest,
                detent: $discoverySheetDetent,
                isDragging: $isMapBottomSheetDragging) { compact in
                    discoveryPanel(compact: compact)
                }
        } else if isIOSRoutePlanningPreview {
            routePlanningSheet(
                maxHeight: min(geometry.size.height * 0.88,
                               max(220, geometry.size.height - mapHeaderInset - 28)),
                bottomInset: geometry.safeAreaInsets.bottom)
        } else {
            if isNavigating {
                let standardPanelHeight = min(geometry.size.height * 0.88,
                                              max(140, geometry.size.height - mapHeaderInset - 28))
                // Rozwinięty panel chowa przyciski mapy, więc nie rezerwuje na nie miejsca.
                // Inaczej jego górna granica zmieniałaby się w trakcie rozwijania.
                // Niskie ekrany i telefony bez dolnej krawędzi systemowej nie mają na to zapasu.
                let hidesDockControls = geometry.size.height >= 500 && geometry.safeAreaInsets.bottom > 0
                // Kolumna przycisków nie ma własnej wysokości, a nad panelem zostaje z niej jeden przycisk.
                let dockHeight = DrivingControlsLayout.isVertical(screenHeight: geometry.size.height)
                    ? max(drivingMapDockHeight, DrivingControlsLayout.target(screenHeight: geometry.size.height))
                    : drivingMapDockHeight
                let drivingDockInset = hidesDockControls
                    ? (drivingRoadAlertsHeight > 0 ? min(drivingRoadAlertsHeight, 128) + 12 : 0)
                    : (dockHeight > 0 ? dockHeight + 12 : 0)
                journeyNavigationPanel(
                    maxHeight: isOnRoadDrivingLeg
                        ? min(geometry.size.height * 0.88, max(180, standardPanelHeight - drivingDockInset))
                        : standardPanelHeight,
                    bottomInset: geometry.safeAreaInsets.bottom)
            } else {
                activeScrollableMapPanel(in: geometry)
            }
        }
    }

    @ViewBuilder
    private func activeScrollableMapPanel(in geometry: GeometryProxy) -> some View {
        let maximumHeight = geometry.size.height * (geometry.size.height < 500 ? 0.48 : 0.64)
        let scrollingContent = ScrollView(.vertical) {
            activePanel
                .padding(.horizontal, usesFullBleedNavigationPanel ? 0 : 2)
                .padding(.top, usesFullBleedNavigationPanel ? 0 : 2)
                .padding(.bottom, isTransitRoutePreview && !usesFullBleedNavigationPanel ? 76 : 0)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
        }
        .scrollIndicators(.hidden)
        let standardPanel = scrollingContent
            .frame(height: min(panelHeight, maximumHeight))
            .overlay(alignment: .bottom) { transitPreviewBeginRouteOverlay }
        if navigationStore.state.status == .arrived {
            arrivalSuccessPanel(summary: scrollingContent, bottomInset: geometry.safeAreaInsets.bottom)
                .frame(maxHeight: maximumHeight)
        } else {
            standardPanel
        }
    }

    private func nearbyPlacesSheet(for request: NearbySearchRequest) -> some View {
        NearbyPlacesSheet(
            navigationStore: navigationStore,
            nearDestination: request.nearDestination,
            initialCategory: request.category,
            savedPlaces: placeStore.places,
            onSave: { placeStore.add($0) },
            onRemoveSaved: { removeFavorite(for: $0) },
            onRenameSaved: { renameFavorite(for: $0, to: $1) },
            onSelect: { destination in
                Task {
                    await navigationStore.selectNearbyPlace(
                        destination, asFinalParking: request.nearDestination)
                    placeStore.nearbyRequest = nil
                }
            })
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
    }

    private var rootMapContent: some View {
        ZStack {
            mapCanvas
            WeatherEffectLayer(configuration: weatherEnabled && scenePhase == .active ? weatherConfiguration : .init(),
                               active: scenePhase == .active,
                               perspective: mapStore.mapDimension == MapDimension.threeD.rawValue)
                .ignoresSafeArea()
            mapDistanceHaze
            mapTopGradient
            mapInteractionLayer
            parkedCarToastOverlay
        }
    }

    private var mapCanvas: some View {
        // Keep the map and its camera across temporary scene interruptions, such as
        // the screenshot UI. The energy policy pauses map updates while inactive.
        MapLibreView(scene: navigationMapScene)
            .ignoresSafeArea()
            .task(id: weatherRequestKey) { await updateWeather() }
    }

    /// Mgiełka na dalekim skraju pochylonej mapy, w kolorze jej tła. Tam MapLibre dokłada kolejne kafle
    /// i bryły budynków, więc wyłaniają się z oddali, zamiast wyskakiwać przy karcie manewru.
    private var mapDistanceHaze: some View {
        let settings = navigationMapSettings
        let dark = settings.appearance == .night || (settings.appearance == .auto && colorScheme == .dark)
        let color = Color(naviHex: dark ? NaviAstraColorPalette.mapBackgroundNight : NaviAstraColorPalette.mapBackgroundDay)
        let visible = isNavigating && settings.baseMap != .satellite && settings.cameraMode == .threeD
            && navigationStore.state.cameraState.usesNavigationPerspective
        return LinearGradient(stops: [.init(color: color.opacity(0.97), location: 0),
                                      .init(color: color.opacity(0.92), location: 0.55),
                                      .init(color: color.opacity(0.45), location: 0.82),
                                      .init(color: color.opacity(0), location: 1)],
                              startPoint: .top, endPoint: .bottom)
            .frame(height: mapHeaderInset + 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .opacity(visible ? 1 : 0)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: visible)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: mapHeaderInset)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var mapTopGradient: some View {
        // Delikatne przygaszenie mapy pod paskiem stanu i szklanym nagłówkiem.
        LinearGradient(colors: [Color.black.opacity(colorScheme == .dark ? 0.3 : 0.12), .clear],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 130)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var mapInteractionLayer: some View {
        if selectingRouteOriginOnMap {
            routeOriginMapPicker
        } else if let kind = savedPlaceMapSelectionKind {
            savedPlaceMapPicker(kind)
        } else {
            GeometryReader { geometry in
                mapControlStack(in: geometry)
            }
        }
    }

    private var parkedCarToastOverlay: some View {
        parkedCarToastView
            .frame(maxWidth: 560)
            .padding(.top, mapHeaderInset + 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .zIndex(3)
    }

    private var transitJourneyRefreshKey: String {
        let routeID = navigationStore.state.route?.id.uuidString ?? "no-route"
        let transportMode = navigationStore.state.transportMode.rawValue
        let activity = scenePhase == .active ? "foreground" : "background"
        return routeID + "-" + transportMode + "-" + activity
    }

    private var selectedMapPlacesSheetBinding: Binding<Bool> {
        Binding(
            get: {
                false
            },
            set: { isPresented in
                if !isPresented { placeStore.selectedMapPlaces = [] }
            })
    }

    private var selectedMapPlacesSheetPresentation: some View {
        selectedMapPlacesSheet
            .onDisappear { mapPlaceEstimateTask?.cancel() }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
    }

    private func handleSelectedMapPlacesSheetDismissal() {
        if openFuelEntryAfterPlaceDismiss {
            openFuelEntryAfterPlaceDismiss = false
            showsFuelStopEntry = true
            return
        }
        guard openDestinationSearchAfterPlaceDismiss else { return }
        openDestinationSearchAfterPlaceDismiss = false
        presentSearch()
    }

    private func dismissSelectedMapPlaces() {
        withAnimation(AstraGlass.spring) {
            placeStore.selectedMapPlaces = []
        }
    }

    private func selectedMapPlacesBottomSheet(maxHeight: CGFloat, bottomInset: CGFloat = 0) -> some View {
        NavigationBottomSheet(detent: $selectedMapPlaceDetent,
                              maximumHeight: maxHeight,
                              accessibilityLabel: "Szczegóły miejsca",
                              appearance: .discovery,
                              isDragging: $isMapBottomSheetDragging,
                              mediumHeightFraction: 0.58,
                              minimumMediumHeight: 400,
                              fitsPeekContent: true,
                              floatsAboveEdges: true,
                              onClose: dismissSelectedMapPlaces,
                              closeAccessibilityLabel: "Zamknij szczegóły miejsca") { detent, _ in
            Group {
                if placeStore.selectedMapPlaces.count == 1,
                   let result = placeStore.selectedMapPlaces.first {
                    VStack(spacing: 0) {
                        // Preserve loaded details and disclosure state while viewing the map.
                        selectedMapPlaceDetails(for: result,
                                                presentation: detent == .expanded ? .full : .medium,
                                                embeddedInBottomSheet: true,
                                                showsPrimaryAction: false,
                                                onExpandDetails: {
                            withAnimation(AstraGlass.spring) {
                                selectedMapPlaceDetent = .expanded
                            }
                        })
                        .frame(height: detent == .peek ? 0 : nil, alignment: .top)
                        .clipped()
                        .allowsHitTesting(detent != .peek)
                        .accessibilityHidden(detent == .peek)

                        if detent == .peek {
                            selectedMapPlacesPeek
                        }
                    }
                } else if detent == .peek {
                    selectedMapPlacesPeek
                } else {
                    selectedMapPlacesChoices
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 2)
            .padding(.bottom, detent == .peek ? max(14, bottomInset - 8) : 18)
        } footer: { detent, _ in
            if detent != .peek,
               placeStore.selectedMapPlaces.count == 1,
               let result = placeStore.selectedMapPlaces.first {
                AstraActionButton(isNavigating ? "Dodaj przystanek" : "Wyznacz trasę",
                                  symbol: isNavigating ? "plus" : "arrow.triangle.turn.up.right.diamond.fill") {
                    planRoute(from: result)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, max(14, min(24, bottomInset * 0.6)))
            } else {
                EmptyView()
            }
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .onDisappear {
            mapPlaceEstimateTask?.cancel()
            handleSelectedMapPlacesSheetDismissal()
        }
    }

    private var rootPreferredColorScheme: ColorScheme? {
        guard mapCapabilities.supportsApplicationDarkMode else { return nil }
        switch mapSettings.appearance {
        case .auto: return nil
        case .night: return .dark
        case .day: return .light
        }
    }

    private var rootPresentationContent: some View {
        rootMapContent
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                if tripPlanning.requestedTripID != nil { appRouter.present(.plannedTrips) }
                while !Task.isCancelled {
                    await tripPlanning.refreshUpcoming()
                    do { try await Task.sleep(for: .seconds(300)) } catch { return }
                }
            }
            .onChange(of: tripPlanning.requestedTripID) { _, id in
                if id != nil { appRouter.present(.plannedTrips) }
            }
            .onChange(of: navigationStore.state.status) { _, status in
                if status == .navigating, let id = pendingPlannedTripID, let occurrence = pendingPlannedTripOccurrence,
                   tripPlanning.trips.first(where: { $0.id == id })?.destination.id == navigationStore.state.destination?.id {
                    pendingPlannedTripID = nil
                    pendingPlannedTripOccurrence = nil
                    tripPlanning.complete(id, occurrence: occurrence)
                } else if status == .navigating, let destination = navigationStore.state.destination {
                    tripPlanning.completeReminder(for: destination)
                } else if status == .idle {
                    pendingPlannedTripID = nil
                    pendingPlannedTripOccurrence = nil
                }
            }
            .transaction { transaction in
                if reduceMotion { transaction.animation = nil }
            }
            .task(id: transitJourneyRefreshKey) {
                guard scenePhase == .active else { return }
                await refreshTransitJourneyDetails()
            }
            .preferredColorScheme(rootPreferredColorScheme)
            .fullScreenCover(item: $tripCoordinator.workspace, onDismiss: finishIOSPlanning) { presentation in
                iosTripWorkspace(presentation)
            }
            .fullScreenCover(isPresented: $isARNavigationPresented) {
                if let route = navigationStore.state.route {
                    ARNavigationView(route: route,
                                     progress: navigationStore.state.progress,
                                     location: navigationStore.state.location,
                                     onClose: { isARNavigationPresented = false })
                } else {
                    AstraEmptyState("Brak aktywnej trasy",
                                    message: "Uruchom prowadzenie piesze, aby skorzystać z widoku AR.",
                                    symbol: "location.slash.fill") {
                        AstraActionButton("Wróć do mapy", symbol: "map.fill") { isARNavigationPresented = false }
                    }
                    .frame(maxHeight: .infinity)
                    .background { AstraBackdrop() }
                }
            }
            .onChange(of: isNavigating) { _, active in
                if !active { isARNavigationPresented = false }
            }
            .onChange(of: navigationStore.state.transportMode) { _, mode in
                if mode != .walking { isARNavigationPresented = false }
            }
    }

    private var rootContentWithPrimarySheets: some View {
        rootPresentationContent
            .sheet(isPresented: $showsFuelStopEntry) {
                FuelStopQuickSheet(store: energyStore, stations: fuelStopEntryCandidates, trips: placeStore.trips) {
                    fuelStopStore.saved(stationIDs: Set(fuelStopEntryCandidates.map(\.id)))
                }
            }
            .sheet(item: appSheetBinding, onDismiss: handleAppSheetDismissal) { destination in
                appSheet(destination)
            }
            .sheet(item: $transitStore.selectedSheet) { selection in
                TransitDetailsSheet(selection: selection, transitStore: transitStore,
                                    onSelectDeparture: { departure in
                    openTransitDeparture(departure)
                })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
    }

    private var rootContentWithPlaceSheets: some View {
        rootContentWithPrimarySheets
            .sheet(item: $selectedParkedCar) { car in
                parkedCarDetailsSheet(for: car)
            }
            .onChange(of: ParkedCarReminder.shared.opensCard, initial: true) { _, opens in
                guard opens else { return }
                ParkedCarReminder.shared.opensCard = false
                openParkedCarDetails()
            }
            .sheet(isPresented: selectedMapPlacesSheetBinding,
                   onDismiss: handleSelectedMapPlacesSheetDismissal) {
                selectedMapPlacesSheetPresentation
            }
    }

    private var rootContentWithAllSheets: some View {
        rootContentWithPlaceSheets
            .sheet(item: $placeStore.nearbyRequest) { request in
                nearbyPlacesSheet(for: request)
            }
    }

    private var rootContentWithLifecycle: some View {
        rootContentWithAllSheets
            .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
                Task { @MainActor in mapStore.reloadFromDefaults() }
            }

    }

    private var rootContentWithStateObservers: some View {
        rootContentWithLifecycle
            .onChange(of: navigationStore.state.destination?.id) { _, _ in
                destinationExpanded = false
                routePreviewExpanded = false
                isSavingPlace = false
            }
            .onChange(of: navigationStore.state.location?.coordinate) { _, _ in
                guard scenePhase == .active else { return }
                Task { await refreshQuickDestinationETAs() }
            }
            .onChange(of: navigationStore.state.searchMapCenter) { _, center in
                guard let center else { return }
                if selectingRouteOriginOnMap {
                    updatePickedRouteOrigin(center)
                } else if savedPlaceMapSelectionKind != nil {
                    updateSavedPlaceMapSelection(center)
                }
            }
            .onChange(of: quickETADestinationFingerprint) { _, _ in
                quickETAEstimates = [:]
                Task { await refreshQuickDestinationETAs() }
            }
            .onChange(of: navigationStore.state.status) { previous, status in
                handleNavigationStatusChange(status, previous: previous)
                navigationStore.refreshEnergyPolicy()
            }
    }

    var body: some View {
        rootContentWithStateObservers
            .task(id: fuelStopMonitoringKey) { await monitorFuelStops() }
            .foregroundStyle(Color.naviTextPrimary)
            .overlay(alignment: .top) {
                FavoriteFeedbackOverlay(feedback: $favoriteFeedback)
                    .padding(.top, 104)
            }
            .modifier(rootConfirmationDialogs)
    }

    private var rootConfirmationDialogs: ContentViewRootDialogs {
        let favoriteRemovalMessage: String
        if let destinationName = navigationStore.state.destination?.name {
            favoriteRemovalMessage = destinationName
        } else {
            favoriteRemovalMessage = ""
        }

        return ContentViewRootDialogs(
            showFavoriteRemovalConfirmation: $showFavoriteRemovalConfirmation,
            showParkedCarReplacementConfirmation: $showParkedCarReplacementConfirmation,
            showMapLocationActions: $showMapLocationActions,
            favoriteRemovalMessage: favoriteRemovalMessage,
            onRemoveFavorite: {
                guard let destination = navigationStore.state.destination else { return }
                _ = removeFavorite(for: destination)
            },
            onReplaceParkedCar: {
                guard let coordinate = pendingParkedCarCoordinate else { return }
                persistParkedCar(at: coordinate, accuracy: pendingParkedCarAccuracy,
                                 parkedAt: pendingParkedCarDate ?? Date())
                pendingParkedCarCoordinate = nil
                pendingParkedCarAccuracy = nil
                pendingParkedCarDate = nil
            },
            onCorrectParkedCar: {
                guard let coordinate = pendingParkedCarCoordinate else { return }
                placeStore.moveParkedCar(to: coordinate, gpsAccuracy: pendingParkedCarAccuracy)
                pendingParkedCarCoordinate = nil
                pendingParkedCarAccuracy = nil
                pendingParkedCarDate = nil
            },
            onCancelParkedCarReplacement: {
                pendingParkedCarCoordinate = nil
                pendingParkedCarAccuracy = nil
                pendingParkedCarDate = nil
            },
            onSaveParkedCarHere: {
                guard let coordinate = mapActionCoordinate else { return }
                requestParkedCarSave(at: coordinate, accuracy: nil)
                mapActionCoordinate = nil
            },
            onSelectMapPointAsDestination: {
                guard let coordinate = mapActionCoordinate else { return }
                selectMapCoordinate(coordinate)
                mapActionCoordinate = nil
            },
            onCancelMapLocationActions: { mapActionCoordinate = nil })
    }

    private func parkedCarDetailsSheet(for car: ParkedCar) -> some View {
        let car = placeStore.parkedCar.flatMap { $0.id == car.id ? $0 : nil } ?? car
        let sheet = ParkedCarDetailsSheet(
            car: car,
            onEstimateRoute: {
                guard !isNavigating, placeStore.parkedCar?.id == car.id else { return nil }
                return try await navigationStore.estimatedWalkingRoute(to: car.destination)
            },
            startsEditing: parkedCarStartsInEditMode,
            canGuide: freshParkedCarLocation != nil && !isNavigating,
            guideUnavailableReason: isNavigating ? "Zakończ bieżącą nawigację, aby wrócić do auta." : "Czekam na aktualną pozycję GPS.",
            straightDistance: freshParkedCarLocation.map { $0.coordinate.distance(to: car.coordinate) },
            canRestorePrevious: placeStore.previousParkedCar != nil,
            onRestorePrevious: restorePreviousParkedCar,
            onCorrectLocation: { await correctParkedCarLocation(car) },
            onShowMap: {
                selectedParkedCar = nil
                navigationStore.focusMap(on: car.coordinate, zoom: 17)
            },
            onGuide: { guideToParkedCar(car) },
            onUpdate: { updated in
                guard placeStore.parkedCar?.id == updated.id,
                      placeStore.updateParkedCar(updated) else { return false }
                selectedParkedCar = placeStore.parkedCar
                return true
            },
            onRemove: {
                guard placeStore.parkedCar?.id == car.id,
                      placeStore.removeParkedCar() else { return false }
                selectedParkedCar = nil
                return true
            })
        let content = sheet.presentationDragIndicator(.visible)
        return content.task {
            while !Task.isCancelled {
                if !isNavigating { navigationStore.refreshCurrentLocation() }
                do { try await Task.sleep(for: .seconds(10)) }
                catch { return }
            }
        }
    }

}

private struct ContentViewRootDialogs: ViewModifier {
    @Binding var showFavoriteRemovalConfirmation: Bool
    @Binding var showParkedCarReplacementConfirmation: Bool
    @Binding var showMapLocationActions: Bool

    let favoriteRemovalMessage: String
    let onRemoveFavorite: () -> Void
    let onReplaceParkedCar: () -> Void
    let onCorrectParkedCar: () -> Void
    let onCancelParkedCarReplacement: () -> Void
    let onSaveParkedCarHere: () -> Void
    let onSelectMapPointAsDestination: () -> Void
    let onCancelMapLocationActions: () -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Usunąć z Ulubionych?", isPresented: $showFavoriteRemovalConfirmation,
                                titleVisibility: .visible) {
                Button("Usuń", role: .destructive, action: onRemoveFavorite)
                Button("Anuluj", role: .cancel) { }
            } message: {
                Text(favoriteRemovalMessage)
            }
            .confirmationDialog("Masz zapisane miejsce samochodu",
                                isPresented: $showParkedCarReplacementConfirmation,
                                titleVisibility: .visible) {
                Button("Zapisz nowe parkowanie", action: onReplaceParkedCar)
                Button("Popraw tylko położenie", action: onCorrectParkedCar)
                Button("Anuluj", role: .cancel, action: onCancelParkedCarReplacement)
            } message: {
                Text("Nowe parkowanie zaczyna się bez notatki i czasu końca, a poprzednie miejsce możesz przywrócić przez 48 godzin. Poprawienie położenia zachowuje szczegóły.")
            }
            .confirmationDialog("Punkt na mapie", isPresented: $showMapLocationActions,
                                titleVisibility: .visible) {
                Button("Tu zaparkowałem", systemImage: "car.side.fill", action: onSaveParkedCarHere)
                Button("Wybierz jako cel", systemImage: "mappin.and.ellipse",
                       action: onSelectMapPointAsDestination)
                Button("Anuluj", role: .cancel, action: onCancelMapLocationActions)
            }
    }
}
