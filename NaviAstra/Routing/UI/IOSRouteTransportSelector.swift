#if os(iOS)
import SwiftUI

/// Wybór środka transportu: płynąca kapsuła, a przy dużym tekście siatka 2 × 2.
struct IOSRouteTransportSelector: View {
    let selection: TransportMode
    let onSelect: (TransportMode) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace

    private let modes: [TransportMode] = [.car, .walking, .transit, .bicycle]
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 4),
              count: typeSize.isAccessibilitySize ? 2 : 4)
    }

    var body: some View {
        let container = RoundedRectangle(cornerRadius: AstraGlass.Radius.card, style: .continuous)
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(modes) { mode in
                let isSelected = selection == mode
                Button { onSelect(mode) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: mode.symbol)
                            .font(.title3.weight(.semibold))
                            .accessibilityHidden(true)
                        Text(mode.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(isSelected ? Color.astraOnAccent : Color.naviTextPrimary)
                    .padding(.vertical, 9)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: AstraGlass.Radius.card - 4, style: .continuous)
                                .fill(Color.accentColor.gradient)
                                .matchedGeometryEffect(id: "transport", in: namespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .astraPlate(in: container)
        .animation(reduceMotion ? nil : AstraGlass.spring, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sposób podróży")
    }
}
#endif
