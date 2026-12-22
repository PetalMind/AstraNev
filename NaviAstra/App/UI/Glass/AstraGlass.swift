import SwiftUI

/// Tokeny języka „Astra Glass”.
///
/// Interfejs ma dwie warstwy:
/// 1. **Szkło pływające** (`astraGlass`) — prawdziwe Liquid Glass dla kontrolek i paneli nad mapą.
/// 2. **Płytka** (`astraPlate`) — półprzezroczysta treść leżąca na szkle lub na tle ekranu.
///
/// Szkła nie nakłada się na szkło: wewnątrz panelu używamy płytek i wypełnień koloru.
nonisolated enum AstraGlass {
    enum Radius {
        static let sheet: CGFloat = 34
        static let card: CGFloat = 26
        static let tile: CGFloat = 20
        static let small: CGFloat = 14
    }

    enum Space {
        static let hairline: CGFloat = 4
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let large: CGFloat = 16
        static let section: CGFloat = 26
    }

    /// Minimalny cel dotyku.
    static let target: CGFloat = 44
    /// Szerokość kolumny wygodnej do czytania na iPadzie.
    static let readableWidth: CGFloat = 680

    static let spring: Animation = .spring(response: 0.38, dampingFraction: 0.86)
    static let snappy: Animation = .snappy(duration: 0.26)
}

extension Color {
    /// Treść na wypełnieniu kolorem akcentu; w nocy akcent jest jasny, więc tekst musi być ciemny.
    static var astraOnAccent: Color { astraAdaptive(light: 0xFFFFFF, dark: 0x1B0B30) }
    /// Nieprzezroczysta powierzchnia zastępująca szkło przy ograniczeniu przezroczystości.
    static var astraSolidSurface: Color { astraAdaptive(light: 0xFFFFFF, dark: 0x131B26) }
    /// Tło ekranów pełnych.
    static var astraCanvas: Color { astraAdaptive(light: 0xEDF0F6, dark: 0x090E16) }

    static var astraRoute: Color {
        astraAdaptive(light: NaviAstraColorPalette.navigationActiveDay,
                      dark: NaviAstraColorPalette.navigationActiveNight)
    }
    static var astraLocation: Color {
        astraAdaptive(light: NaviAstraColorPalette.userLocationDay,
                      dark: NaviAstraColorPalette.userLocationNight)
    }
    static var astraSuccess: Color { Color(naviHex: NaviAstraColorPalette.success) }
    static var astraWarning: Color { Color(naviHex: NaviAstraColorPalette.warning) }
    static var astraDanger: Color { Color(naviHex: NaviAstraColorPalette.danger) }
    static var astraInfo: Color { Color(naviHex: NaviAstraColorPalette.info) }

    private static func astraAdaptive(light: UInt32, dark: UInt32) -> Color {
        naviAdaptive(day: light, night: dark, name: "AstraGlass.\(light)-\(dark)")
    }
}

// MARK: - Warstwa pływająca

/// Liquid Glass z nieprzezroczystym zamiennikiem dla ustawień dostępności.
struct AstraGlassSurface<Surface: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let shape: Surface
    var tint: Color?
    var interactive = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content
                .background(tint ?? .clear, in: shape)
                .background(Color.astraSolidSurface, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.28), lineWidth: 1))
        } else {
            content.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        }
    }
}

/// Szkło paneli z krytycznym tekstem: delikatnie przyciemnione lub rozjaśnione względem mapy.
struct AstraPanelSurface<Surface: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let shape: Surface
    /// 0 oznacza czyste szkło, 1 niemal nieprzezroczystą powierzchnię.
    var density: Double = 0.45

    func body(content: Content) -> some View {
        content.modifier(AstraGlassSurface(
            shape: shape,
            tint: (colorScheme == .dark ? Color(naviHex: NaviAstraColorPalette.navigationSurface) : .white)
                .opacity(density)))
    }
}

// MARK: - Warstwa treści

