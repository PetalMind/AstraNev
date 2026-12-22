#if os(iOS)
import SwiftUI

struct OfflineAreaPickerView: View {
    let location: Coordinate?
    let destination: Destination?
    let savedPlaces: [SavedPlace]
    let route: [Coordinate]
    let onChoose: (OfflineMapBounds) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var cameraRequest: OfflineAreaCameraRequest
    @State private var selection: OfflineMapBounds?
    @State private var isSearching = false

    init(initialBounds: OfflineMapBounds?, location: Coordinate?, destination: Destination?,
         savedPlaces: [SavedPlace], route: [Coordinate], onChoose: @escaping (OfflineMapBounds) -> Void) {
        self.location = location
        self.destination = destination
        self.savedPlaces = savedPlaces
        self.route = route
        self.onChoose = onChoose
        let fallback = OfflineMapBounds.around(Coordinate(latitude: 52.2297, longitude: 21.0122), radiusKilometers: 5)
        let nearby = (location ?? destination?.coordinate).map { OfflineMapBounds.around($0, radiusKilometers: 5) }
        let initial = initialBounds.flatMap { $0.isValid ? $0 : nil }
            ?? nearby.flatMap { $0.isValid ? $0 : nil } ?? fallback
        _cameraRequest = State(initialValue: OfflineAreaCameraRequest(bounds: initial))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    OfflineAreaMap(cameraRequest: cameraRequest, route: route) { selection = $0 }
                    OfflineAreaSelectionMask()
                    shortcuts
                }
                .frame(minHeight: 220)
                .layoutPriority(1)
                summary
            }
            .background { AstraBackdrop() }
            .navigationTitle("Obszar do pobrania")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anuluj", systemImage: "xmark") { dismiss() }
                }
            }
            .sheet(isPresented: $isSearching) {
                OfflineAreaSearchView(bounds: selection) { focus(on: $0.coordinate) }
            }
        }
    }

    private var shortcuts: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                shortcut("Szukaj", symbol: "magnifyingglass") { isSearching = true }
                if let location {
                    shortcut("Moja pozycja", symbol: "location.fill") { focus(on: location) }
                }
                if let destination {
                    shortcut("Cel", symbol: "flag.fill") { focus(on: destination.coordinate) }
                }
                if let bounds = OfflineMapBounds.enclosing(route) {
                    shortcut("Trasa", symbol: "point.topleft.down.to.point.bottomright.curvepath") { focus(on: bounds) }
                }
                if !savedPlaces.isEmpty {
                    Menu {
                        ForEach(savedPlaces) { place in
                            Button(place.displayName, systemImage: place.icon.symbol) { focus(on: place.destination.coordinate) }
                        }
                    } label: { shortcutLabel("Zapisane miejsca", symbol: "heart.fill") }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollClipDisabled()
    }

    private func shortcut(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { shortcutLabel(title, symbol: symbol) }
            .buttonStyle(.plain)
    }

    private func shortcutLabel(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.naviTextPrimary)
            .padding(.horizontal, 15)
            .frame(minHeight: AstraGlass.target)
            .contentShape(Capsule())
            .astraGlass(Capsule(), interactive: true)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let selection {
                AstraMetric(value: selection.dimensions,
                            caption: "Około \(selection.approximateAreaSquareKilometers.formatted(.number.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale))) km²",
                            symbol: "viewfinder")
            }
            Text("Przesuń i przybliż mapę, aby wybrać teren wewnątrz ramki.")
                .font(.subheadline)
                .foregroundStyle(Color.naviTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
            AstraActionButton("Użyj tego obszaru", symbol: "checkmark") {
                guard let selection else { return }
                onChoose(selection)
                dismiss()
            }
            .disabled(selection == nil)
        }
        .padding(18)
        .astraReadableColumn()
    }

    private func focus(on coordinate: Coordinate) {
        focus(on: OfflineMapBounds.around(coordinate, radiusKilometers: 5))
    }

    private func focus(on bounds: OfflineMapBounds) {
        guard bounds.isValid else { return }
        selection = nil
        cameraRequest = OfflineAreaCameraRequest(bounds: bounds)
    }
}
#endif
