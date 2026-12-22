import SwiftUI

// MARK: - Ikony i nagłówki

/// Kolorowa ikona wiersza: soczewka z gradientem i refleksem.
struct AstraIconTile: View {
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    let symbol: String
    var tint: Color = .accentColor
    var size: CGFloat = 38
    var filled = false

    var body: some View {
        let side = size * min(scale, 1.4)
        Image(systemName: symbol)
            .font(.system(size: side * 0.44, weight: .semibold))
            .foregroundStyle(filled ? AnyShapeStyle(Color.white) : AnyShapeStyle(tint))
            .frame(width: side, height: side)
            .background {
                Circle().fill(filled ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(tint.opacity(0.16)))
            }
            .overlay {
                Circle().strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.05)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            }
            .accessibilityHidden(true)
    }
}

struct AstraSectionHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, subtitle: String? = nil, symbol: String? = nil,
         @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    if let symbol {
                        Image(systemName: symbol)
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                    }
                    Text(title).foregroundStyle(Color.naviTextPrimary)
                }
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            trailing()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension AstraSectionHeader where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, symbol: String? = nil) {
        self.init(title, subtitle: subtitle, symbol: symbol) { EmptyView() }
    }
}

// MARK: - Wiersze

/// Podstawowy wiersz aplikacji: soczewka, dwa wiersze tekstu i element końcowy.
struct AstraRow<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    var tint: Color = .accentColor
    var filledIcon = false
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, subtitle: String? = nil, symbol: String? = nil, tint: Color = .accentColor,
         filledIcon: Bool = false, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.tint = tint
        self.filledIcon = filledIcon
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 13) {
            if let symbol { AstraIconTile(symbol: symbol, tint: tint, filled: filledIcon) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.naviTextPrimary)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                        .lineLimit(2)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 6)
            trailing()
        }
        .frame(maxWidth: .infinity, minHeight: AstraGlass.target, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Strzałka prowadząca dalej, wspólna dla wszystkich wierszy.
struct AstraChevron: View {
    var symbol = "chevron.right"

    var body: some View {
        Image(systemName: symbol)
            .font(.footnote.weight(.bold))
            .foregroundStyle(Color.naviTextSecondary.opacity(0.6))
            .accessibilityHidden(true)
    }
}

extension AstraRow where Trailing == AstraChevron {
    init(_ title: String, subtitle: String? = nil, symbol: String? = nil, tint: Color = .accentColor,
         filledIcon: Bool = false) {
        self.init(title, subtitle: subtitle, symbol: symbol, tint: tint, filledIcon: filledIcon) { AstraChevron() }
    }
}

struct AstraRowDivider: View {
    var inset: CGFloat = 51

    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.1))
            .frame(height: 0.5)
            .padding(.leading, inset)
            .accessibilityHidden(true)
    }
}

// MARK: - Dane

/// Pojedyncza liczba z podpisem.
struct AstraMetric: View {
    enum Emphasis { case hero, regular, compact }

    let value: String
    let caption: String
    var symbol: String?
    var tint: Color?
    var emphasis: Emphasis = .regular
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(value)
                .font(font)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(tint ?? Color.naviTextPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol).accessibilityHidden(true)
                }
                Text(caption).lineLimit(2)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.naviTextSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(value)
    }

    private var font: Font {
        switch emphasis {
        case .hero: .system(.largeTitle, design: .rounded, weight: .bold)
        case .regular: .system(.title2, design: .rounded, weight: .bold)
        case .compact: .system(.headline, design: .rounded, weight: .bold)
        }
    }
}

/// Plakietka stanu.
struct AstraBadge: View {
    let title: String
    var symbol: String?
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true) }
            Text(title).foregroundStyle(Color.naviTextPrimary)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.17), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 0.5))
    }
}

// MARK: - Komunikaty

/// Komunikat stanu w treści ekranu.
struct AstraNotice<Actions: View>: View {
    let title: String
    var message: String?
    let symbol: String
    var tint: Color = .astraInfo
    @ViewBuilder var actions: () -> Actions

    init(_ title: String, message: String? = nil, symbol: String, tint: Color = .astraInfo,
         @ViewBuilder actions: @escaping () -> Actions) {
        self.title = title
        self.message = message
        self.symbol = symbol
        self.tint = tint
        self.actions = actions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.naviTextPrimary)
                    if let message {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(Color.naviTextSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            actions()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .astraPlate(radius: AstraGlass.Radius.tile, tint: tint)
    }
}

extension AstraNotice where Actions == EmptyView {
    init(_ title: String, message: String? = nil, symbol: String, tint: Color = .astraInfo) {
        self.init(title, message: message, symbol: symbol, tint: tint) { EmptyView() }
    }
}

/// Pusty stan ekranu lub sekcji.
struct AstraEmptyState<Actions: View>: View {
    let title: String
    let message: String
    let symbol: String
    var tint: Color = .accentColor
    @ViewBuilder var actions: () -> Actions

    init(_ title: String, message: String, symbol: String, tint: Color = .accentColor,
         @ViewBuilder actions: @escaping () -> Actions) {
        self.title = title
        self.message = message
        self.symbol = symbol
        self.tint = tint
        self.actions = actions
    }

    var body: some View {
        VStack(spacing: 14) {
            AstraIconTile(symbol: symbol, tint: tint, size: 68)
            VStack(spacing: 5) {
                Text(title).font(.title3.weight(.bold)).foregroundStyle(Color.naviTextPrimary)
                Text(message).font(.subheadline).foregroundStyle(Color.naviTextSecondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            actions()
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

extension AstraEmptyState where Actions == EmptyView {
    init(_ title: String, message: String, symbol: String, tint: Color = .accentColor) {
        self.init(title, message: message, symbol: symbol, tint: tint) { EmptyView() }
    }
}

/// Ładowanie danych na płytce.
struct AstraLoadingRow: View {
    let title: String

    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(title).font(.subheadline).foregroundStyle(Color.naviTextSecondary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .astraPlate()
        .accessibilityElement(children: .combine)
    }
}
