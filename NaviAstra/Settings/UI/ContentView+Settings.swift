import SwiftUI
import AVFoundation

extension ContentView {
    var trafficDetailsSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
#if os(iOS)
                    routeCongestionDetailsCard
#endif
                    trafficCard
                }
                .padding(18)
            }
                .astraSheet()
                .navigationTitle("Ruch na żywo")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Zamknij", systemImage: "xmark") { appRouter.dismiss(.trafficDetails) }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    var settingsSheet: some View {
        NavigationStack {
            settingsForm
                .navigationTitle("Ustawienia")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Zamknij", systemImage: "xmark") { appRouter.dismiss(.settings) }
                    }
                }
        }
        #if os(iOS)
        .presentationSizing(.form)
        .presentationDragIndicator(.visible)
        #endif
        // Load once for the sheet, so returning from a category preserves route edits.
        .onAppear { routePlanningStore.loadPreferences(from: navigationStore) }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 560, minHeight: 560, idealHeight: 680)
        #endif
    }

    private var settingsForm: some View {
        #if os(iOS)
        IOSSettingsIndex(summary: settingsSummary, destination: settingsDestination)
        #else
        Form {
            Section("Nawigacja") {
                settingsCategory("Personalizacja tras", subtitle: "Twoje trasy, skróty i preferowane drogi",
                                 icon: "point.3.connected.trianglepath.dotted") {
                    DrivingPersonalizationView(endpoint: URL(string: serverAddress))
                }
                NavigationLink("Zasięg, ślady GPS i obszary omijane") {
                    ValhallaToolsView(endpoint: URL(string: serverAddress),
                        origin: navigationStore.state.location?.coordinate,
                        navigation: navigationStore, trips: placeStore.trips)
                }
                settingsCategory("Paliwo i koszty jazdy", subtitle: energyStore.selectedVehicle?.name ?? "Pojazdy, tankowania i ładowania",
                                 icon: "fuelpump.fill") {
                    EnergyDashboard(store: energyStore, places: placeStore, coordinate: navigationStore.state.location?.coordinate)
                }
                settingsCategory("Historia przejazdów", subtitle: "Wszystkie przejazdy, ślady GPS i oceny prowadzenia",
                                 icon: "clock.arrow.circlepath") {
                    settingsTripHistoryPage
                }
                settingsCategory("Trasy i pojazd", subtitle: defaultTransportTitle,
                                 icon: "point.topleft.down.curvedto.point.bottomright.up") {
                    settingsRoutePage
                }
                settingsCategory("Twój znacznik",
                                 subtitle: mapStore.transportPositionIconsEnabled ? "Modele i kolory" : "Klasyczna strzałka",
                                 icon: "location.north.circle") {
                    NavigationMarkerSettingsView(store: mapStore)
                }
                settingsCategory("Głos i ostrzeżenia",
                                 subtitle: navigationStore.state.voiceEnabled
                                    ? "Głos włączony · \(navigationStore.state.voicePreferences.verbosity.title)"
                                    : "Komunikaty głosowe wyłączone",
                                 icon: "speaker.wave.2.fill") {
                    settingsGuidancePage
                }
            }
            Section("Mapa") {
                settingsCategory("Wygląd i zawartość mapy",
                                 subtitle: "\((MapAppearance(rawValue: mapStore.mapAppearance) ?? .auto).title) · \((MapDimension(rawValue: mapStore.mapDimension) ?? .flat).title)",
                                 icon: "map.fill") {
                    settingsMapPage
                }
                #if os(iOS)
                settingsCategory("Mapy offline", subtitle: "Pobieranie i zarządzanie obszarami",
                                 icon: "arrow.down.circle.fill") {
                    OfflineMapsView(location: navigationStore.state.location?.coordinate,
                                    destination: navigationStore.state.destination,
                                    savedPlaces: placeStore.places,
                                    route: navigationStore.state.route?.coordinates ?? [])
                }
                #endif
            }
            Section("Usługi nawigacyjne") {
                settingsCategory("Ruch drogowy",
                                 subtitle: TrafficCredential.read() != nil ? "TomTom, GDDKiA i zgłoszenia" : "GDDKiA i zgłoszenia · bez pomiaru TomTom",
                                 icon: "car.side.fill") {
                    settingsPage("Ruch drogowy") { settingsTrafficSection }
                }
                settingsCategory("Komunikacja publiczna", subtitle: "Transitous i MPK Łódź",
                                 icon: "tram.fill") {
                    settingsPage("Komunikacja publiczna") { settingsTransitSection }
                }
            }
            Section("Aplikacja") {
                settingsCategory("Zaawansowane", subtitle: "Serwer wyznaczania tras",
                                 icon: "slider.horizontal.3") {
                    settingsPage("Zaawansowane") { settingsValhallaSection }
                }
                settingsCategory("Dane i prywatność", subtitle: "Internet i lokalna historia podróży",
                                 icon: "info.circle.fill") {
                    settingsPage("Dane i prywatność") {
                        Section("Dostępność i dane") { settingsDisclaimer }
                        #if os(iOS)
                        Section("Źródła mapy i licencje") {
                            SatelliteMapCredits()
                            Link("OpenFreeMap · mapa bazowa", destination: URL(string: "https://openfreemap.org")!)
                            Link("OpenStreetMap · autorzy i licencja ODbL", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                            Link("InPost · wyszukiwanie punktów po numerze", destination: URL(string: "https://inpost.pl/znajdz-paczkomat")!)
                            Link("MapLibre · silnik mapy", destination: URL(string: "https://maplibre.org")!)
                            if MapTilerEnvironmentStyle.configuredURL != nil {
                                Link("MapTiler · szczegóły otoczenia", destination: URL(string: "https://www.maptiler.com/copyright/")!)
                                Text("Otoczenie pochodzi z MapTiler Planet v4. Szczegóły pojawiają się wraz ze zbliżeniem i zależą od danych w danym miejscu. Symbole przejść nie określają rodzaju oznakowania ani pierwszeństwa.")
                                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                            }
                        }
                        #endif
                        settingsShopLogoCredits
                        Section("Ikonografia nawigacji") {
                            Link("Mapbox Directions Icons · CC0 1.0",
                                 destination: URL(string: "https://github.com/mapbox/directions-icons")!)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        #endif
    }

    #if os(iOS)
    private func settingsSummary(_ category: IOSSettingsCategory) -> String {
        switch category {
        case .routes: defaultTransportTitle
        case .guidance: navigationStore.state.voiceEnabled
            ? "Głos włączony · \(navigationStore.state.voicePreferences.verbosity.title)"
            : "Komunikaty głosowe wyłączone"
        case .personalization: "Twoje trasy, skróty i preferowane drogi"
        case .marker: mapStore.transportPositionIconsEnabled ? "Modele i kolory" : "Klasyczna strzałka"
        case .energy: energyStore.selectedVehicle?.name ?? "Pojazdy, tankowania i ładowania"
        case .history: "Przejazdy i oceny prowadzenia"
        case .map: "\((MapAppearance(rawValue: mapStore.mapAppearance) ?? .auto).title) · \((MapDimension(rawValue: mapStore.mapDimension) ?? .flat).title)"
        case .offline: "Pobieranie map do użycia bez internetu"
        case .traffic: "Korki i utrudnienia w pobliżu"
        case .transit: "Połączenia, przystanki i odjazdy"
        case .advanced: "Zasięg podróży i obszary omijane"
        case .privacy: "Lokalna historia, źródła danych i licencje"
        }
    }

    @ViewBuilder
    private func settingsDestination(_ category: IOSSettingsCategory) -> some View {
        switch category {
        case .routes: settingsRoutePage
        case .guidance: settingsGuidancePage
        case .personalization: DrivingPersonalizationView(endpoint: URL(string: serverAddress))
        case .marker: NavigationMarkerSettingsView(store: mapStore)
        case .energy:
            EnergyDashboard(store: energyStore, places: placeStore,
                            coordinate: navigationStore.state.location?.coordinate)
        case .history: settingsTripHistoryPage
        case .map: settingsMapPage
        case .offline:
            OfflineMapsView(location: navigationStore.state.location?.coordinate,
                            destination: navigationStore.state.destination,
                            savedPlaces: placeStore.places,
                            route: navigationStore.state.route?.coordinates ?? [])
        case .traffic: settingsPage("Ruch drogowy") { settingsTrafficSection }
        case .transit: settingsPage("Komunikacja publiczna") { settingsTransitSection }
        case .advanced:
            settingsPage("Narzędzia tras") {
                AstraFormSection("Planowanie", symbol: "point.topleft.down.to.point.bottomright.curvepath") {
                    NavigationLink("Zasięg i obszary omijane") {
                        ValhallaToolsView(endpoint: URL(string: serverAddress),
                            origin: navigationStore.state.location?.coordinate,
                            navigation: navigationStore, trips: placeStore.trips)
                    }
                }
                settingsValhallaSection
            }
        case .privacy:
            settingsPage("Dane i prywatność") {
                AstraFormSection("Dostępność i dane", symbol: "lock.shield") { settingsDisclaimer }
                AstraFormSection("Źródła mapy i licencje", symbol: "doc.text") {
                    SatelliteMapCredits()
                    Link("OpenFreeMap · mapa bazowa", destination: URL(string: "https://openfreemap.org")!)
                    Link("OpenStreetMap · autorzy i licencja ODbL", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                    Link("InPost · wyszukiwanie punktów po numerze", destination: URL(string: "https://inpost.pl/znajdz-paczkomat")!)
                    Link("MapLibre · silnik mapy", destination: URL(string: "https://maplibre.org")!)
                    if MapTilerEnvironmentStyle.configuredURL != nil {
                        Link("MapTiler · szczegóły otoczenia", destination: URL(string: "https://www.maptiler.com/copyright/")!)
                        Text("Symbole przejść nie określają pierwszeństwa.")
                            .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                    }
                }
                settingsShopLogoCredits
                AstraFormSection("Ikonografia nawigacji", symbol: "arrow.triangle.turn.up.right.diamond") {
                    Link("Mapbox Directions Icons · CC0 1.0", destination: URL(string: "https://github.com/mapbox/directions-icons")!)
                }
            }
        }
    }
    #endif

    private var settingsTripHistoryPage: some View {
        RouteHistoryView(store: placeStore, onPlanTrip: { trip in
            appRouter.dismiss(.settings)
            replayTrip(trip)
        }, onSearch: { destination in
            appRouter.dismiss(.settings)
            Task { await navigationStore.previewNewTrip(destination) }
        }, onFavorite: { destination in
            addFavoriteWithFeedback(destination)
        }, onClose: {
            appRouter.dismiss(.settings)
        }, energyStore: energyStore, embeddedInNavigation: true)
        .overlay(alignment: .top) {
            FavoriteFeedbackOverlay(feedback: $favoriteFeedback)
                .padding(.top, 48)
        }
    }

    private var defaultTransportTitle: String {
        (TransportMode(rawValue: defaultTransportMode) ?? .car).title
    }

    private func settingsCategory<Destination: View>(
        _ title: String, subtitle: String, icon: String,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination()) {
            AstraRow(title, subtitle: subtitle, symbol: icon) { EmptyView() }
                .padding(.vertical, 4)
        }
    }

    private func settingsPage<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        Form { content() }
            .environment(\.locale, PolishRegionalFormat.locale)
            .formStyle(.grouped)
            .astraScreen()
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }

    private var settingsMapPage: some View {
        settingsPage("Mapa") {
            settingsAppearanceSection
            settingsMapTypeSection
            settingsCameraSection
            settingsWeatherSection
            settingsMapDetailsSection
            AstraFormSection("Miejsca i punkty drogowe", symbol: "mappin.and.ellipse") {
                settingsCategory("Kategorie miejsc",
                                 subtitle: mapStore.mapPOIVisible ? "Parkingi, paliwo, restauracje i inne miejsca" : "Miejsca na mapie są ukryte",
                                 icon: "mappin.and.ellipse") {
                    settingsPage("Kategorie miejsc") { settingsPOISection }
                }
                settingsCategory("Punkty drogowe", subtitle: "Fotoradary, kamery i sygnalizacja",
                                 icon: "camera.fill") {
                    settingsPage("Punkty drogowe") { settingsSafetyPOISection }
                }
            }
        }
    }

    private var settingsGuidancePage: some View {
        settingsPage("Głos i ostrzeżenia") {
            settingsVoiceSection
            #if os(iOS)
            VoiceAssistantSettings(assistant: voiceAssistant)
            #endif
            settingsGuidanceSection
        }
    }

    private var settingsRoutePage: some View {
        settingsPage("Trasy i pojazd") {
            settingsDefaultRouteSection
            settingsRoutingSection
            settingsElectricVehicleSection
            if routePlanningStore.draftPreferences.evPlanningEnabled {
                AstraFormSection("Złącza ładowania", symbol: "ev.plug.dc.ccs2",
                                 footer: "Zaznaczone złącza filtrują stacje. Pusty wybór dopuszcza wszystkie znane typy.") {
                    evConnectorToggle("ccs", title: "CCS")
                    evConnectorToggle("type2", title: "Type 2")
                    evConnectorToggle("chademo", title: "CHAdeMO")
                }
            }
            AstraFormSection {
                Text("Zmiany zapisują się automatycznie i będą użyte przy kolejnym wyznaczeniu lub przeliczeniu trasy.")
                    .font(.footnote)
                    .foregroundStyle(Color.naviTextSecondary)
            }
        }
    }

    private var settingsMapTypeSection: some View {
        AstraFormSection("Rodzaj mapy", symbol: "map") {
            Picker("Mapa bazowa", selection: supportedBaseMap) {
                ForEach(BaseMap.allCases) { value in
                    Text(value.title).tag(value.rawValue)
                        .disabled(!mapCapabilities.supports(value))
                }
            }
            if !mapCapabilities.supportsSatellite {
                unavailableReason("Mapa satelitarna", reason: "Niedostępna.")
            }
            #if os(iOS)
            if mapStore.mapBase == BaseMap.satellite.rawValue {
                Text("Zdjęcia satelitarne wymagają internetu i nie są pobierane do map offline.")
                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
            }
            #endif
            if !mapCapabilities.supportsTerrain {
                unavailableReason("Mapa terenowa", reason: "Niedostępna.")
            }
        }
    }

    private var settingsAppearanceSection: some View {
        AstraFormSection("Wygląd", symbol: "circle.lefthalf.filled") {
            Picker("Wygląd", selection: $mapStore.mapAppearance) {
                ForEach(MapAppearance.allCases) { value in Text(value.title).tag(value.rawValue) }
            }
            .disabled(!mapCapabilities.supportsApplicationDarkMode)
            if !mapCapabilities.supportsMapDarkStyle {
                Text("Wybrana mapa nie ma wariantu nocnego.")
                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
            }
        }
    }

    private var settingsCameraSection: some View {
        AstraFormSection("Perspektywa i budynki", symbol: "view.3d") {
            Picker("Kamera", selection: $mapStore.mapDimension) {
                ForEach(MapDimension.allCases) { value in Text(value.title).tag(value.rawValue) }
            }
            .pickerStyle(.segmented)
            .disabled(!mapCapabilities.supports3DCamera)
            if mapCapabilities.supports3DBuildings {
                Toggle("Budynki 3D", isOn: $mapStore.mapBuildingsVisible)
            } else {
                unavailableToggle("Budynki 3D", reason: "Niedostępne dla wybranej mapy.")
            }
        }
    }

    private var settingsMapDetailsSection: some View {
        AstraFormSection("Szczegóły mapy", symbol: "square.3.layers.3d") {
            if mapCapabilities.supportsTrafficOverlay {
                Toggle("Ruch drogowy", isOn: $mapStore.mapTrafficVisible)
            } else {
                unavailableToggle("Ruch drogowy", reason: "Niedostępny dla wybranej mapy.")
            }
            if mapCapabilities.supportsPOIToggle {
                Toggle("Miejsca na mapie", isOn: $mapStore.mapPOIVisible)
            } else {
                unavailableToggle("Miejsca na mapie", reason: "Wybrana mapa nie pozwala ukrywać miejsc.")
            }
            if mapCapabilities.supportsTransitOverlay {
                Toggle("Wyróżnij kolej i tramwaje", isOn: $mapStore.mapTransitVisible)
            } else {
                unavailableToggle("Transport publiczny", reason: "Niedostępny dla wybranej mapy.")
            }
            if mapCapabilities.supportsCyclingOverlay {
                Toggle("Ścieżki rowerowe", isOn: $mapStore.mapCyclingVisible)
            } else {
                unavailableToggle("Ścieżki rowerowe", reason: "Niedostępne dla wybranej mapy.")
            }
        }
    }

    private var settingsPOISection: some View {
        Group {
            AstraFormSection("Wygląd sklepów", symbol: "cart",
                             footer: "Pokazuj loga zamiast ikon sklepów po zbliżeniu mapy.") {
                Toggle("Loga sklepów", isOn: $mapStore.shopLogosEnabled)
            }
            AstraFormSection("Kategorie miejsc na mapie", symbol: "mappin.circle",
                             footer: mapStore.mapPOIVisible ? "Podczas nawigacji widoczne są wybrane miejsca przydatne w podróży."
                : "Kategorie są nieaktywne, ponieważ miejsca na mapie są ukryte. Włącz je w sekcji Szczegóły mapy.") {
                ForEach(MapPOICategory.allCases) { category in
                    Toggle(category.title, isOn: Binding(
                        get: { mapStore.mapPOICategories & category.mask != 0 },
                        set: { enabled in
                            if enabled { mapStore.mapPOICategories |= category.mask }
                            else { mapStore.mapPOICategories &= ~category.mask }
                        }))
                }
                .disabled(!mapStore.mapPOIVisible)
            }
        }
    }

    private var settingsShopLogoCredits: some View {
        AstraFormSection("Logotypy sklepów", symbol: "building.2") {
            Text("Dane sklepów: OpenStreetMap. Logotypy: Wikidata i Wikimedia Commons. Znaki towarowe należą do ich właścicieli.")
                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
            Link("OpenStreetMap · źródło danych", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
            Link("Wikimedia Commons", destination: URL(string: "https://commons.wikimedia.org")!)
            if ShopPOILogoStore.shared.credits.isEmpty {
                Text("Informacje o autorach i licencjach pojawią się po pobraniu logotypów.")
                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
            }
            ForEach(ShopPOILogoStore.shared.credits) { credit in
                VStack(alignment: .leading, spacing: 4) {
                    Link(credit.name, destination: credit.sourcePageURL)
                    Text(credit.attribution).font(.footnote).foregroundStyle(Color.naviTextSecondary)
                    if let licenseURL = credit.licenseURL {
                        Link(credit.licenseName ?? "Licencja", destination: licenseURL).font(.footnote)
                    } else if let license = credit.licenseName {
                        Text(license).font(.footnote).foregroundStyle(Color.naviTextSecondary)
                    }
                }
            }
        }
    }

    private var settingsSafetyPOISection: some View {
        Group {
            AstraFormSection("Szczegóły drogowe", symbol: "light.beacon.max",
                             footer: "Szczegóły zobaczysz po zbliżeniu mapy. Podczas jazdy wyświetlamy ostrzeżenia dotyczące Twojej trasy.") {
                Toggle("Znaki drogowe", isOn: $mapStore.mapRoadSignsVisible)
                settingsSafetyCategoryToggles
            }
            AstraFormSection("Dane drogowe", symbol: "info.circle") {
                #if !os(iOS)
                roadPOIStatusLabel
                #endif
                DisclosureGroup("Źródła i ograniczenia danych") {
                    settingsRoadDataDescription
                }
                Link("CANARD / GITD · źródło i licencja CC BY 4.0", destination: CANARDRoadDataProvider.mapURL)
                    .font(.footnote)
            }
        }
    }

    private var settingsSafetyCategoryToggles: some View {
        ForEach(MapSafetyPOICategory.allCases.filter { $0 != .trafficSigns }) { category in
            Toggle(category.title, isOn: Binding(
                get: { mapStore.mapSafetyPOICategories & category.mask != 0 },
                set: { enabled in
                    if enabled { mapStore.mapSafetyPOICategories |= category.mask }
                    else { mapStore.mapSafetyPOICategories &= ~category.mask }
                }))
        }
    }

    private var settingsRoadDataDescription: some View {
        Text("Dane: OpenStreetMap i CANARD / GITD. Mapa ma charakter pomocniczy — stosuj się do znaków na drodze. Symbole sygnalizacji wskazują miejsce świateł, nie ich aktualny kolor.")
            .font(.footnote)
            .foregroundStyle(Color.naviTextSecondary)
    }

    @ViewBuilder
    var roadPOIStatusLabel: some View {
        switch mapStore.roadPOIStatus {
        case .disabled:
            EmptyView()
        case .zoomIn:
            Label("Zbliż mapę, aby pobrać te punkty", systemImage: "plus.magnifyingglass")
                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
        case .loading:
            Label("Pobieranie punktów drogowych…", systemImage: "arrow.triangle.2.circlepath")
                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
        case .loaded(count: 0):
            Label("Brak oznaczonych punktów w tym widoku", systemImage: "info.circle")
                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
        case .loaded(let count):
            Label("Źródła drogowe · \(count) punktów", systemImage: "mappin.and.ellipse")
                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
        case .partial(let count, let message):
            Label("\(count) punktów · \(message)", systemImage: "exclamationmark.triangle")
                .font(.footnote).foregroundStyle(Color.astraWarning)
        case .unavailable:
            Label("Dane punktów drogowych są niedostępne", systemImage: "exclamationmark.triangle")
                .font(.footnote).foregroundStyle(Color.astraWarning)
        }
    }

    private var settingsGuidanceSection: some View {
        AstraFormSection("Ostrzeżenia o prędkości", symbol: "gauge.with.dots.needle.67percent",
                         footer: "Ostrzeżenie widać przy prędkości, a po kilku sekundach jazdy ponad 10 km/h za szybko usłyszysz też krótkie przypomnienie. Limity mają charakter informacyjny. Zawsze stosuj się do znaków drogowych.") {
            Toggle("Ostrzegaj o przekroczeniu limitu", isOn: $speedWarningsEnabled)
        }
    }

    private var settingsVoiceSection: some View {
        AstraFormSection("Komunikaty głosowe", symbol: "speaker.wave.2.fill") {
            Toggle("Komunikaty głosowe", isOn: voiceEnabledBinding)
            Picker("Szczegółowość komunikatów", selection: voiceVerbosityBinding) {
                ForEach(VoiceVerbosity.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            Text(navigationStore.state.voicePreferences.verbosity.detail)
                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
            VoiceSettingsPicker(selection: voiceIdentifierBinding)
            VoiceSettingsSlider(
                title: "Tempo mowy",
                value: voiceRateBinding,
                range: 0.38...0.62,
                percentageMultiplier: 200
            )
            VoiceSettingsSlider(
                title: "Głośność komunikatów",
                value: voiceVolumeBinding,
                range: 0...1,
                percentageMultiplier: 100
            )
        }
    }

    private var settingsRoutingSection: some View {
        AstraFormSection("Preferencje dróg", symbol: "road.lanes",
                         footer: "Trasa może uwzględniać te drogi, gdy nie ma rozsądnej alternatywy.") {
            Toggle("Unikaj dróg płatnych", isOn: routePreferenceBinding(\.avoidTolls))
            Toggle("Unikaj autostrad", isOn: routePreferenceBinding(\.avoidHighways))
            Toggle("Unikaj promów", isOn: routePreferenceBinding(\.avoidFerries))
            Toggle("Unikaj dróg gruntowych", isOn: routePreferenceBinding(\.avoidUnpaved))
        }
    }

    private var settingsElectricVehicleSection: some View {
        AstraFormSection("Pojazd elektryczny", symbol: "bolt.car.fill",
                         footer: routePlanningStore.draftPreferences.evPlanningEnabled
            ? "Czas ładowania jest szacunkowy. Zajętość ładowarek nie jest sprawdzana na żywo." : nil) {
            Toggle("Uwzględnij zasięg EV", isOn: routePreferenceBinding(\.evPlanningEnabled))
            if routePlanningStore.draftPreferences.evPlanningEnabled {
                TextField("Zasięg przy pełnej baterii (km)", value: routePreferenceBinding(\.evRangeKilometers),
                          format: .number.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale))
                Stepper("Poziom baterii: \(routePlanningStore.draftPreferences.evBatteryPercent)%",
                        value: routePreferenceBinding(\.evBatteryPercent), in: 1...100, step: 5)
                TextField("Zużycie (kWh/100 km)", value: routePreferenceBinding(\.evConsumptionKWhPer100Km),
                          format: .number.precision(.fractionLength(1)).locale(PolishRegionalFormat.locale))
                TextField("Maks. moc ładowania auta (kW)", value: routePreferenceBinding(\.evMaximumChargingPowerKW),
                          format: .number.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale))
                LabeledContent("Dostępny zasięg",
                               value: "\(Int(routePlanningStore.draftPreferences.availableEVRangeKilometers.rounded())) km")
                EVBatteryStatusView(navigation: navigationStore,
                    enteredPercent: routePlanningStore.draftPreferences.evBatteryPercent)
            }
        }
    }

    private var settingsDefaultRouteSection: some View {
        AstraFormSection("Nowa trasa", symbol: "arrow.triangle.turn.up.right.diamond",
                         footer: "Ten środek transportu będzie wybierany przy rozpoczęciu nowej trasy. Możesz go zmienić w podglądzie trasy.") {
            Picker("Środek transportu", selection: $defaultTransportMode) {
                ForEach(TransportMode.allCases) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }
        }
    }

    private var settingsTrafficSection: some View {
        AstraFormSection("Ruch i zdarzenia drogowe", symbol: "car.2.fill") {
            NavigationLink {
                ScrollView { trafficCard.padding(18).astraReadableColumn() }
                    .astraScreen()
                    .navigationTitle("Ruch na żywo")
            } label: {
                AstraRow("Bieżące warunki", subtitle: "Korki i utrudnienia w okolicy", symbol: "car.side.fill",
                         tint: .astraWarning) { EmptyView() }
            }
            Text("Zgłoszenia zapisane lokalnie są widoczne tylko na tym urządzeniu.")
                .font(.footnote)
                .foregroundStyle(Color.naviTextSecondary)
        }
    }

    private var settingsValhallaSection: some View {
        AstraFormSection {
            DisclosureGroup("Własny serwer tras") {
                TextField("Adres serwera (https://…)", text: $serverAddress)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                Button("Zapisz serwer") {
                    guard let url = URL(string: serverAddress), url.scheme == "https", url.host != nil else {
                        navigationStore.state.errorMessage = "Podaj poprawny adres serwera zaczynający się od https://."
                        return
                    }
                    UserDefaults.standard.set(serverAddress, forKey: "routingServer")
                    navigationStore.updateRoutingEndpoint(url)
                    appRouter.dismiss(.settings)
                }
            }
        }
    }

    private var settingsTransitSection: some View {
        Group {
            AstraFormSection("Dostępność połączeń", symbol: "tram.fill") {
                Text("Pozycje pojazdów na żywo są dostępne dla MPK Łódź. W pozostałych regionach korzystamy z dostępnych rozkładów i odjazdów.")
                    .foregroundStyle(Color.naviTextSecondary)
            }
            #if !os(iOS)
            AstraFormSection("Kontakt dla usługi Transitous", symbol: "envelope",
                             footer: "Usługa wymaga adresu kontaktowego twórcy aplikacji.") {
                TextField("Publiczny e-mail lub URL projektu", text: $transitousContact)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
            }
            #else
            if TransitousClientConfiguration().userAgent == nil {
                AstraFormSection("Przywróć dostęp do połączeń", symbol: "arrow.counterclockwise") {
                    Text("Zapisana konfiguracja komunikacji publicznej jest nieprawidłowa.")
                        .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                    Button("Przywróć ustawienia domyślne") { transitousContact = "" }
                }
            }
            #endif
            AstraFormSection("Prywatność", symbol: "hand.raised.fill") {
                Text("Zapytania o połączenia i przystanki oraz widoczny obszar mapy są wysyłane do Transitous.")
                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
            }
            AstraFormSection("Źródła i zasady usług", symbol: "doc.text") {
                Link("Transitous · zasady API", destination: URL(string: "https://transitous.org/api/")!)
                Link("Transitous · źródła danych", destination: URL(string: "https://transitous.org/sources/")!)
                Link("MPK Łódź · otwarte dane", destination: transitStore.region.dataPortalURL)
                Link("MPK Łódź · rozkład jazdy", destination: transitStore.region.scheduleURL)
            }
        }
    }

    private var settingsDisclaimer: some View {
        #if os(iOS)
        let text = "Trasy offline wymagają pobranych danych drogowych. Wyszukiwanie i ruch na żywo wymagają internetu. Historia przejazdów i zapis drogi są przechowywane na urządzeniu."
        #else
        let text = "Mapa, wyszukiwanie, routing, limity i ruch na żywo wymagają internetu. TomTom może zmienić ETA i wybór spośród wariantów Valhalli; limity są informacyjne. Trasy i GPS są zapisywane tylko w lokalnej historii podróży. Tryb offline nie jest dostępny."
        #endif
        return Text(text).font(.footnote)
    }

    var routeSettingsSheet: some View {
        let mode = navigationStore.state.transportMode
        return NavigationStack {
            Form {
                AstraFormSection {
                    NavigationLink("Profile, dostępność i preferencje") {
                        ValhallaPreferencesView(navigation: navigationStore)
                    }
                    NavigationLink("Zasięg i obszary omijane") {
                        ValhallaToolsView(endpoint: URL(string: serverAddress),
                            origin: routeOriginPoint?.coordinate ?? navigationStore.state.location?.coordinate,
                            navigation: navigationStore, trips: placeStore.trips)
                    }
                }
                if supportsActiveTripRoadPreferences {
                    AstraFormSection("Preferencje trasy", symbol: "road.lanes") {
                        Toggle("Unikaj dróg płatnych", isOn: routePreferenceBinding(\.avoidTolls))
                        Toggle("Unikaj autostrad", isOn: routePreferenceBinding(\.avoidHighways))
                        Toggle("Unikaj promów", isOn: routePreferenceBinding(\.avoidFerries))
                        Toggle("Unikaj dróg gruntowych", isOn: routePreferenceBinding(\.avoidUnpaved))
                    }
                }

                if mode == .car {
                    AstraFormSection("Pojazd elektryczny", symbol: "bolt.car.fill") {
                        Toggle("Uwzględnij zasięg EV", isOn: routePreferenceBinding(\.evPlanningEnabled))
                        if routePlanningStore.draftPreferences.evPlanningEnabled {
                            TextField("Zasięg przy pełnej baterii (km)", value: routePreferenceBinding(\.evRangeKilometers),
                                      format: .number.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale))
                            Stepper("Poziom baterii: \(routePlanningStore.draftPreferences.evBatteryPercent)%",
                                    value: routePreferenceBinding(\.evBatteryPercent), in: 1...100, step: 5)
                            TextField("Zużycie (kWh/100 km)", value: routePreferenceBinding(\.evConsumptionKWhPer100Km),
                                      format: .number.precision(.fractionLength(1)).locale(PolishRegionalFormat.locale))
                            TextField("Maks. moc ładowania auta (kW)", value: routePreferenceBinding(\.evMaximumChargingPowerKW),
                                      format: .number.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale))
                            evConnectorToggle("ccs", title: "CCS")
                            evConnectorToggle("type2", title: "Type 2")
                            evConnectorToggle("chademo", title: "CHAdeMO")
                            EVBatteryStatusView(navigation: navigationStore,
                                enteredPercent: routePlanningStore.draftPreferences.evBatteryPercent)
                            Text("Sprawdź dostępność ładowarki przed przyjazdem. Aplikacja nie pokazuje zajętości na żywo.")
                                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                        }
                    }
                }

                AstraFormSection {
                    Text("Zmiany zapisują się automatycznie. W podglądzie przeliczają trasę, a podczas nawigacji zostaną użyte przy kolejnym przeliczeniu.")
                        .font(.footnote)
                        .foregroundStyle(Color.naviTextSecondary)
                }
            }
            .navigationTitle("Ustawienia trasy")
            .environment(\.locale, PolishRegionalFormat.locale)
            .onAppear { routePlanningStore.loadPreferences(from: navigationStore) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zamknij", systemImage: "xmark") { appRouter.dismiss(.routeSettings) }
                }
            }
            .astraSheet()
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func evConnectorToggle(_ connector: String, title: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { routePlanningStore.draftPreferences.evConnectorTypes.contains(connector) },
            set: { isEnabled in
                routePlanningStore.updatePreferences({ preferences in
                    if isEnabled { preferences.evConnectorTypes.insert(connector) }
                    else { preferences.evConnectorTypes.remove(connector) }
                }, to: navigationStore)
            }))
    }

    private func routePreferenceBinding<Value>(
        _ keyPath: WritableKeyPath<RoutingPreferences, Value>
    ) -> Binding<Value> {
        Binding(
            get: { routePlanningStore.draftPreferences[keyPath: keyPath] },
            set: { value in
                routePlanningStore.updatePreference(keyPath, value: value, to: navigationStore)
            })
    }

    private func unavailableReason(_ title: String, reason: String) -> some View {
        Text("\(title): \(reason)")
            .font(.footnote)
            .foregroundStyle(Color.naviTextSecondary)
    }

    private func unavailableToggle(_ title: String, reason: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(title, isOn: .constant(false))
                .disabled(true)
            Text(reason)
                .font(.footnote)
                .foregroundStyle(Color.naviTextSecondary)
        }
    }

    private var trafficCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            AstraSectionHeader("Ruch na żywo", symbol: "car.side.fill") {
                AstraIconButton("Odśwież ruch", symbol: "arrow.clockwise") {
                    navigationStore.refreshTraffic(force: true)
                }
            }

            trafficConditions

#if os(iOS)
            AstraActionButton("Zgłoś zdarzenie lub kontrolę", symbol: "plus.bubble.fill", kind: .secondary) {
                showsRoadReportEditor = true
            }
            .sheet(isPresented: $showsRoadReportEditor) {
                let location = navigationStore.state.location
                let reliable = location.map { $0.accuracy >= 0 && $0.accuracy <= 50 &&
                    (-5...60).contains(Date().timeIntervalSince($0.timestamp)) } == true
                RoadReportEditor(coordinate: reliable ? location?.coordinate : nil, locationTimestamp: location?.timestamp) {
                    navigationStore.refreshTraffic(force: true)
                }
            }
#endif
            AstraFootnote("Dane: TomTom i GDDKiA. Zgłoszenia użytkowników mogą być niepotwierdzone.")
        }
        .font(.subheadline)
        .astraCard()
    }

    @ViewBuilder
    private var trafficConditions: some View {
        switch navigationStore.state.trafficStatus {
        case .notConfigured:
            trafficMessage("Informacje o ruchu są teraz niedostępne.", symbol: "wifi.slash")
        case .updating:
            AstraLoadingRow(title: "Pobieranie danych o ruchu…")
        case .unavailable:
            trafficMessage("Nie udało się odświeżyć informacji o ruchu.", symbol: "wifi.slash")
        case .available:
            if let flow = navigationStore.state.traffic?.flow {
                if flow.roadClosure {
                    AstraNotice("Zgłoszone zamknięcie pobliskiego odcinka", symbol: "exclamationmark.triangle.fill",
                                tint: .astraDanger)
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        AstraMetric(value: "\(flow.currentSpeedKph) km/h", caption: "Prędkość teraz")
                        AstraMetric(value: "\(flow.freeFlowSpeedKph) km/h", caption: "Ruch swobodny")
                    }
                }
            } else {
                trafficMessage("Brak aktualnego pomiaru ruchu w pobliżu.", symbol: "gauge.with.dots.needle.33percent")
            }

            if let incidents = navigationStore.state.traffic?.incidents {
                if navigationStore.state.traffic?.incidentDataAvailable == true {
                    Text(incidents.isEmpty
                         ? "W dostępnych danych nie znaleziono zgłoszeń dla tego obszaru."
                         : "Utrudnienia w pobliżu: \(incidents.count)")
                        .font(incidents.isEmpty ? .subheadline : .headline)
                        .foregroundStyle(Color.naviTextPrimary)
                } else {
                    trafficMessage("Brak aktualnych danych o zdarzeniach dla tego obszaru.", symbol: "info.circle")
                }
                ForEach(incidents.prefix(2)) { incident in
                    AstraRow(incident.description,
                             subtitle: incident.sources.map(\.title).joined(separator: ", "),
                             symbol: "exclamationmark.triangle.fill", tint: .astraWarning) { EmptyView() }
                }
            }

            #if !os(iOS)
            if let partialError = navigationStore.state.traffic?.partialError {
                Text(partialError)
                    .foregroundStyle(Color.naviTextSecondary)
            }
            #endif

            if let updatedAt = navigationStore.state.traffic?.updatedAt {
                AstraFootnote("Aktualizacja: \(PolishRegionalFormat.time(updatedAt))")
            }
        }
    }

    private func trafficMessage(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .foregroundStyle(Color.naviTextSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

}

private struct VoiceSettingsPicker: View {
    @Binding var selection: String
    @Environment(\.scenePhase) private var scenePhase
    @State private var voices: [AVSpeechSynthesisVoice] = []

    private var polishVoices: [AVSpeechSynthesisVoice] {
        voices.filter { $0.language.hasPrefix("pl-") || $0.language == "pl" }
    }

    private var otherVoices: [AVSpeechSynthesisVoice] {
        voices.filter { !$0.language.hasPrefix("pl-") && $0.language != "pl" }
    }

    var body: some View {
        Picker("Głos nawigacji", selection: $selection) {
            Text("Automatyczny (polski)").tag("")
            if !selection.isEmpty && !voices.contains(where: { $0.identifier == selection }) {
                Text("Wybrany głos niedostępny (używany polski)").tag(selection)
            }
            Section("Polskie") {
                ForEach(polishVoices, id: \.identifier) { voice in
                    Text(label(for: voice)).tag(voice.identifier)
                }
            }
            Section("Pozostałe języki") {
                ForEach(otherVoices, id: \.identifier) { voice in
                    Text(label(for: voice)).tag(voice.identifier)
                }
            }
        }
        .onAppear(perform: refreshVoices)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshVoices() }
        }
        Text("Komunikaty są po polsku. Głosy innych języków mogą czytać je z obcym akcentem. Lista zawiera głosy udostępnione przez system na tym urządzeniu.")
            .font(.footnote).foregroundStyle(Color.naviTextSecondary)
        if polishVoices.isEmpty {
            Text("System nie udostępnia polskiego głosu. Wybierz dostępny głos lub pobierz polski głos w ustawieniach dostępności urządzenia.")
                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
        }
        Text("Dodatkowe głosy i warianty jakości pobierzesz w ustawieniach dostępności urządzenia. Po powrocie do aplikacji lista odświeży się automatycznie.")
            .font(.footnote).foregroundStyle(Color.naviTextSecondary)
    }

    private func refreshVoices() {
        voices = AVSpeechSynthesisVoice.speechVoices().sorted {
            let first = label(for: $0)
            let second = label(for: $1)
            if first == second { return $0.identifier < $1.identifier }
            return first.localizedStandardCompare(second) == .orderedAscending
        }
    }

    private func label(for voice: AVSpeechSynthesisVoice) -> String {
        let language = Locale(identifier: "pl_PL").localizedString(forIdentifier: voice.language) ?? voice.language
        let quality: String
        switch voice.quality {
        case .enhanced: quality = "ulepszony"
        case .premium: quality = "premium"
        default: quality = "standardowy"
        }
        return "\(voice.name) · \(language) · \(quality)"
    }
}

// Keep drag updates inside the row; persist the preference when editing ends.
private struct VoiceSettingsSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let percentageMultiplier: Double
    @State private var draftValue: Double
    @State private var isEditing = false

    init(title: String, value: Binding<Double>, range: ClosedRange<Double>,
         percentageMultiplier: Double) {
        self.title = title
        self._value = value
        self.range = range
        self.percentageMultiplier = percentageMultiplier
        self._draftValue = State(initialValue: value.wrappedValue)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.body.weight(.medium))
                Spacer()
                Text(String(format: "%.0f%%", draftValue * percentageMultiplier))
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                    .monospacedDigit()
            }
            .accessibilityHidden(true)
            Slider(value: $draftValue, in: range) { editing in
                isEditing = editing
                if !editing { value = draftValue }
            }
            .accessibilityLabel(title)
            .accessibilityValue(String(format: "%.0f%%", draftValue * percentageMultiplier))
        }
        .padding(.vertical, 4)
        .onChange(of: value) { _, newValue in
            guard !isEditing else { return }
            draftValue = newValue
        }
        .onDisappear {
            if isEditing {
                value = draftValue
                isEditing = false
            }
        }
    }
}
