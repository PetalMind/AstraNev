#if os(iOS)
import MapLibre
import UIKit

/// Jeden wygląd znaczników mapy: tarcza, neutralna obwódka, miękki cień i symbol
/// w proporcjach zaprojektowanych przez Apple. Korzystają z niego punkty na kaflach,
/// wyniki wyszukiwania, początek i cel trasy, zamknięcie drogi, logotypy sklepów i przystanki.
@MainActor
enum MapMarkerAppearance {
    /// Obraz mieści także cień, dlatego jest większy od tarczy.
    static let canvas: CGFloat = 40
    static let disc: CGFloat = 34
    static let rim: CGFloat = 2
    private static let glyphBox: CGFloat = 18
    private static let middle = CGPoint(x: canvas / 2, y: canvas / 2)

    struct Marker {
        let name: String
        let symbol: String
        let day: UInt32
        let night: UInt32

        func hex(dark: Bool) -> UInt32 { dark ? night : day }
    }

    private static let cache = NSCache<NSString, UIImage>()

    /// Symbol jest biały na ciemnej tarczy i ciemny na jasnej, niezależnie od źródła koloru.
    static func contentColor(on hex: UInt32) -> UIColor {
        func linear(_ shift: UInt32) -> Double {
            let value = Double((hex >> shift) & 255) / 255
            return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
        return luminance > 0.3 ? UIColor(naviHex: 0x17212B) : .white
    }

    static func badge(symbol: String, hex: UInt32, dark: Bool) -> UIImage {
        cached("\(symbol)-\(hex)-\(dark)") {
            raster(CGSize(width: canvas, height: canvas)) { context in
                drawDisc(in: context, fill: UIColor(naviHex: hex),
                         rim: UIColor(naviHex: PlacePOIMapPalette.backgroundHex(dark: dark)), dark: dark)
                drawGlyph(symbol, color: contentColor(on: hex), box: glyphBox, center: middle)
            }
        }
    }

    /// Numer wyniku wyszukiwania albo litera początku trasy.
    static func badge(text: String, hex: UInt32, dark: Bool) -> UIImage {
        cached("text-\(text)-\(hex)-\(dark)") {
            raster(CGSize(width: canvas, height: canvas)) { context in
                drawDisc(in: context, fill: UIColor(naviHex: hex),
                         rim: UIColor(naviHex: PlacePOIMapPalette.backgroundHex(dark: dark)), dark: dark)
                let label = NSAttributedString(string: text, attributes: [
                    .font: UIFont.systemFont(ofSize: text.count > 2 ? 12 : 16, weight: .bold),
                    .foregroundColor: contentColor(on: hex)
                ])
                let size = label.size()
                label.draw(at: CGPoint(x: (canvas - size.width) / 2, y: (canvas - size.height) / 2))
            }
        }
    }

    /// Znaki towarowe zachowują białe tło w dzień i w nocy.
    static func badge(logo: UIImage) -> UIImage {
        raster(CGSize(width: canvas, height: canvas)) { context in
            drawDisc(in: context, fill: .white, rim: UIColor(naviHex: 0xD6DEE6), dark: false)
            draw(logo, box: 22, center: middle)
        }
    }

    /// Przystanek jest zaokrąglonym kwadratem, więc odróżnia się od okrągłych miejsc.
    /// Kilka środków transportu poszerza tarczę; każdy ma własny symbol, a metro literę M.
    /// Przystanek wyróżniony ma dodatkowy pierścień, więc nie rozpoznaje się go tylko po barwie.
    static func stop(modes: [TransitStopMode], size: CGFloat, hex: UInt32, dark: Bool,
                     highlighted: Bool = false) -> UIImage {
        let names = modes.map(\.rawValue).joined(separator: "-")
        return cached("stop-\(names)-\(size)-\(hex)-\(dark)-\(highlighted)") {
            let glyph = modes.count > 1 ? size * 0.5 : size * 0.6
            let width = modes.count > 1 ? CGFloat(modes.count) * (glyph + 2) + size * 0.32 : size
            // Miejsce na cień, a przy wyróżnieniu także na pierścień.
            let ring: CGFloat = highlighted ? 2.5 : 0
            let inset = 4 + ring
            return raster(CGSize(width: width + inset * 2, height: size + inset * 2)) { context in
                let outer = CGRect(x: inset, y: inset, width: width, height: size)
                let radius = size * 0.3
                context.saveGState()
                context.setShadow(offset: CGSize(width: 0, height: 1), blur: 2,
                                  color: UIColor.black.withAlphaComponent(dark ? 0.5 : 0.28).cgColor)
                let rimColor = UIColor(naviHex: PlacePOIMapPalette.backgroundHex(dark: dark))
                (highlighted ? UIColor(naviHex: hex) : rimColor).setFill()
                UIBezierPath(roundedRect: outer.insetBy(dx: -ring, dy: -ring), cornerRadius: radius + ring).fill()
                context.restoreGState()
                rimColor.setFill()
                UIBezierPath(roundedRect: outer, cornerRadius: radius).fill()
                UIColor(naviHex: hex).setFill()
                UIBezierPath(roundedRect: outer.insetBy(dx: 1.5, dy: 1.5), cornerRadius: radius - 1.5).fill()
                let step = glyph + 2
                let start = outer.midX - step * CGFloat(modes.count - 1) / 2
                for (index, mode) in modes.enumerated() {
                    let center = CGPoint(x: start + step * CGFloat(index), y: outer.midY)
                    if mode == .metro {
                        let letter = NSAttributedString(string: "M", attributes: [
                            .font: UIFont.systemFont(ofSize: glyph, weight: .heavy),
                            .foregroundColor: contentColor(on: hex)
                        ])
                        let bounds = letter.size()
                        letter.draw(at: CGPoint(x: center.x - bounds.width / 2, y: center.y - bounds.height / 2))
                    } else {
                        drawGlyph(mode.symbolName, color: contentColor(on: hex), box: glyph, center: center)
                    }
                }
            }
        }
    }

    /// Mały symbol wyposażenia ulicy lub nawierzchni, bez tarczy. Obrys oddziela go od podłoża.
    static func plainSymbol(_ symbol: String, hex: UInt32, halo: UInt32?) -> UIImage {
        raster(CGSize(width: 24, height: 24)) { _ in
            if let halo {
                for step in 0..<8 {
                    let angle = Double(step) * .pi / 4
                    drawGlyph(symbol, color: UIColor(naviHex: halo), box: 19,
                              center: CGPoint(x: 12 + cos(angle) * 1.4, y: 12 + sin(angle) * 1.4))
                }
            }
            drawGlyph(symbol, color: UIColor(naviHex: hex), box: 19, center: CGPoint(x: 12, y: 12))
        }
    }

    /// Obwódka i cień widoków, których rozmiar zależy od treści: linii, zdarzeń i przystanków.
    static func frame(_ layer: CALayer, border: UIColor = .white, width: CGFloat = 1.5) {
        layer.borderColor = border.cgColor
        layer.borderWidth = width
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.24
        layer.shadowRadius = 2.5
        layer.shadowOffset = CGSize(width: 0, height: 1)
    }

    private static func cached(_ key: String, make: () -> UIImage) -> UIImage {
        if let image = cache.object(forKey: key as NSString) { return image }
        let image = make()
        cache.setObject(image, forKey: key as NSString)
        return image
    }

    private static func raster(_ size: CGSize, draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }
    }

