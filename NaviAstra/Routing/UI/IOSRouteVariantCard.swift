#if os(iOS)
import SwiftUI

/// Karta wariantu trasy. Wybór i rozpoczęcie trasy pozostają w magazynie nawigacji.
struct IOSRouteVariantCard<Details: View, StartAction: View>: View {
    let title: String
    let duration: String
    let arrival: String
    let distance: String
    let explanation: String
    let accessibilitySummary: String
    let isSelected: Bool
    let onSelect: () -> Void
    @ViewBuilder var details: Details
    @ViewBuilder var startAction: StartAction
    @Environment(\.dynamicTypeSize) private var typeSize

    private var layout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
    }

    var body: some View {
        layout {
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 6) {
                    AstraBadge(title: title, symbol: isSelected ? "checkmark.circle.fill" : nil)
                    Text(duration)
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.naviTextPrimary)
                    Text("U celu \(arrival) · \(distance)")
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(Color.naviTextSecondary)
                    details
                    Text(explanation)
                        .font(.footnote)
                        .foregroundStyle(Color.naviTextSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: AstraGlass.target, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.astraPress)
            .accessibilityLabel(accessibilitySummary)
            .accessibilityHint("\(title). \(explanation) Wybierz ten wariant trasy.")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            startAction
        }
        .padding(16)
        .astraPlate(radius: AstraGlass.Radius.card, tint: isSelected ? .accentColor : nil, selected: isSelected)
    }
}
#endif
