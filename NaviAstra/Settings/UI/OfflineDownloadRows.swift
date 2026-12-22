#if os(iOS)
import SwiftUI
import MapLibre

/// Shared presentation for downloaded resources; the stores own all transfer state.
enum OfflineStorageFormat {
    static func bytes(_ value: Int64) -> String {
        value.formatted(.byteCount(style: .file).locale(PolishRegionalFormat.locale))
    }
}

struct OfflineMapRegionRow: View {
    let region: OfflineMapRegion
    let isDeleting: Bool
    let onToggle: () -> Void
    let onRemove: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var actionsLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AstraRow(region.name,
                     subtitle: "\(region.bounds.dimensions) · \(OfflineStorageFormat.bytes(Int64(clamping: region.bytes)))",
                     symbol: region.state == .complete ? "checkmark" : "map.fill",
                     tint: region.error != nil ? .astraDanger : region.state == .complete ? .astraSuccess : .accentColor,
                     filledIcon: region.state == .complete) { EmptyView() }
            Text(region.status)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(region.error == nil ? Color.naviTextSecondary : Color.astraDanger)
            if region.state == .active {
                if let progress = region.progress {
                    ProgressView(value: progress).accessibilityLabel("Pobieranie: \(region.name)")
                } else {
                    AstraLoadingRow(title: "Pobieranie mapy")
                }
            }
            if let error = region.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(Color.astraDanger)
            }
            actionsLayout {
                if region.state == .active || region.state == .inactive {
                    Button(action: onToggle) {
                        AstraActionLabel(title: region.state == .active ? "Wstrzymaj" : "Wznów",
                                         symbol: region.state == .active ? "pause.fill" : "play.fill", kind: .secondary)
                    }
                }
                Button(role: .destructive, action: onRemove) {
                    AstraActionLabel(title: "Usuń mapę", symbol: "trash", kind: .destructive)
                }
            }
            .buttonStyle(.astraPress)
            .disabled(isDeleting)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }
}

struct OfflineRoutingPackRow: View {
    let pack: OfflineRoutingPack
    let isActive: Bool
    let isRemoving: Bool
    let onActivate: () -> Void
    let onRemove: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AstraRow(pack.name, subtitle: OfflineStorageFormat.bytes(pack.bytes),
                     symbol: isActive ? "checkmark" : "shippingbox.fill",
                     tint: isActive ? .astraSuccess : .accentColor, filledIcon: isActive) { EmptyView() }
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button(action: onActivate) {
                    AstraActionLabel(title: isActive ? "Aktywna paczka" : "Używaj tej paczki", kind: .secondary)
                }
                .disabled(isActive)
                Button(role: .destructive, action: onRemove) {
                    AstraActionLabel(title: "Usuń paczkę", symbol: "trash", kind: .destructive)
                }
            }
            .buttonStyle(.astraPress)
        }
        .padding(.vertical, 8)
        .disabled(isRemoving)
        .accessibilityElement(children: .contain)
    }
}
#endif