    private static func drawDisc(in context: CGContext, fill: UIColor, rim rimColor: UIColor, dark: Bool) {
        let outer = CGRect(x: (canvas - disc) / 2, y: (canvas - disc) / 2, width: disc, height: disc)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 1), blur: 2,
                          color: UIColor.black.withAlphaComponent(dark ? 0.5 : 0.28).cgColor)
        context.setFillColor(rimColor.cgColor)
        context.fillEllipse(in: outer)
        context.restoreGState()
        context.setFillColor(fill.cgColor)
        context.fillEllipse(in: outer.insetBy(dx: rim, dy: rim))
    }

    private static func drawGlyph(_ symbol: String, color: UIColor, box: CGFloat, center: CGPoint) {
        let configuration = UIImage.SymbolConfiguration(pointSize: box, weight: .semibold)
        guard let glyph = UIImage(systemName: symbol, withConfiguration: configuration)
                ?? UIImage(systemName: PlacePOIMapMarkerKind.generic.symbolName, withConfiguration: configuration) else { return }
        draw(glyph.withTintColor(color, renderingMode: .alwaysOriginal), box: box, center: center)
    }

    /// Dopasowanie zachowuje proporcje; kwadratowy obszar rozciągał wcześniej sylwetki sportowców.
    private static func draw(_ image: UIImage, box: CGFloat, center: CGPoint) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        let scale = box / max(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                              width: size.width, height: size.height))
    }
}

/// Natywny znacznik z tym samym obrazem co punkty rysowane przez mapę.
@MainActor
final class MapMarkerAnnotationView: MLNAnnotationView {
    private let picture = UIImageView()

    func show(_ image: UIImage) {
        if picture.superview == nil {
            frame = CGRect(x: 0, y: 0, width: MapMarkerAppearance.canvas, height: MapMarkerAppearance.canvas)
            picture.frame = bounds
            picture.contentMode = .scaleAspectFit
            addSubview(picture)
            isAccessibilityElement = true
        }
        if picture.image !== image { picture.image = image }
    }

    /// Delikatne powiększenie zawartości nie zmienia położenia widoku na mapie.
    func pulse() {
        picture.transform = CGAffineTransform(scaleX: 0.78, y: 0.78)
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.72,
                       initialSpringVelocity: 0.4, options: [.beginFromCurrentState]) {
            self.picture.transform = .identity
        }
    }
}
#endif
