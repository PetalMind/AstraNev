import SwiftUI

/// Wybór punktu na środku mapy: pinezka, szklany nagłówek i karta potwierdzenia.
struct AstraMapPointPicker: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let pinSymbol: String
    let address: String?
    let hasPoint: Bool
    let confirmTitle: String
    let confirmSymbol: String
    let onBack: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                pin
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 10) {
                            Button(action: onBack) { AstraFloatingLabel(symbol: "chevron.left") }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Wstecz")
                            Text(title)
                                .font(.headline)
                                .foregroundStyle(Color.naviTextPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, 18)
                                .frame(minHeight: 48)
                                .astraGlass(Capsule())
                                .accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 0)
                        }
                    }

                    Spacer(minLength: 0)

                    VStack(alignment: .leading, spacing: 16) {
                        AstraRow(address ?? "Przesuń mapę pod pinezkę",
                                 subtitle: hasPoint ? "Punkt pod pinezką na środku mapy" : nil,
                                 symbol: address == nil ? "location.magnifyingglass" : "mappin.and.ellipse") {
                            EmptyView()
                        }
                        .animation(reduceMotion ? nil : AstraGlass.snappy, value: address)
                        AstraActionButton(confirmTitle, symbol: confirmSymbol, action: onConfirm)
                            .disabled(!hasPoint)
                    }
                    .padding(18)
                    .astraPanel(radius: AstraGlass.Radius.sheet)
                    .frame(maxWidth: 560)
                }
                .padding(.horizontal, 14)
                .padding(.top, geometry.safeAreaInsets.top + 8)
                .padding(.bottom, max(14, geometry.safeAreaInsets.bottom))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .ignoresSafeArea()
    }

    private var pin: some View {
        VStack(spacing: 0) {
            Image(systemName: pinSymbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color.astraOnAccent)
                .frame(width: 50, height: 50)
                .background(Color.accentColor.gradient, in: Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 3))
            Capsule().fill(.white).frame(width: 3, height: 14)
            Circle().fill(Color.accentColor).frame(width: 7, height: 7)
        }
        .shadow(color: .black.opacity(0.28), radius: 6, y: 3)
        // Czubek pinezki, a nie jej środek, wskazuje punkt na mapie.
        .offset(y: -32)
        .accessibilityHidden(true)
    }
}

/// Numer linii komunikacji miejskiej w kolorze przewoźnika.
struct AstraLineBadge: View {
    let line: String
    let color: Color
    var symbol: String?
    var large = false

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(line).monospacedDigit().lineLimit(1)
        }
        .font(large ? .headline.weight(.bold) : .footnote.weight(.bold))
        .foregroundStyle(.white)
        .padding(.horizontal, large ? 12 : 9)
        .frame(minWidth: large ? 46 : 36, minHeight: large ? 34 : 26)
        .background(color.gradient, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
    }
}