/// Płytka treści: jasne, półprzezroczyste wypełnienie z refleksem na krawędzi.
struct AstraPlateSurface<Surface: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme
    let shape: Surface
    var tint: Color?
    var selected = false

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(AstraPlateFill.color(dark: colorScheme == .dark, solid: isSolid))
                    if let tint { shape.fill(tint.opacity(selected ? 0.24 : 0.12)) }
                }
            }
            .overlay {
                shape.strokeBorder(rim, lineWidth: selected ? 1.5 : 1)
                    .allowsHitTesting(false)
            }
    }

    private var isSolid: Bool { reduceTransparency || contrast == .increased }

    private var rim: AnyShapeStyle {
        if selected { return AnyShapeStyle((tint ?? .accentColor).opacity(0.85)) }
        if isSolid { return AnyShapeStyle(Color.primary.opacity(0.28)) }
        let dark = colorScheme == .dark
        return AnyShapeStyle(LinearGradient(
            colors: [.white.opacity(dark ? 0.24 : 0.95), .white.opacity(dark ? 0.04 : 0.3),
                     .white.opacity(dark ? 0.12 : 0.65)],
            startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

enum AstraPlateFill {
    static func color(dark: Bool, solid: Bool) -> Color {
        if solid { return .astraSolidSurface }
        return .white.opacity(dark ? 0.075 : 0.55)
    }
}

/// Tło wierszy w `List` i `Form`.
struct AstraRowPlate: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        AstraPlateFill.color(dark: colorScheme == .dark,
                             solid: reduceTransparency || contrast == .increased)
    }
}

/// Tło ekranu: spokojne światło w kolorach marki, na którym czytelnie pracują płytki.
struct AstraBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    var tint: Color = .accentColor

    var body: some View {
        ZStack {
            Color.astraCanvas
            if !reduceTransparency {
                RadialGradient(colors: [tint.opacity(strength), .clear],
                               center: UnitPoint(x: 0.05, y: 0), startRadius: 0, endRadius: 460)
                RadialGradient(colors: [Color.astraRoute.opacity(strength * 0.8), .clear],
                               center: UnitPoint(x: 1.05, y: 0.42), startRadius: 0, endRadius: 420)
                RadialGradient(colors: [Color(naviHex: NaviAstraColorPalette.cyclingRouteNight).opacity(strength * 0.5), .clear],
                               center: UnitPoint(x: 0.1, y: 1.05), startRadius: 0, endRadius: 400)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var strength: Double { colorScheme == .dark ? 0.3 : 0.2 }
}

// MARK: - Skróty

extension View {
    /// Szkło pływające nad mapą.
    func astraGlass(_ shape: some InsettableShape = Capsule(), tint: Color? = nil,
                    interactive: Bool = false) -> some View {
        modifier(AstraGlassSurface(shape: shape, tint: tint, interactive: interactive))
    }

    /// Zaokrąglony panel szklany z krytyczną treścią.
    func astraPanel(radius: CGFloat = AstraGlass.Radius.card, density: Double = 0.45) -> some View {
        modifier(AstraPanelSurface(shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                                   density: density))
    }

    /// Płytka treści wewnątrz panelu lub ekranu.
    func astraPlate(radius: CGFloat = AstraGlass.Radius.tile, tint: Color? = nil,
                    selected: Bool = false) -> some View {
        modifier(AstraPlateSurface(shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                                   tint: tint, selected: selected))
    }

    func astraPlate(in shape: some InsettableShape, tint: Color? = nil, selected: Bool = false) -> some View {
        modifier(AstraPlateSurface(shape: shape, tint: tint, selected: selected))
    }

    /// Karta z typowym odstępem treści.
    func astraCard(padding: CGFloat = AstraGlass.Space.large, radius: CGFloat = AstraGlass.Radius.card,
                   tint: Color? = nil) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .astraPlate(radius: radius, tint: tint)
    }

    /// Wiersze listy na szklanych płytkach. Stosuj do sekcji lub grupy wewnątrz `List`/`Form`.
    func astraRows() -> some View {
        listRowBackground(AstraRowPlate())
            .listRowSeparatorTint(Color.primary.opacity(0.12))
    }

    /// Pełny ekran: tło ze światłem, przezroczysta lista i miękkie krawędzie przewijania.
    func astraScreen(tint: Color = .accentColor) -> some View {
        scrollContentBackground(.hidden)
            .background { AstraBackdrop(tint: tint) }
            .scrollEdgeEffectStyle(.soft, for: .all)
    }

    /// Treść arkusza o częściowej wysokości: tłem jest systemowe szkło arkusza.
    func astraSheet() -> some View {
        scrollContentBackground(.hidden)
#if os(iOS)
            .containerBackground(.clear, for: .navigation)
#endif
            .scrollEdgeEffectStyle(.soft, for: .all)
    }

    /// Kolumna czytelnej szerokości, wyśrodkowana na iPadzie.
    func astraReadableColumn() -> some View {
        frame(maxWidth: AstraGlass.readableWidth).frame(maxWidth: .infinity)
    }
}
