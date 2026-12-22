import SwiftUI
import MapKit
import OSLog

struct ValhallaToolsView: View {
    let endpoint: URL?
    let origin: Coordinate?
    let navigation: NavigationStore
    let trips: [TripRecord]
    @State private var selectedPoint: Coordinate?
    @State private var height: Double?
    @State private var heightLoaded = false
    @State private var status: ValhallaServerStatus?
    @State private var error: String?
    @State private var busy = false
    @State private var task: Task<Void, Never>?

    private var point: Coordinate? { selectedPoint ?? origin }

    var body: some View {
        Form {
            AstraFormSection("Punkt na mapie", symbol: "mappin.and.ellipse") {
                ValhallaPointMap(origin: point) { selectedPoint = $0; height = nil; heightLoaded = false }
                    .frame(height: 280)
                    .listRowInsets(EdgeInsets())
                if let point {
#if !os(iOS)
                    Text("\(point.latitude.formatted(.number.precision(.fractionLength(5)).locale(PolishRegionalFormat.locale))), \(point.longitude.formatted(.number.precision(.fractionLength(5)).locale(PolishRegionalFormat.locale)))")
                        .font(.caption.monospacedDigit())
#endif
                    Button("Pobierz wysokość punktu", systemImage: "mountain.2") { loadHeight(point) }
                        .disabled(busy)
                } else { AstraFootnote("Wskaż punkt na mapie lub poczekaj na lokalizację GPS.") }
                if heightLoaded {
                    if let height {
                        AstraMetric(value: "\(Int(height.rounded())) m n.p.m.", caption: "Wysokość terenu", symbol: "mountain.2.fill")
                    } else {
                        AstraFootnote("Brak danych wysokości dla tego punktu.")
                    }
                }
            }
#if !os(iOS)
            Section("Diagnostyka decyzji") {
                NavigationLink("Ranking, jakość danych i benchmarki") {
                    RoutingDiagnosticsView(navigation: navigation, trips: trips)
                }
            }
#endif
            if let endpoint {
                AstraFormSection("Analiza i planowanie", symbol: "point.topleft.down.to.point.bottomright.curvepath") {
                    NavigationLink {
                        ValhallaReachabilityView(endpoint: endpoint, origin: point, navigation: navigation)
                    } label: {
                        AstraRow("Zasięg czasu lub odległości", symbol: "circle.dashed") { EmptyView() }
                    }
                    NavigationLink {
                        ValhallaAvoidAreasView(navigation: navigation, origin: point)
                    } label: {
                        AstraRow("Obszary omijane", symbol: "nosign", tint: .astraDanger) { EmptyView() }
                    }
                    NavigationLink {
                        ValhallaTraceView(endpoint: endpoint, preferences: navigation.state.routingPreferences, trips: trips)
                    } label: {
                        AstraRow("Dopasuj ślad GPS lub GPX do dróg", symbol: "waveform.path", tint: .astraInfo) { EmptyView() }
                    }
                    NavigationLink {
                        ValhallaPreferencesView(navigation: navigation)
                    } label: {
                        AstraRow("Profile i preferencje tras", symbol: "slider.horizontal.3") { EmptyView() }
                    }
                }
            }
#if !os(iOS)
            Section("Możliwości serwera") {
                Button("Sprawdź serwer", systemImage: "network") { loadStatus() }.disabled(busy || endpoint == nil)
                if let status {
                    LabeledContent("Wersja", value: status.version ?? "Brak danych")
                    if let date = status.modifiedAt { LabeledContent("Aktualizacja plików routingu", value: TripHistoryFormat.date(date)) }
                    LabeledContent("Dane ruchu na żywo", value: availability(status.liveTraffic))
                    LabeledContent("Strefy czasowe", value: availability(status.timeZones))
                    LabeledContent("Dane dróg", value: availability(status.hasTiles))
                    if let changeset = status.changeset { LabeledContent("Zbiór danych OSM", value: changeset) }
                    if let actions = status.actions {
                        Text("Dostępne usługi: " + actions.map(Self.actionTitle).joined(separator: ", "))
                            .font(.caption)
                    }
                    Text("Brak potwierdzenia ruchu w statusie oznacza stan nieznany. Aktualizacja plików routingu nie jest datą wszystkich danych OSM. Informacje o ruchu dla odcinków pojawią się w szczegółach trasy, jeśli serwer je udostępni. Komunikacja publiczna w aplikacji nadal korzysta z Transitous.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
#endif
            if busy { AstraFormSection { AstraLoadingRow(title: "Pobieranie danych…") } }
            if let error { AstraFormSection { AstraFootnote(error, tint: .astraWarning) } }
        }
        .navigationTitle("Narzędzia tras")
        .formStyle(.grouped)
        .astraScreen()
        .environment(\.locale, PolishRegionalFormat.locale)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onDisappear { task?.cancel(); busy = false }
    }

    private static func actionTitle(_ action: String) -> String {
        switch action {
        case "route": "wyznaczanie tras"
        case "optimized_route": "kolejność przystanków"
        case "sources_to_targets", "matrix": "czasy i odległości"
        case "isochrone": "zasięg podróży"
        case "trace_route", "trace_attributes": "dopasowanie śladu GPS"
        case "locate": "wyszukiwanie odcinka drogi"
        case "height": "wysokość terenu"
        case "status": "stan serwera"
        case "transit_available": "dostępność komunikacji"
        case "expansion": "analiza sieci dróg"
        case "centroid": "punkt wspólny tras"
        default: "inna usługa"
        }
    }

    private func availability(_ flag: Bool?) -> String { flag.map { $0 ? "Dostępne" : "Niedostępne" } ?? "Serwer nie potwierdził" }
    private func loadHeight(_ point: Coordinate) {
        guard let endpoint else { error = "Nieprawidłowy adres serwera tras."; return }
        task?.cancel(); busy = true; error = nil; heightLoaded = false
        task = Task {
            defer { busy = false }
            do {
                let samples = try await ValhallaServices(endpoint: endpoint).heights([point], resample: false)
                try Task.checkCancellation(); height = samples.first?.heightMeters; heightLoaded = true
            } catch is CancellationError { } catch {
                if !Task.isCancelled {
                    Logger(subsystem: "NaviAstra", category: "RoutingTools").error("Wysokość terenu: \(error.localizedDescription, privacy: .private)")
                    self.error = "Nie udało się pobrać wysokości terenu. Sprawdź połączenie i spróbuj ponownie."
                }
            }
        }
    }
    private func loadStatus() {
        guard let endpoint else { return }
        task?.cancel(); busy = true; error = nil; status = nil
        task = Task {
            defer { busy = false }
            do { let result = try await ValhallaServices(endpoint: endpoint).status(); try Task.checkCancellation(); status = result }
            catch is CancellationError { } catch {
                if !Task.isCancelled {
                    Logger(subsystem: "NaviAstra", category: "RoutingTools").error("Status serwera: \(error.localizedDescription, privacy: .private)")
                    self.error = "Nie udało się sprawdzić serwera. Sprawdź adres w ustawieniach i połączenie z internetem."
                }
            }
        }
    }
}

struct ValhallaPointMap: View {
    let origin: Coordinate?
    let onSelect: (Coordinate) -> Void
    @State private var position: MapCameraPosition = .automatic
    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                if let origin { Marker("Wybrany punkt", coordinate: origin.cl) }
            }
            .onTapGesture { location in
                if let value = proxy.convert(location, from: .local) {
                    onSelect(Coordinate(latitude: value.latitude, longitude: value.longitude))
                }
            }
            .mapControls { MapCompass(); MapScaleView() }
        }
        .onAppear {
            if let origin { position = .region(MKCoordinateRegion(center: origin.cl,
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))) }
        }
    }
}

