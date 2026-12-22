import SwiftUI

struct SavedPlaceEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let place: SavedPlace
    let onSave: (String, SavedPlaceIcon, Bool) -> Void
    let onRemove: () -> Void

    @State private var name: String
    @State private var icon: SavedPlaceIcon
    @State private var isPinned: Bool
    @State private var confirmingRemoval = false

    init(place: SavedPlace, onSave: @escaping (String, SavedPlaceIcon, Bool) -> Void,
         onRemove: @escaping () -> Void) {
        self.place = place
        self.onSave = onSave
        self.onRemove = onRemove
        _name = State(initialValue: place.customName ?? (place.kind == .favorite ? place.destination.name : ""))
        _icon = State(initialValue: place.icon)
        _isPinned = State(initialValue: place.isPinned)
    }

    var body: some View {
        NavigationStack {
            Form {
                AstraFormSection {
                    VStack(spacing: 14) {
                        AstraIconTile(symbol: icon.symbol, size: 76, filled: true)
                            .contentTransition(.symbolEffect(.replace))
                        TextField("Wpisz nazwę", text: $name)
                            .font(.title2.weight(.bold))
                            .multilineTextAlignment(.center)
                            .submitLabel(.done)
                            .accessibilityLabel(place.kind == .favorite ? "Nazwa ulubionego miejsca" : "Nazwa miejsca")
                        Text(place.destination.address ?? "Zapisane współrzędne")
                            .font(.subheadline)
                            .foregroundStyle(Color.naviTextSecondary)
                            .multilineTextAlignment(.center)
                            .textSelection(.enabled)
                        if place.sourceContactIdentifier != nil {
                            AstraBadge(title: "Adres powiązany z Kontaktami", symbol: "person.crop.circle")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }

                if place.kind == .favorite {
                    AstraFormSection("Ikona", symbol: "square.grid.2x2.fill") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 10)], spacing: 10) {
                            ForEach(SavedPlaceIcon.allCases) { option in
                                Button {
                                    icon = option
                                } label: {
                                    AstraIconTile(symbol: option.symbol, size: 50, filled: icon == option)
                                }
                                .buttonStyle(.astraPress)
                                .accessibilityLabel(option.title)
                                .accessibilityAddTraits(icon == option ? .isSelected : [])
                            }
                        }
                    }
                    AstraFormSection(footer: "Przypięte miejsca pojawiają się w szybkich skrótach.") {
                        Toggle("Przypięte pod wyszukiwarką", systemImage: "pin.fill", isOn: $isPinned)
                    }
                }

                AstraFormSection {
                    Button("Usuń miejsce", systemImage: "trash", role: .destructive) { confirmingRemoval = true }
                        .foregroundStyle(Color.astraDanger)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .astraSheet()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Edytuj miejsce")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anuluj", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Zapisz", systemImage: "checkmark") {
                        onSave(name, icon, isPinned)
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Usunąć to miejsce z Ulubionych?", isPresented: $confirmingRemoval,
                                titleVisibility: .visible) {
                Button("Usuń", role: .destructive) {
                    onRemove()
                    dismiss()
                }
                Button("Anuluj", role: .cancel) { }
            } message: {
                Text(place.displayName)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
