import SwiftUI

/// Godziny wariantu gotowe do pokazania i odczytania.
struct RouteTimesText {
    /// Na przykład „Wyjedź o 14:05”. Brak, gdy wyjazd jest teraz.
    let departure: String?
    let arrival: String
    let isLate: Bool

    var spoken: String {
        [departure, "u celu \(arrival)"].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Karta wariantu trasy. Wybór i rozpoczęcie trasy pozostają w magazynie nawigacji.
struct IOSRouteVariantCard<Details: View, StartAction: View>: View {
    let title: String
    let duration: String
    let times: RouteTimesText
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
                    if isSelected || !title.isEmpty {
                        AstraBadge(title: title.isEmpty ? "Wybrana" : title,
                                   symbol: isSelected ? "checkmark.circle.fill" : nil)
                    }
                    Text(duration)
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.naviTextPrimary)
                    if let departure = times.departure {
                        Text(departure)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(times.isLate ? Color.astraWarning : Color.accentColor)
                    }
                    Text("U celu \(times.arrival) · \(distance)")
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(Color.naviTextSecondary)
                    details
                    if !explanation.isEmpty {
                        Text(explanation)
                            .font(.footnote)
                            .foregroundStyle(Color.naviTextSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: AstraGlass.target, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.astraPress)
            .accessibilityLabel(accessibilitySummary)
            .accessibilityHint([title, explanation, "Wybierz ten wariant trasy."].filter { !$0.isEmpty }.joined(separator: ". "))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            startAction
        }
        .padding(16)
        .astraPlate(radius: AstraGlass.Radius.card, tint: isSelected ? .accentColor : nil, selected: isSelected)
    }
}