extension ValhallaContour {
    var polygon: MKPolygon {
        let interiors = rings.dropFirst().map { MKPolygon(coordinates: $0.map(\.cl), count: $0.count) }
        let exterior = rings.first ?? []
        return MKPolygon(coordinates: exterior.map(\.cl), count: exterior.count, interiorPolygons: interiors)
    }
}

struct ValhallaReachabilityView: View {
    let endpoint: URL
    let origin: Coordinate?
    let navigation: NavigationStore
    @State private var mode: TransportMode = .walking
    @State private var distance = false
    @State private var limit = 20
    @State private var contours: [ValhallaContour] = []
    @State private var error: String?
    @State private var busy = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        Form {
            AstraFormSection("Zasięg od wybranego punktu", symbol: "circle.dashed",
                             footer: "Obszar uwzględnia profil i preferencje trasy oraz zapisane obszary omijane. Zasięg czasu jest szacowany dla wyjazdu teraz.") {
                Picker("Transport", selection: $mode) {
                    Text("Pieszo").tag(TransportMode.walking)
                    Text("Rower").tag(TransportMode.bicycle)
                    Text(navigation.state.routingPreferences.advanced.vehicle.title).tag(TransportMode.car)
                }
                Picker("Rodzaj zasięgu", selection: $distance) { Text("Czas").tag(false); Text("Odległość").tag(true) }
                Stepper("Zasięg: \(limit) \(distance ? "km" : "min")", value: $limit, in: 1...120)
                AstraActionButton("Pokaż zasięg", symbol: "map", busy: busy) { calculate() }
                    .disabled(origin == nil || busy)
                if origin == nil { AstraFootnote("Wróć i wskaż punkt na mapie.", tint: .astraWarning) }
            }.disabled(busy)
            if let error { AstraFormSection { AstraFootnote(error, tint: .astraWarning) } }
            if !contours.isEmpty {
                AstraFormSection("Obszar dostępności", symbol: "map") {
                    Map {
                        ForEach(contours) { contour in
                            MapPolygon(contour.polygon).foregroundStyle(Color.accentColor.opacity(0.25))
                                .stroke(Color.accentColor, lineWidth: 2)
                        }
                        if let origin { Marker("Start", coordinate: origin.cl) }
                    }
                    .mapControls { MapCompass(); MapScaleView() }
                    .frame(height: 420)
                    .listRowInsets(EdgeInsets())
                }
            }
        }
        .navigationTitle("Zasięg podróży")
        .formStyle(.grouped)
        .astraScreen()
        .environment(\.locale, PolishRegionalFormat.locale)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onChange(of: mode) { _, _ in contours = []; error = nil }
        .onChange(of: distance) { _, _ in contours = []; error = nil }
        .onChange(of: limit) { _, _ in contours = []; error = nil }
        .onDisappear { task?.cancel(); busy = false }
    }
    private func calculate() {
        guard let origin else { return }
        task?.cancel(); busy = true; error = nil; contours = []
        let preferences = navigation.state.routingPreferences
        task = Task {
            defer { busy = false }
            do {
                let result = try await ValhallaServices(endpoint: endpoint).contours(at: origin, mode: mode,
                    preferences: preferences, value: limit, distance: distance)
                try Task.checkCancellation(); contours = result
            } catch is CancellationError { } catch {
                if !Task.isCancelled {
                    Logger(subsystem: "NaviAstra", category: "RoutingTools").error("Zasięg podróży: \(error.localizedDescription, privacy: .private)")
                    self.error = "Nie udało się obliczyć zasięgu. Sprawdź połączenie lub wybierz inny punkt i spróbuj ponownie."
                }
            }
        }
    }
}

