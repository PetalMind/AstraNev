#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import OSLog

struct OfflineRoutingView: View {
    @Bindable private var store = OfflineRoutingStore.shared
    @State private var showImporter = false
    @State private var customURL = ""
    @State private var customName = ""
    @State private var motorVehiclesOnly = false
    @State private var pendingRemoval: OfflineRoutingPack?
    private var downloadURL: URL? {
        guard let url = URL(string: customURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    var body: some View {
        Form {
            AstraFormSection("Trasy offline", symbol: "wifi.slash",
                             footer: "Bez internetu używana jest aktywna paczka. Włącz, aby korzystać z niej także online. Cała trasa, łącznie z objazdami, musi mieścić się w jej obszarze.") {
                if let pack = store.activePack {
                    AstraRow(pack.name,
                             subtitle: pack.motorVehiclesOnly ? "Tylko trasy dla pojazdów silnikowych" : "Aktywna paczka",
                             symbol: "checkmark", tint: .astraSuccess, filledIcon: true) { EmptyView() }
                } else {
                    Text("Brak aktywnej paczki drogowej").foregroundStyle(Color.naviTextSecondary)
                }
                Toggle("Preferuj trasy offline", isOn: $store.preferOffline)
                    .disabled(store.activePack == nil && !store.preferOffline)
            }
            if let error = store.error {
                AstraFormSection {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Color.astraDanger)
                }
            }
            if store.isInstalling {
                AstraFormSection("Pobieranie lub przygotowanie danych", symbol: "arrow.down.circle") {
                    Text(store.transferName).font(.headline)
                    if let progress = store.progress { ProgressView(value: progress) }
                    else { ProgressView() }
                    if store.downloadedBytes > 0 {
                        AstraFootnote(OfflineStorageFormat.bytes(store.downloadedBytes))
                    }
                    Button("Anuluj", systemImage: "xmark", role: .cancel) { store.cancelTransfer() }
                }
            }
            AstraFormSection("Dodaj dane drogowe", symbol: "plus.circle") {
                NavigationLink { catalogView } label: {
                    AstraRow("Pobierz dane dla regionu", subtitle: "Katalog gotowych paczek",
                             symbol: "arrow.down.circle.fill") { EmptyView() }
                }
                DisclosureGroup("Własna paczka drogowa") {
                    Text("Wymagane jest nieskompresowane archiwum .tar z danymi Valhalla 3.6.x.")
                        .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                    Button("Importuj paczkę .tar", systemImage: "square.and.arrow.down") { showImporter = true }
                    Toggle("Paczka tylko dla pojazdów silnikowych", isOn: $motorVehiclesOnly)
                    TextField("Nazwa regionu", text: $customName)
                    TextField("Adres pobierania (https://…)", text: $customURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Pobierz z adresu") {
                        guard let url = downloadURL else { return }
                        let name = customName.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.download(url: url, name: name.isEmpty ? url.deletingPathExtension().lastPathComponent : name,
                                       motorVehiclesOnly: motorVehiclesOnly)
                    }.disabled(downloadURL == nil || store.isInstalling)
                }
            }.disabled(store.isInstalling)
            AstraFormSection("Zapisane paczki", symbol: "shippingbox.fill") {
                if store.packs.isEmpty {
                    AstraEmptyState("Brak danych drogowych",
                                    message: "Pobierz region lub zaimportuj paczkę, aby wyznaczać trasy bez internetu.",
                                    symbol: "shippingbox")
                }
                ForEach(store.packs) { pack in
                    OfflineRoutingPackRow(pack: pack, isActive: store.activeID == pack.id,
                        isRemoving: store.removingIDs.contains(pack.id),
                        onActivate: { store.activeID = pack.id }, onRemove: { pendingRemoval = pack })
                }
            }

            AstraFormSection("Źródła danych i licencje", symbol: "doc.text") {
                Link("Valhalla Mobile · silnik i licencja", destination: URL(string: "https://github.com/Rallista/valhalla-mobile")!)
                Link("Librescoot · katalog paczek i zasady danych", destination: URL(string: "https://github.com/librescoot/valhalla-tiles")!)
                Link("© Autorzy OpenStreetMap · ODbL", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
            }
        }
        .formStyle(.grouped)
        .astraScreen()
        .scrollDismissesKeyboard(.interactively)
        .environment(\.locale, PolishRegionalFormat.locale)
        .navigationTitle("Dane drogowe offline")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.refresh() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.archive, .data]) { result in
            switch result {
            case .success(let url): store.importArchive(url, motorVehiclesOnly: motorVehiclesOnly)
            case .failure(let error):
                Logger(subsystem: "NaviAstra", category: "OfflineImport")
                    .error("Nie udało się wybrać pliku: \(error.localizedDescription, privacy: .private)")
                store.error = "Nie udało się otworzyć wybranej paczki. Sprawdź dostęp do pliku i spróbuj ponownie."
            }
        }
        .alert("Usunąć dane drogowe?", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        ), presenting: pendingRemoval) { pack in
            Button("Usuń", role: .destructive) { store.remove(pack); pendingRemoval = nil }
            Button("Anuluj", role: .cancel) { pendingRemoval = nil }
        } message: { pack in Text(pack.name) }
    }

    private var catalogView: some View {
        List {
            AstraFormSection(footer: "Dane tylko dla pojazdów silnikowych, bez tras pieszych i rowerowych. Mapę obszaru pobierz osobno.") {
                if store.isLoadingCatalog { AstraLoadingRow(title: "Odczytywanie katalogu") }
                if let error = store.error { Text(error).foregroundStyle(Color.astraDanger) }
                if !store.isLoadingCatalog && store.catalog.isEmpty {
                    Button("Wczytaj katalog ponownie") { Task { await store.loadCatalog() } }
                }
                ForEach(store.catalog) { download in
                    Button {
                        store.download(url: download.browserDownloadURL, name: download.title,
                            motorVehiclesOnly: true, expectedSHA256: download.sha256)
                    } label: {
                        AstraRow(download.title, subtitle: OfflineStorageFormat.bytes(download.size), symbol: "shippingbox.fill") {
                            AstraChevron(symbol: "arrow.down.circle")
                        }
                    }.disabled(store.isInstalling)
                }
            }
            if store.isInstalling {
                AstraFormSection {
                    Text("Pobieranie: \(store.transferName)").font(.headline)
                    if let progress = store.progress { ProgressView(value: progress) } else { ProgressView() }
                    Button("Anuluj", role: .cancel) { store.cancelTransfer() }
                }
            }
        }
        .astraScreen()
        .navigationTitle("Paczki drogowe")
        .task { await store.loadCatalog() }
    }
}
#endif
