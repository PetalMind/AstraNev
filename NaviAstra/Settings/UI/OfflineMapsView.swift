#if os(iOS)
import SwiftUI
import MapLibre

struct OfflineMapsView: View {
    let location: Coordinate?
    let destination: Destination?
    var savedPlaces: [SavedPlace] = []
    var route: [Coordinate] = []
    private let store = OfflineMapStore.shared
    private let routingStore = OfflineRoutingStore.shared
    @State private var name = ""
    @State private var useDestination = false
    @State private var radius = 5.0
    @State private var maximumZoom = 14.0
    @State private var pendingRemoval: OfflineMapRegion?
    @State private var useMapSelection = true
    @State private var selectedBounds: OfflineMapBounds?
    @State private var isSelectingArea = false

    private var center: Coordinate? { useDestination ? destination?.coordinate : location }
    private var downloadBounds: OfflineMapBounds? {
        useMapSelection ? selectedBounds : center.map { OfflineMapBounds.around($0, radiusKilometers: radius) }
    }

    var body: some View {
        Form {
            AstraFormSection(footer: "Do wyznaczania tras bez internetu pobierz również dane drogowe dla całej trasy.") {
                NavigationLink {
                    OfflineRoutingView()
                } label: {
                    AstraRow("Dane drogowe i trasy offline",
                             subtitle: routingStore.activePack?.name ?? "Pobierz dane potrzebne do wyznaczania tras",
                             symbol: "point.topleft.down.to.point.bottomright.curvepath") { EmptyView() }
                        .padding(.vertical, 4)
                }
            }
            AstraFormSection("Nowy obszar", symbol: "plus.viewfinder",
                             footer: "Większy obszar i więcej szczegółów zajmują więcej miejsca. Pozostaw aplikację otwartą podczas pobierania; po powrocie możesz je wznowić.") {
                TextField("Nazwa obszaru", text: $name)
                Picker("Wybór obszaru", selection: $useMapSelection) {
                    Text("Na mapie").tag(true)
                    Text("Wokół miejsca").tag(false)
                }.pickerStyle(.segmented)
                if useMapSelection {
                    Button {
                        isSelectingArea = true
                    } label: {
                        AstraRow(selectedBounds == nil ? "Wybierz obszar na mapie" : "Zmień obszar na mapie",
                                 subtitle: selectedBounds?.dimensions, symbol: "viewfinder")
                    }
                } else {
                    if destination != nil {
                        Picker("Środek obszaru", selection: $useDestination) {
                            Text("Moja pozycja").tag(false)
                            Text("Cel podróży").tag(true)
                        }
                    }
                    if center == nil {
                        Text("Brak pozycji. Wybierz cel podróży albo poczekaj na ustalenie lokalizacji.")
                            .foregroundStyle(Color.naviTextSecondary)
                    }
                    Picker("Zasięg wokół miejsca", selection: $radius) {
                        ForEach([2.0, 5, 10, 20], id: \.self) { value in
                            Text("\(Int(value)) km").tag(value)
                        }
                    }
                }
                Picker("Szczegółowość", selection: $maximumZoom) {
                    Text("Podstawowa").tag(12.0)
                    Text("Ulice").tag(14.0)
                    Text("Budynki i miejsca").tag(16.0)
                }
                AstraActionButton(store.isCreating ? "Przygotowanie pobierania" : "Pobierz mapę",
                                  symbol: "arrow.down.circle.fill", busy: store.isCreating) {
                    guard let bounds = downloadBounds else { return }
                    store.download(name: name, bounds: bounds, maximumZoom: maximumZoom)
                }
                .padding(.vertical, 6)
                .disabled(downloadBounds?.isValid != true || store.isCreating || store.isLoading)
            }
            if let error = store.error {
                AstraFormSection {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Color.astraDanger)
                }
            }
            AstraFormSection("Pobrane obszary", symbol: "map.fill",
                             footer: "Pobrana mapa działa bez internetu w wybranym obszarze i poziomie szczegółowości. Wyszukiwanie, komunikacja publiczna, ruch i pogoda wymagają połączenia.") {
                if store.isLoading { AstraLoadingRow(title: "Odczytywanie map") }
                else if store.regions.isEmpty {
                    AstraEmptyState("Nie masz jeszcze pobranych map",
                                    message: "Wybierz obszar powyżej, aby mieć dostęp do mapy bez internetu.", symbol: "map")
                }
                ForEach(store.regions) { region in
                    OfflineMapRegionRow(region: region, isDeleting: store.deletingIDs.contains(region.id),
                        onToggle: { store.toggleDownload(region.id) }, onRemove: { pendingRemoval = region })
                }
            }
        }
        .formStyle(.grouped)
        .astraScreen()
        .navigationTitle("Mapy offline")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .environment(\.locale, PolishRegionalFormat.locale)
        .fullScreenCover(isPresented: $isSelectingArea) {
            OfflineAreaPickerView(initialBounds: selectedBounds ?? center.map {
                OfflineMapBounds.around($0, radiusKilometers: radius)
            }, location: location, destination: destination, savedPlaces: savedPlaces, route: route) {
                selectedBounds = $0
                useMapSelection = true
            }
        }
        .onAppear {
            if location == nil, destination != nil { useDestination = true }
            store.refresh()
        }
        .alert("Usunąć pobraną mapę?", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        ), presenting: pendingRemoval) { region in
            Button("Usuń", role: .destructive) {
                store.remove(region.id)
                pendingRemoval = nil
            }
            Button("Anuluj", role: .cancel) { pendingRemoval = nil }
        } message: { region in Text(region.name) }
    }
}
#endif
