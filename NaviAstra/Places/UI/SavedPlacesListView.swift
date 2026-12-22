import SwiftUI

/// Keeps library layout independent of map state and presentation routing.
struct SavedPlacesListView: View {
    let places: [SavedPlace]
    let estimates: [String: PlaceRouteEstimate]
    let isCalculating: Bool
    let onSelect: (SavedPlace) -> Void
    let onEdit: (SavedPlace) -> Void
    let onTogglePin: (SavedPlace) -> Void
    let onRemove: (SavedPlace) -> Void
    let onSearch: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AstraGlass.Space.section) {
                if places.isEmpty {
                    AstraEmptyState("Twoje miejsca pod ręką",
                                    message: "Zapisz Dom, Pracę i ulubione adresy, aby szybciej planować podróże.",
                                    symbol: "heart.fill") {
                        AstraActionButton("Wyszukaj miejsce", symbol: "magnifyingglass", action: onSearch)
                    }
                    .padding(.top, 40)
                }
                section("Dom i praca", places: [PlaceKind.home, .work].compactMap { kind in
                    places.first { $0.kind == kind }
                })
                section("Przypięte", places: places.filter { $0.kind == .favorite && $0.isPinned })
                section("Ulubione", places: places.filter { $0.kind == .favorite && !$0.isPinned })
            }
            .padding(18)
            .astraReadableColumn()
        }
        .astraScreen()
    }

    @ViewBuilder
    private func section(_ title: String, places: [SavedPlace]) -> some View {
        if !places.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                AstraSectionHeader(title)
                ForEach(places) { place in
                    SavedPlaceLibraryRow(
                        place: place,
                        estimate: estimates[place.id.uuidString],
                        isCalculating: isCalculating,
                        onSelect: { onSelect(place) },
                        onEdit: { onEdit(place) },
                        onTogglePin: { onTogglePin(place) },
                        onRemove: { onRemove(place) })
                }
            }
        }
    }
}

private struct SavedPlaceLibraryRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let place: SavedPlace
    let estimate: PlaceRouteEstimate?
    let isCalculating: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onTogglePin: () -> Void
    let onRemove: () -> Void

    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
    }

    var body: some View {
        rowLayout {
            Button(action: onSelect) {
                HStack(alignment: .center, spacing: 14) {
                    AstraIconTile(symbol: place.icon.symbol, size: 50, filled: place.kind != .favorite)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(place.displayName)
                            .font(.headline)
                            .foregroundStyle(Color.naviTextPrimary)
                        Text(place.sourceContactIdentifier != nil
                             ? "Z Kontaktów · \(place.destination.address ?? place.kind.title)"
                             : (place.destination.address ?? place.kind.title))
                            .font(.subheadline)
                            .foregroundStyle(Color.naviTextSecondary)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        travelSummary
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.astraPress)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Pokaż miejsce i zaplanuj trasę")

            Menu {
                Button("Edytuj", systemImage: "pencil", action: onEdit)
                if place.kind == .favorite {
                    Button(place.isPinned ? "Odepnij od wyszukiwarki" : "Przypnij pod wyszukiwarką",
                           systemImage: place.isPinned ? "pin.slash" : "pin", action: onTogglePin)
                }
                Button("Usuń", systemImage: "trash", role: .destructive, action: onRemove)
            } label: {
                AstraIconLabel(symbol: "ellipsis", tint: .naviTextPrimary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Opcje miejsca \(place.displayName)")
        }
        .astraCard(padding: 14)
    }

    @ViewBuilder
    private var travelSummary: some View {
        if let estimate {
            Label("\(TravelDurationFormatter.string(minutes: estimate.minutes)) · \(distance(estimate.distanceMeters))",
                  systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.accentColor)
        } else {
            AstraFootnote(isCalculating ? "Obliczanie trasy…" : "Trasa niedostępna")
        }
    }

    private func distance(_ meters: Double) -> String {
        guard meters.isFinite, meters >= 0 else { return "—" }
        if meters >= 1_000 {
            return (meters / 1_000).formatted(.number.precision(.fractionLength(1))
                .locale(PolishRegionalFormat.locale)) + " km"
        }
        return meters.formatted(.number.precision(.fractionLength(0))
            .locale(PolishRegionalFormat.locale)) + " m"
    }
}
