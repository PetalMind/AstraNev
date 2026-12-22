import SwiftUI
import AVFoundation
#if os(iOS)
import UIKit
#endif

extension ContentView {
    @ViewBuilder
    var activePanel: some View {
        switch navigationStore.state.status {
        case .destinationPreview:
            destinationCard
        case .routeCalculating:
            routeCalculatingCard
        case .routePreview:
            routePreviewCard
                .transition(.move(edge: .bottom).combined(with: .opacity))
        case .navigating, .rerouting:
            journeyPanel
                .transition(.move(edge: .bottom).combined(with: .opacity))
        case .arrived:
            arrivalCard
        case .error where navigationStore.state.destination != nil:
            routePreviewCard
        case .idle, .error:
            discoveryPanel()
        }
    }

    var selectedMapPlacesSheet: some View {
        NavigationStack {
            Group {
                if placeStore.selectedMapPlaces.count > 1 {
                    ScrollView { selectedMapPlacesChoices.padding(18) }
                } else if let result = placeStore.selectedMapPlaces.first {
                    selectedMapPlaceDetails(for: result)
                }
            }
            .navigationTitle(selectedMapPlacesSheetTitle)
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Zamknij", systemImage: "xmark") { placeStore.selectedMapPlaces = [] }
                }
            }
        }
    }

    var selectedMapPlacesSheetTitle: String {
        guard placeStore.selectedMapPlaces.count > 1 else {
            return placeStore.selectedMapPlaces.first?.destination.name ?? "Miejsce"
        }
        return "Wybierz miejsce"
    }

    func mapPlaceSelectionRow(_ result: SearchResult) -> some View {
        Button {
            withAnimation(AstraGlass.spring) { presentMapPlace(result) }
        } label: {
            HStack(spacing: 13) {
                AstraIconTile(symbol: result.isPOI ? "mappin.and.ellipse" : "mappin")
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.destination.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.naviTextPrimary)
                        .lineLimit(2)
                    Text(mapPlaceSelectionSubtitle(result))
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                        .lineLimit(2)
                    if let distance = mapPlaceSelectionDistance(result) {
                        Text(distance)
                            .font(.footnote.weight(.medium).monospacedDigit())
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                AstraChevron()
            }
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel("Pokaż miejsce \(result.destination.name), \(mapPlaceSelectionSubtitle(result))")
    }

    var selectedMapPlacesPeek: some View {
        let results = placeStore.selectedMapPlaces
        let result = results.count == 1 ? results.first : nil
        let title = result?.destination.name ?? "Miejsca w pobliżu"
        let summary = result.map { selectedMapPlaceCompactSummary($0) }
            ?? "Wybierz jedno z \(results.count) miejsc"
        return Button {
            guard !isMapBottomSheetDragging else { return }
            withAnimation(AstraGlass.spring) { selectedMapPlaceDetent = .medium }
        } label: {
            AstraRow(title, subtitle: summary,
                     symbol: result == nil ? "square.stack.3d.up.fill" : "mappin.and.ellipse",
                     filledIcon: true) { AstraChevron(symbol: "chevron.up") }
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel(result == nil ? "Miejsca w pobliżu, liczba: \(results.count)" : "\(title), \(summary)")
        .accessibilityHint(result == nil ? "Rozwiń listę miejsc" : "Rozwiń szczegóły miejsca")
    }

    private func selectedMapPlaceCompactSummary(_ result: SearchResult) -> String {
        if let summary = result.travelSummary { return summary }
        return "Oczekiwanie na wyznaczenie trasy"
    }

    private func mapPlaceSelectionSubtitle(_ result: SearchResult) -> String {
        let category = result.category.map(PlaceCategoryPresentation.title) ?? "Miejsce"
        guard let address = result.destination.address?.trimmingCharacters(in: .whitespacesAndNewlines),
              !address.isEmpty else { return category }
        return "\(category) · \(address)"
    }

    private func mapPlaceSelectionDistance(_ result: SearchResult) -> String? {
        result.travelSummary ?? "Wybierz miejsce, aby obliczyć trasę"
    }

    var selectedMapPlacesChoices: some View {
        VStack(alignment: .leading, spacing: 14) {
            AstraSectionHeader("Wybierz miejsce") {
                AstraBadge(title: "\(placeStore.selectedMapPlaces.count)")
            }
            VStack(spacing: 0) {
                ForEach(placeStore.selectedMapPlaces) { result in
                    mapPlaceSelectionRow(result)
                    if result.id != placeStore.selectedMapPlaces.last?.id { AstraRowDivider() }
                }
            }
            .padding(.horizontal, 14)
            .astraPlate(radius: AstraGlass.Radius.card)
        }
    }

    @ViewBuilder
    func selectedMapPlaceDetails(for result: SearchResult,
                                 presentation: PlaceDetailsPresentation = .full,
                                 embeddedInBottomSheet: Bool = false,
                                 showsPrimaryAction: Bool = true,
                                 onExpandDetails: (() -> Void)? = nil) -> some View {
        let details = PlaceDetailsView(
            result: result,
            isSaved: isMapPlaceSaved(result),
            onSave: { placeStore.add(result.navigationDestination) },
            isNavigating: isNavigating,
            primaryActionTitle: isNavigating ? "Dodaj przystanek" : "Wyznacz trasę",
            presentation: presentation,
            embeddedInBottomSheet: embeddedInBottomSheet,
            showsPrimaryAction: showsPrimaryAction,
            onExpandDetails: onExpandDetails,
            onRouteFromPlace: { setMapPlaceAsRouteOrigin(result) },
            onRemove: { removeFavorite(for: result.destination) },
            onRename: { renameFavorite(for: result.destination, to: $0) },
            onAddFuelEntry: { openFuelEntry(for: $0) },
            onPlanRoute: { planRoute(from: result) })

        if embeddedInBottomSheet {
            details.id(result.placeIdentity.cacheKey)
        } else {
            ScrollView {
                details
                    .id(result.placeIdentity.cacheKey)
                    .padding()
            }
        }
    }

    func isMapPlaceSaved(_ result: SearchResult) -> Bool {
        placeStore.places.contains {
            $0.kind == .favorite && $0.destination.coordinate == result.destination.coordinate
        }
    }

    func setMapPlaceAsRouteOrigin(_ result: SearchResult) {
        let destination = result.navigationDestination
        if navigationStore.state.destination == nil {
            openDestinationSearchAfterPlaceDismiss = true
        }
        withAnimation(AstraGlass.spring) {
            placeStore.selectedMapPlaces = []
        }
        placeStore.recordSearch(destination)
        Task {
            await navigationStore.setRouteOrigin(RoutePoint(
                destination, source: destination.poi == nil ? .search : .poi))
        }
    }

    func planRoute(from result: SearchResult) {
        let destination = result.navigationDestination
        withAnimation(AstraGlass.spring) {
            placeStore.selectedMapPlaces = []
        }
        if isNavigating {
            Task { await navigationStore.addWaypoint(destination) }
        } else {
            selectDestination(destination)
        }
    }

    func handleNavigationStatusChange(_ status: NavigationStatus, previous: NavigationStatus? = nil) {
        switch status {
        case .navigating, .rerouting:
            routePreviewExpanded = false
            parkedCarPromptExpiresAt = nil
        case .arrived, .idle:
            routePreviewExpanded = false
            navigationPanelExpanded = false
            if status == .arrived, navigationStore.state.transportMode == .car {
                arrivalCarPromptDismissed = false
                parkedCarPromptExpiresAt = Date().addingTimeInterval(5 * 60)
            } else if status == .idle, previous != .arrived {
                parkedCarPromptExpiresAt = nil
            }
        case .destinationPreview, .routeCalculating, .routePreview, .error:
            navigationPanelExpanded = false
            parkedCarPromptExpiresAt = nil
        }
    }

    var header: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                if isNavigating {
#if os(iOS)
                    // Aktywne prowadzenie na iOS ma osobną nakładkę.
                    EmptyView()
#else
                    if navigationStore.state.transportMode == .transit || parkRideIsUsingTransitLeg {
                        transitNavigationHeader
                    } else {
                        currentStepGuidanceCard
                    }
#endif
                } else if hasRoutePreviewContext {
                    routePreviewHeader
                } else {
                    weatherMapControl
                    Spacer(minLength: 0)
                }
            }
        }
    }

    @ViewBuilder
    var gpsStatusIndicator: some View {
        let fixAge = navigationStore.state.location.map { Date().timeIntervalSince($0.timestamp) } ?? .infinity
        let warning: (String, String, Color)? = switch navigationStore.state.gpsQuality {
        case .good, .excellent: nil
        case .predicted where fixAge < 15: nil
        case .predicted, .weak: ("Sygnał GPS słaby", "location.circle", Color.astraWarning)
        case .noSignal: ("Słaby sygnał GPS · prowadzenie może być niedokładne", "location.slash", Color.astraDanger)
        }
        if let warning {
            HStack(spacing: 7) {
                Image(systemName: warning.1).foregroundStyle(warning.2)
                Text(warning.0).foregroundStyle(Color.naviTextPrimary)
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .astraGlass(Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(warning.0)
        }
    }

    @ViewBuilder
    var mapLayerMenuActions: some View {
        Section("Mapa") {
            ForEach(BaseMap.allCases.filter { mapCapabilities.supports($0) }) { baseMap in
                Button {
                    supportedBaseMap.wrappedValue = baseMap.rawValue
                } label: {
                    mapMenuLabel(baseMap.title, selected: supportedBaseMap.wrappedValue == baseMap.rawValue)
                }
            }

            if mapCapabilities.supports3DCamera {
                ForEach(MapDimension.allCases) { dimension in
                    Button {
                        mapStore.mapDimension = dimension.rawValue
                    } label: {
                        mapMenuLabel(dimension.title, selected: mapStore.mapDimension == dimension.rawValue)
                    }
                }
            }
        }

        Section("Warstwy") {
            Toggle("Znaki drogowe", isOn: $mapStore.mapRoadSignsVisible)
            if mapStore.mapRoadSignsVisible {
#if !os(iOS)
                roadPOIStatusLabel
#endif
                Text("Zbliż mapę, aby zobaczyć znaki drogowe")
                    .font(.caption)
                    .foregroundStyle(Color.naviTextSecondary)
            }
            if mapCapabilities.supportsTrafficOverlay {
                Toggle("Ruch drogowy", isOn: $mapStore.mapTrafficVisible)
            }
            if mapCapabilities.supportsPOIToggle {
                Toggle("Punkty POI", isOn: $mapStore.mapPOIVisible)
            }
            if mapCapabilities.supportsTransitOverlay {
                Toggle("Wyróżnij kolej i tramwaje", isOn: $mapStore.mapTransitVisible)
            }
            if mapCapabilities.supportsCyclingOverlay {
                Toggle("Ścieżki rowerowe", isOn: $mapStore.mapCyclingVisible)
                if mapStore.mapCyclingVisible {
                    cyclingPathsStatusLabel
                }
            }
            if mapCapabilities.supports3DBuildings {
                Toggle("Budynki 3D", isOn: $mapStore.mapBuildingsVisible)
            }
        }
    }

    @ViewBuilder
    private var cyclingPathsStatusLabel: some View {
#if os(iOS)
        switch mapStore.cyclingPathsStatus {
        case .zoomIn:
            Label("Zbliż mapę, aby zobaczyć ścieżki", systemImage: "plus.magnifyingglass")
                .font(.caption)
                .foregroundStyle(Color.naviTextSecondary)
        case .unavailable:
            Label("Nie można wyświetlić ścieżek. Spróbuj później.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(Color.naviTextSecondary)
        case .disabled, .loading, .loaded:
            EmptyView()
        }
#else
        switch mapStore.cyclingPathsStatus {
        case .disabled:
            EmptyView()
        case .zoomIn:
            Label("Zbliż mapę, aby pobrać dane", systemImage: "plus.magnifyingglass")
                .font(.caption)
                .foregroundStyle(Color.naviTextSecondary)
        case .loading:
            Label("Pobieranie ścieżek…", systemImage: "arrow.triangle.2.circlepath")
                .font(.caption)
                .foregroundStyle(Color.naviTextSecondary)
        case .loaded(count: 0, truncated: _):
            Label("Brak oznaczonych ścieżek w tym widoku", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(Color.naviTextSecondary)
        case .loaded(let count, let truncated):
            Label(truncated ? "Ścieżki · ponad \(count) odc." : "Ścieżki · \(count) odc.",
                  systemImage: "bicycle")
                .font(.caption)
                .foregroundStyle(Color.naviTextSecondary)
        case .unavailable:
            Label("Dane ścieżek są niedostępne", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(Color(naviHex: NaviAstraColorPalette.warning))
        }
#endif
    }

    var mapLayersMenu: some View {
        Menu {
            mapLayerMenuActions
        } label: {
#if os(iOS)
            mapToolLabel(symbol: "square.3.layers.3d")
#else
            circleSurface {
                Image(systemName: "square.3.layers.3d")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.naviTextPrimary)
            }
#endif
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Wygląd i warstwy mapy")
    }

    var journeyMapLayersMenu: some View {
        Menu {
            mapLayerMenuActions
        } label: {
            journeyActionLabel("Wygląd i warstwy", symbol: "square.3.layers.3d")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Wygląd i warstwy mapy")
    }

    @ViewBuilder
    func mapMenuLabel(_ title: String, selected: Bool) -> some View {
        if selected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    var routePreviewHeader: some View {
        HStack(spacing: 10) {
            Button {
                navigationStore.stop()
            } label: {
                AstraFloatingLabel(symbol: "chevron.left")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Wróć do mapy")

            Text("Podgląd trasy")
                .font(.headline)
                .foregroundStyle(Color.naviTextPrimary)
                .lineLimit(1)
                .padding(.horizontal, 18)
                .frame(minHeight: 48)
                .astraGlass(Capsule())
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)
            weatherMapControl
        }
    }

    var searchButton: some View {
        HStack(spacing: 10) {
            Button(action: presentSearch) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text("Szukaj miejsca lub połączenia")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.naviTextPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 54)
                .astraPlate(in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.astraPress)
            .accessibilityHint("Otwiera wyszukiwanie miejsc, adresów i połączeń")

            AstraIconButton("Ustawienia", symbol: "gearshape.fill", size: 54) {
                appRouter.present(.settings)
            }
        }
    }

    @ViewBuilder
    var routeEndpointFields: some View {
#if os(iOS)
        // Keep endpoint and drag/drop metadata out of the enclosing preview's
        // generic type. iOS 27 can exhaust the stack resolving that combined tree.
        AnyView(routeEndpointFieldsBody)
#else
        routeEndpointFieldsBody
#endif
    }

    private var routeEndpointFieldsBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                routeEndpointRow(
                    name: routeOriginPoint?.name ?? "Twoja lokalizacja",
                    caption: "Punkt startowy",
                    symbol: routeOriginPoint?.isCurrentLocation == true ? "location.fill" : "circle.circle.fill",
                    tint: routeOriginPoint?.isCurrentLocation == true ? .astraLocation : .naviTextSecondary,
                    accessibility: "Punkt startowy: \(routeOriginPoint?.name ?? "Twoja lokalizacja")"
                ) { appRouter.present(.originPicker) }

                AstraIconButton("Zamień punkt startowy i cel", symbol: "arrow.up.arrow.down",
                                tint: .accentColor, size: 40, action: swapRouteEndpoints)
                    .disabled(navigationStore.state.destination == nil || routeOriginPoint == nil)
            }

            routeWaypointRows(darkStyle: false)
            routeWaypointConnector(darkStyle: false)

            routeEndpointRow(
                name: navigationStore.state.destination?.name ?? "Dokąd?",
                caption: navigationStore.state.destination?.address ?? "Cel podróży",
                symbol: "mappin",
                tint: .accentColor,
                accessibility: "Cel podróży: \(navigationStore.state.destination?.name ?? "Wybierz miejsce")",
                action: presentSearch)

            AstraRowDivider(inset: 47)
            routeWaypointAddButton()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .astraPlate(radius: AstraGlass.Radius.card)
    }

    private func routeEndpointRow(name: String, caption: String, symbol: String, tint: Color,
                                  accessibility: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                AstraIconTile(symbol: symbol, tint: tint, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.naviTextPrimary)
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(Color.naviTextSecondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel(accessibility)
    }

    @ViewBuilder
    func routeWaypointRows(darkStyle: Bool) -> some View {
#if os(iOS)
        AnyView(routeWaypointRowsBody(darkStyle: darkStyle))
#else
        routeWaypointRowsBody(darkStyle: darkStyle)
#endif
    }

    @ViewBuilder
    private func routeWaypointRowsBody(darkStyle: Bool) -> some View {
        ForEach(Array(navigationStore.state.waypoints.enumerated()), id: \.element.id) { index, waypoint in
            routeWaypointConnector(darkStyle: darkStyle)
            routeWaypointRow(waypoint, index: index, darkStyle: darkStyle)
        }
    }

    func routeWaypointConnector(darkStyle: Bool) -> some View {
        HStack(spacing: 0) {
            Capsule()
                .fill(LinearGradient(colors: [Color.astraRoute.opacity(0.75), Color.accentColor.opacity(0.75)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 3, height: 14)
                .frame(width: 34)
            Spacer(minLength: 0)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    func routeWaypointRow(_ waypoint: Destination, index: Int, darkStyle: Bool) -> some View {
#if os(iOS)
        AnyView(routeWaypointRowBody(waypoint, index: index, darkStyle: darkStyle))
#else
        routeWaypointRowBody(waypoint, index: index, darkStyle: darkStyle)
#endif
    }

    private func routeWaypointRowBody(_ waypoint: Destination, index: Int, darkStyle: Bool) -> some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.system(.footnote, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Color.astraRoute.gradient, in: Circle())
                .frame(width: 34)

            VStack(alignment: .leading, spacing: 1) {
                Text(waypoint.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.naviTextPrimary)
                Text(waypoint.address.map { "Przystanek \(index + 1) · \($0)" } ?? "Przystanek \(index + 1)")
                    .font(.caption)
                    .foregroundStyle(Color.naviTextSecondary)
            }
            .lineLimit(1)

            Spacer(minLength: 3)

            AnyView(routeStopDragHandle(identifier: waypoint.id.uuidString,
                                        label: "przystanek \(index + 1)",
                                        darkStyle: darkStyle))

            AstraIconButton("Usuń przystanek \(index + 1)", symbol: "xmark", size: 30) {
                Task { await navigationStore.removeWaypoint(waypoint.id) }
            }
            .disabled(navigationStore.state.status != .routePreview && navigationStore.state.status != .navigating)
        }
        .frame(minHeight: AstraGlass.target)
        .dropDestination(for: String.self) { draggedIDs, location in
            guard let draggedID = draggedIDs.first else { return false }
            return acceptRouteStopDrop(draggedID,
                                       targetID: waypoint.id.uuidString,
                                       insertAfterTarget: location.y >= 22)
        } isTargeted: { isTargeted in
            updateRouteStopDropTarget(waypoint.id.uuidString, isTargeted: isTargeted)
        }
        .modifier(RouteStopDropTargetHighlight(isTargeted: routeStopDropTargetID == waypoint.id.uuidString))
        .accessibilityHint("Przeciągnij przystanek, aby zmienić jego kolejność na trasie")
    }

    func routeWaypointAddButton() -> some View {
        Button {
            selectingRouteOriginInSearch = false
            addingWaypoint = true
            appRouter.present(.search)
        } label: {
            HStack(spacing: 13) {
                AstraIconTile(symbol: "plus", size: 34)
                Text("Dodaj przystanek")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.astraPress)
        .disabled(navigationStore.state.waypoints.count >= 8 || navigationStore.state.status != .routePreview)
        .accessibilityLabel("Dodaj przystanek przed celem podróży")
    }

    var routeOriginPicker: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AstraGlass.Space.section) {
                    originPickerGroup(title: nil) {
                        originPickerRow("Moja lokalizacja", subtitle: "Start z bieżącej pozycji GPS",
                                        symbol: "location.fill", tint: .astraLocation) {
                            appRouter.dismiss(.originPicker)
                            Task { await navigationStore.setRouteOrigin(nil) }
                        }
                        AstraRowDivider()
                        originPickerRow("Wyszukaj miejsce", symbol: "magnifyingglass") {
                            openOriginSearchAfterPickerDismiss = true
                            appRouter.dismiss(.originPicker)
                        }
                        AstraRowDivider()
                        originPickerRow("Wybierz na mapie", symbol: "mappin.and.ellipse",
                                        action: beginRouteOriginMapSelection)
                    }

                    if !placeStore.places.isEmpty {
                        originPickerGroup(title: "Zapisane miejsca") {
                            ForEach(placeStore.places) { place in
                                originPickerRow(place.displayName, subtitle: place.destination.address,
                                                symbol: place.icon.symbol) {
                                    applyRouteOrigin(
                                        place.navigationDestination,
                                        source: place.kind == .favorite ? .favorite : .savedPlace)
                                }
                                if place.id != placeStore.places.last?.id { AstraRowDivider() }
                            }
                        }
                    }

                    let recent = recentRouteOrigins
                    if !recent.isEmpty {
                        originPickerGroup(title: "Ostatnie miejsca") {
                            ForEach(recent) { destination in
                                originPickerRow(destination.name, subtitle: destination.address,
                                                symbol: "clock.arrow.circlepath", tint: .naviTextSecondary) {
                                    applyRouteOrigin(destination, source: .history)
                                }
                                if destination.id != recent.last?.id { AstraRowDivider() }
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 28)
                .astraReadableColumn()
            }
            .astraSheet()
            .navigationTitle("Punkt startowy")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anuluj", systemImage: "xmark") { appRouter.dismiss(.originPicker) }
                }
            }
        }
    }

    private var recentRouteOrigins: [Destination] {
        Array((placeStore.searches.map(\.destination) + recentDestinations)
            .reduce(into: [Destination]()) { values, destination in
                if !values.contains(where: { $0.coordinate == destination.coordinate }) {
                    values.append(destination)
                }
            }.prefix(12))
    }

    private func originPickerGroup<Rows: View>(title: String?, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { AstraSectionHeader(title) }
            VStack(spacing: 0) { rows() }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .astraPlate(radius: AstraGlass.Radius.card)
        }
    }

    private func originPickerRow(_ title: String, subtitle: String? = nil, symbol: String,
                                 tint: Color = .accentColor, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            AstraRow(title, subtitle: subtitle, symbol: symbol, tint: tint)
                .padding(.vertical, 9)
        }
        .buttonStyle(.astraPress)
    }

    var routeOriginMapPicker: some View {
        AstraMapPointPicker(
            title: "Wybierz punkt startu",
            pinSymbol: "mappin",
            address: pickedRouteOriginAddress,
            hasPoint: pickedRouteOriginCoordinate != nil,
            confirmTitle: "Ustaw jako punkt startu",
            confirmSymbol: "checkmark",
            onBack: {
                selectingRouteOriginOnMap = false
                navigationStore.state.routeOriginMapSelectionActive = false
                appRouter.present(.originPicker)
            },
            onConfirm: confirmRouteOriginMapSelection)
    }

    func savedPlaceMapPicker(_ kind: PlaceKind) -> some View {
        AstraMapPointPicker(
            title: "Zapisz \(kind.title.lowercased())",
            pinSymbol: kind.defaultIcon.symbol,
            address: savedPlaceMapAddress,
            hasPoint: savedPlaceMapCoordinate != nil,
            confirmTitle: "Zapisz \(kind.title.lowercased())",
            confirmSymbol: "checkmark",
            onBack: {
                savedPlaceMapGeocodingTask?.cancel()
                savedPlaceMapSelectionKind = nil
                appRouter.present(.search)
            },
            onConfirm: confirmSavedPlaceMapSelection)
    }

    func beginSavedPlaceMapSelection(as kind: PlaceKind) {
        savedPlaceMapSelectionKind = kind
        let coordinate = navigationStore.state.searchMapCenter ?? navigationStore.state.location?.coordinate
            ?? navigationStore.state.destination?.coordinate
        savedPlaceMapCoordinate = coordinate
        savedPlaceMapAddress = nil
        appRouter.dismiss(.search)
        if let coordinate {
            navigationStore.focusMap(on: coordinate, zoom: 15.5)
            updateSavedPlaceMapSelection(coordinate)
        }
    }

    func updateSavedPlaceMapSelection(_ coordinate: Coordinate) {
        savedPlaceMapCoordinate = coordinate
        savedPlaceMapAddress = nil
        savedPlaceMapGeocodingTask?.cancel()
        savedPlaceMapGeocodingTask = Task {
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled, savedPlaceMapSelectionKind != nil,
                  savedPlaceMapCoordinate == coordinate else { return }
            let address = await GUGiKAddressProvider().reverseGeocode(coordinate)
            guard !Task.isCancelled, savedPlaceMapSelectionKind != nil,
                  savedPlaceMapCoordinate == coordinate else { return }
            savedPlaceMapAddress = address
        }
    }

    func confirmSavedPlaceMapSelection() {
        guard let kind = savedPlaceMapSelectionKind, let coordinate = savedPlaceMapCoordinate else { return }
        let destination = Destination(name: kind.title, coordinate: coordinate, address: savedPlaceMapAddress)
        let saved = kind == .favorite
            ? addFavoriteWithFeedback(destination, failureToast: false)
            : placeStore.add(destination, kind: kind)
        guard saved else { return }
        savedPlaceMapGeocodingTask?.cancel()
        savedPlaceMapSelectionKind = nil
    }

    func saveMapSelectedPlace(_ destination: Destination, as kind: PlaceKind) {
        let saved = Destination(name: kind.title, coordinate: destination.coordinate,
                                address: destination.address, poi: destination.poi)
        let didSave = kind == .favorite
            ? addFavoriteWithFeedback(saved, failureToast: false)
            : placeStore.add(saved, kind: kind)
        guard didSave else { return }
        savedPlaceMapGeocodingTask?.cancel()
        savedPlaceMapSelectionKind = nil
    }

    func beginRouteOriginMapSelection() {
        appRouter.dismiss(.originPicker)
        selectingRouteOriginOnMap = true
        navigationStore.state.routeOriginMapSelectionActive = true
        let coordinate = navigationStore.state.searchMapCenter ?? navigationStore.state.location?.coordinate
            ?? navigationStore.state.destination?.coordinate
        pickedRouteOriginCoordinate = coordinate
        pickedRouteOriginAddress = nil
        if let coordinate {
            navigationStore.focusMap(on: coordinate, zoom: 15.5)
            updatePickedRouteOrigin(coordinate)
        }
    }

    func updatePickedRouteOrigin(_ coordinate: Coordinate) {
        pickedRouteOriginCoordinate = coordinate
        pickedRouteOriginAddress = nil
        routeOriginGeocodingTask?.cancel()
        routeOriginGeocodingTask = Task {
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled,
                  selectingRouteOriginOnMap,
                  pickedRouteOriginCoordinate == coordinate else { return }
            let address = await GUGiKAddressProvider().reverseGeocode(coordinate)
            guard !Task.isCancelled,
                  selectingRouteOriginOnMap,
                  pickedRouteOriginCoordinate == coordinate else { return }
            pickedRouteOriginAddress = address
        }
    }

    func confirmRouteOriginMapSelection() {
        guard let coordinate = pickedRouteOriginCoordinate else { return }
        let address = pickedRouteOriginAddress
        let name = address?.components(separatedBy: ",").first ?? "Wybrany punkt"
        let destination = Destination(name: name, coordinate: coordinate, address: address)
        placeStore.recordSearch(destination)
        selectingRouteOriginOnMap = false
        navigationStore.state.routeOriginMapSelectionActive = false
        routeOriginGeocodingTask?.cancel()
        Task { await navigationStore.setRouteOrigin(RoutePoint(destination, source: .mapSelection)) }
    }

    func applyRouteOrigin(_ destination: Destination, source: RoutePointSource) {
        appRouter.dismiss(.originPicker)
        appRouter.dismiss(.search)
        selectingRouteOriginInSearch = false
        selectingRouteOriginOnMap = false
        navigationStore.state.routeOriginMapSelectionActive = false
        routeOriginGeocodingTask?.cancel()
        if source == .search || source == .mapSelection || source == .poi {
            placeStore.recordSearch(destination)
        }
        Task { await navigationStore.setRouteOrigin(RoutePoint(destination, source: source)) }
    }

    func swapRouteEndpoints() {
        Task { await navigationStore.swapRoutePoints() }
    }
}