struct ValhallaAvoidAreasView: View {
    let navigation: NavigationStore
    let origin: Coordinate?
    @State private var vertices: [Coordinate] = []
    @State private var name = ""
    @State private var error: String?
    @State private var position: MapCameraPosition = .automatic
    @State private var saving = false
    private var areas: [ValhallaAvoidArea] { navigation.state.routingPreferences.advanced.avoidAreas }

    var body: some View {
        Form {
            AstraFormSection("Zaznacz obszar do pominięcia", symbol: "nosign",
                             footer: "Dotknij kolejnych narożników na mapie. Zapisz wielokąt z 3–32 punktami; jego boki nie mogą się przecinać.") {
                MapReader { proxy in
                    Map(position: $position) {
                        ForEach(areas) { area in
                            MapPolygon(coordinates: area.vertices.map(\.cl)).foregroundStyle(Color.astraDanger.opacity(0.18)).stroke(Color.astraDanger, lineWidth: 1.5)
                        }
                        if vertices.count > 2 {
                            MapPolygon(coordinates: vertices.map(\.cl)).foregroundStyle(Color.astraWarning.opacity(0.25)).stroke(Color.astraWarning, lineWidth: 2.5)
                        } else if vertices.count > 1 { MapPolyline(coordinates: vertices.map(\.cl)).stroke(Color.astraWarning, lineWidth: 2.5) }
                        ForEach(vertices.indices, id: \.self) { index in
                            Marker("\(index + 1)", coordinate: vertices[index].cl).tint(Color.astraWarning)
                        }
                    }
                    .onTapGesture { location in
                        guard !saving, vertices.count < 32, let point = proxy.convert(location, from: .local) else { return }
                        vertices.append(Coordinate(latitude: point.latitude, longitude: point.longitude)); error = nil
                    }
                }
                .frame(height: 360)
                .listRowInsets(EdgeInsets())
                HStack(spacing: 10) {
                    AstraActionButton("Cofnij punkt", symbol: "arrow.uturn.backward", kind: .secondary) {
                        if !vertices.isEmpty { vertices.removeLast() }
                    }
                    AstraActionButton("Wyczyść", symbol: "xmark", kind: .secondary) { vertices = []; error = nil }
                }
                .disabled(vertices.isEmpty)
                TextField("Nazwa obszaru", text: $name)
                AstraActionButton("Zapisz obszar (punkty: \(vertices.count))", symbol: "checkmark") { save() }
                    .disabled(vertices.count < 3 || areas.count >= 8)
                if let error { AstraFootnote(error, tint: .astraWarning) }
            }.disabled(saving)
            AstraFormSection("Zapisane obszary (\(areas.count) z 8)", symbol: "square.stack.3d.up",
                             footer: "Obszary obowiązują przy wyznaczaniu i przeliczaniu tras. Jeśli obejmą start, cel lub jedyny przejazd, serwer może nie znaleźć trasy.") {
                if areas.isEmpty { AstraFootnote("Nie zapisano jeszcze żadnego obszaru.") }
                ForEach(areas) { area in
                    AstraRow(area.name, symbol: "nosign", tint: .astraDanger) {
                        Button("Usuń", systemImage: "trash", role: .destructive) {
                            var preferences = navigation.state.routingPreferences
                            preferences.advanced.avoidAreas.removeAll { $0.id == area.id }
                            saving = true
                            Task { await navigation.updateRoutingPreferences(preferences); saving = false }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .frame(minWidth: AstraGlass.target, minHeight: AstraGlass.target)
                        .accessibilityLabel("Usuń obszar \(area.name)")
                    }
                }
            }.disabled(saving)
        }
        .navigationTitle("Obszary omijane")
        .formStyle(.grouped)
        .astraScreen()
        .environment(\.locale, PolishRegionalFormat.locale)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            if let origin { position = .region(MKCoordinateRegion(center: origin.cl,
                span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08))) }
        }
    }
    private func save() {
        let area = ValhallaAvoidArea(name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Obszar \(areas.count + 1)" : name, vertices: vertices)
        guard area.isValid else { error = "Obszar jest pusty lub jego boki się przecinają. Popraw zaznaczenie."; return }
        var preferences = navigation.state.routingPreferences
        preferences.advanced.avoidAreas.append(area)
        vertices = []; name = ""; error = nil; saving = true
        Task { await navigation.updateRoutingPreferences(preferences); saving = false }
    }
}
