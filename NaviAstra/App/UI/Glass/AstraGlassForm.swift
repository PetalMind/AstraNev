import SwiftUI

// Elementy ekranów ustawień: natywny `Form` lub `List` na szklanych płytkach.

/// Sekcja formularza z czytelnym nagłówkiem, opisem i półprzezroczystymi wierszami.
struct AstraFormSection<Content: View>: View {
    let title: String?
    let symbol: String?
    let footer: String?
    let content: Content

    init(_ title: String? = nil, symbol: String? = nil, footer: String? = nil,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        Section {
            content
        } header: {
            if let title {
                HStack(spacing: 8) {
                    if let symbol {
                        Image(systemName: symbol)
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                    }
                    Text(title)
                }
                .font(.headline)
                .foregroundStyle(Color.naviTextPrimary)
                .textCase(nil)
                .accessibilityAddTraits(.isHeader)
            }
        } footer: {
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(Color.naviTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .astraRows()
    }
}

/// Wiersz „nazwa — wartość” z liczbami o stałej szerokości.
struct AstraValueRow: View {
    let title: String
    let value: String
    var tint: Color?

    init(_ title: String, _ value: String, tint: Color? = nil) {
        self.title = title
        self.value = value
        self.tint = tint
    }

    var body: some View {
        LabeledContent {
            Text(value)
                .monospacedDigit()
                .fontWeight(.semibold)
                .foregroundStyle(tint ?? Color.naviTextPrimary)
                .multilineTextAlignment(.trailing)
        } label: {
            Text(title).foregroundStyle(Color.naviTextSecondary)
        }
        .font(.subheadline)
    }
}

/// Suwak z tytułem i bieżącą wartością.
struct AstraSliderRow: View {
    let title: String
    let valueText: String
    var message: String?
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.body.weight(.medium))
                Spacer(minLength: 8)
                Text(valueText)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.accentColor)
                    .contentTransition(.numericText())
            }
            .accessibilityHidden(true)
            Slider(value: $value, in: range)
                .accessibilityLabel(title)
                .accessibilityValue(valueText)
            if let message {
                Text(message).font(.footnote).foregroundStyle(Color.naviTextSecondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Uwaga w treści formularza.
struct AstraFootnote: View {
    let text: String
    var tint: Color = .naviTextSecondary

    init(_ text: String, tint: Color = .naviTextSecondary) {
        self.text = text
        self.tint = tint
    }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(tint)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Rozwijana sekcja wewnątrz karty.
struct AstraDisclosure<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    var subtitle: String?
    var symbol: String?
    @Binding var isExpanded: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                withAnimation(reduceMotion ? nil : AstraGlass.spring) { isExpanded.toggle() }
            } label: {
                AstraRow(title, subtitle: subtitle, symbol: symbol) {
                    AstraChevron(symbol: isExpanded ? "chevron.up" : "chevron.down")
                }
            }
            .buttonStyle(.astraPress)
            .accessibilityValue(isExpanded ? "Rozwinięte" : "Zwinięte")
            if isExpanded {
                content().transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Pole tekstowe z podpisem i jednostką, używane w kartach poza natywnym formularzem.
struct AstraField: View {
    let title: String
    @Binding var text: String
    var unit: String?
    var numeric = false

    init(_ title: String, text: Binding<String>, unit: String? = nil, numeric: Bool = false) {
        self.title = title
        self._text = text
        self.unit = unit
        self.numeric = numeric
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.naviTextSecondary)
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                TextField(title, text: $text, prompt: Text(numeric ? "0" : "Wpisz"))
                    .textFieldStyle(.plain)
                    .font(numeric ? .system(.title3, design: .rounded, weight: .semibold) : .body)
                    .monospacedDigit()
                    .accessibilityLabel(title)
#if os(iOS)
                    .keyboardType(numeric ? .decimalPad : .default)
#endif
                if let unit {
                    Text(unit)
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: AstraGlass.Radius.small, style: .continuous))
        }
    }
}
