import SwiftUI

// MARK: - Naciśnięcie

/// Reakcja na dotyk dla płytek i wierszy, które nie są natywnym szkłem.
struct AstraPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1) : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? nil : AstraGlass.snappy, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == AstraPressStyle {
    static var astraPress: AstraPressStyle { AstraPressStyle() }
}

// MARK: - Akcje

enum AstraActionKind {
    /// Jedna główna akcja ekranu — kapsuła w kolorze z refleksem szkła.
    case primary
    /// Akcja równorzędna — płytka z kolorem akcentu.
    case secondary
    /// Zatrzymanie lub usunięcie.
    case destructive
}

/// Szeroki przycisk akcji. Tekst zawija się przy dużym rozmiarze czcionki.
struct AstraActionButton: View {
    let title: String
    var symbol: String?
    var kind: AstraActionKind = .primary
    var tint: Color?
    var busy = false
    let action: () -> Void

    init(_ title: String, symbol: String? = nil, kind: AstraActionKind = .primary,
         tint: Color? = nil, busy: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.kind = kind
        self.tint = tint
        self.busy = busy
        self.action = action
    }

    var body: some View {
        Button(role: kind == .destructive ? .destructive : nil, action: action) {
            AstraActionLabel(title: title, symbol: symbol, kind: kind, tint: tint, busy: busy)
        }
        .buttonStyle(.astraPress)
        .disabled(busy)
    }
}

/// Wygląd akcji, używany także w `Menu`, `ShareLink`, `PhotosPicker` i `NavigationLink`.
struct AstraActionLabel: View {
    let title: String
    var symbol: String?
    var kind: AstraActionKind = .primary
    var tint: Color?
    var busy = false

    var body: some View {
        HStack(spacing: 9) {
            if busy {
                ProgressView().tint(foreground)
            } else if let symbol {
                Image(systemName: symbol)
                    .fontWeight(.semibold)
                    .accessibilityHidden(true)
            }
            Text(title)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.headline)
        .foregroundStyle(foreground)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 52)
        .modifier(AstraActionSurface(kind: kind, tint: tint))
        .contentShape(Capsule())
    }

    private var foreground: Color {
        switch kind {
        case .primary: tint == nil ? .astraOnAccent : .white
        case .secondary: tint ?? .accentColor
        case .destructive: .astraDanger
        }
    }
}

private struct AstraActionSurface: ViewModifier {
    let kind: AstraActionKind
    let tint: Color?

    @ViewBuilder
    func body(content: Content) -> some View {
        switch kind {
        case .primary:
            // Wypełnienie z refleksem zamiast kolejnej warstwy szkła na szklanym panelu.
            content
                .background((tint ?? .accentColor).gradient, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.08), .white.opacity(0.25)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                }
                .shadow(color: (tint ?? .accentColor).opacity(0.28), radius: 12, y: 5)
        case .secondary:
            content.astraPlate(in: Capsule(), tint: tint ?? .accentColor)
        case .destructive:
            content.astraPlate(in: Capsule(), tint: .astraDanger)
        }
    }
}

/// Okrągła ikona wewnątrz panelu.
struct AstraIconButton: View {
    let title: String
    let symbol: String
    var tint: Color?
    var size: CGFloat = AstraGlass.target
    let action: () -> Void

    init(_ title: String, symbol: String, tint: Color? = nil, size: CGFloat = AstraGlass.target,
         action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            AstraIconLabel(symbol: symbol, tint: tint, size: size)
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel(title)
    }
}

struct AstraIconLabel: View {
    let symbol: String
    var tint: Color?
    var size: CGFloat = AstraGlass.target

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.36, weight: .semibold))
            .foregroundStyle(tint ?? Color.naviTextPrimary)
            .frame(width: size, height: size)
            .astraPlate(in: Circle(), tint: tint)
            .frame(minWidth: AstraGlass.target, minHeight: AstraGlass.target)
            .contentShape(Circle())
    }
}

/// Okrągła kontrolka ze szkła, unosząca się nad mapą.
struct AstraFloatingLabel: View {
    let symbol: String
    var tint: Color?
    var fill: Color?
    var size: CGFloat = 48

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.37, weight: .semibold))
            .foregroundStyle(tint ?? (fill == nil ? Color.naviTextPrimary : Color.astraOnAccent))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: size, height: size)
            .contentShape(Circle())
            .astraGlass(Circle(), tint: fill, interactive: true)
    }
}

// MARK: - Wybór

/// Kapsuła filtra lub kategorii.
struct AstraChip: View {
    let title: String
    var symbol: String?
    var tint: Color = .accentColor
    var selected = false

    var body: some View {
        HStack(spacing: 7) {
            if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(selected ? Color.astraOnAccent : tint)
                    .accessibilityHidden(true)
            }
            Text(title)
                .foregroundStyle(selected ? Color.astraOnAccent : Color.naviTextPrimary)
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .padding(.horizontal, 15)
        .frame(minHeight: AstraGlass.target)
        .background { if selected { Capsule().fill(tint.gradient) } }
        .astraPlate(in: Capsule())
        .contentShape(Capsule())
    }
}

/// Przełącznik segmentowy z płynącą szklaną kapsułą.
struct AstraSegmentedPicker<Value: Hashable>: View {
    struct Item: Identifiable {
        let value: Value
        let title: String
        var symbol: String?
        var id: Value { value }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace
    let title: String
    let items: [Item]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let isSelected = item.value == selection
                Button {
                    withAnimation(reduceMotion ? nil : AstraGlass.spring) { selection = item.value }
                } label: {
                    label(item)
                        .foregroundStyle(isSelected ? Color.astraOnAccent : Color.naviTextPrimary)
                        .frame(maxWidth: .infinity, minHeight: AstraGlass.target)
                        .background {
                            if isSelected {
                                Capsule().fill(Color.accentColor.gradient)
                                    .matchedGeometryEffect(id: "astra-segment", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .astraPlate(in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func label(_ item: Item) -> some View {
        HStack(spacing: 6) {
            if let symbol = item.symbol { Image(systemName: symbol) }
            Text(item.title).lineLimit(1).minimumScaleFactor(0.75)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 8)
    }
}

// MARK: - Kafelki

/// Kafelek szybkiej akcji: ikona nad tytułem.
struct AstraTileLabel: View {
    let title: String
    let symbol: String
    var tint: Color = .accentColor
    var prominent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(prominent ? Color.astraOnAccent : tint)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(prominent ? Color.astraOnAccent : Color.naviTextPrimary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
        .background {
            if prominent {
                RoundedRectangle(cornerRadius: AstraGlass.Radius.tile, style: .continuous).fill(tint.gradient)
            }
        }
        .astraPlate()
        .contentShape(RoundedRectangle(cornerRadius: AstraGlass.Radius.tile, style: .continuous))
    }
}
