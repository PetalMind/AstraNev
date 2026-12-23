#if os(iOS)
import MapLibre
import UIKit

/// Jeden wygląd znaczników mapy: tarcza, neutralna obwódka, miękki cień i symbol
/// w proporcjach zaprojektowanych przez Apple. Korzystają z niego punkty na kaflach,
/// wyniki wyszukiwania, początek i cel trasy, zamknięcie drogi oraz logotypy sklepów.
@MainActor
enum MapMarkerAppearance {
    /// Obraz mieści także cień, dlatego jest większy od tarczy.
    static let canvas: CGFloat = 40
    static let disc: CGFloat = 34
    static let rim: CGFloat = 2
    private static let glyphBox: CGFloat = 18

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
            raster(size: canvas) { context in
                drawDisc(in: context, fill: UIColor(naviHex: hex),
                         rim: UIColor(naviHex: PlacePOIMapPalette.backgroundHex(dark: dark)), dark: dark)
                drawGlyph(symbol, color: contentColor(on: hex), box: glyphBox, canvas: canvas)
            }
        }
    }

    /// Numer wyniku wyszukiwania albo litera początku trasy.
    static func badge(text: String, hex: UInt32, dark: Bool) -> UIImage {
        cached("text-\(text)-\(hex)-\(dark)") {
            raster(size: canvas) { context in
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
        raster(size: canvas) { context in
            drawDisc(in: context, fill: .white, rim: UIColor(naviHex: 0xD6DEE6), dark: false)
            draw(logo, box: 22, canvas: canvas)
        }
    }

    /// Mały symbol wyposażenia ulicy lub nawierzchni, bez tarczy. Obrys oddziela go od podłoża.
    static func plainSymbol(_ symbol: String, hex: UInt32, halo: UInt32?) -> UIImage {
        raster(size: 24) { _ in
            if let halo {
                for step in 0..<8 {
                    let angle = Double(step) * .pi / 4
                    drawGlyph(symbol, color: UIColor(naviHex: halo), box: 19, canvas: 24,
                              offset: CGPoint(x: cos(angle) * 1.4, y: sin(angle) * 1.4))
                }
            }
            drawGlyph(symbol, color: UIColor(naviHex: hex), box: 19, canvas: 24)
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

    private static func raster(size: CGFloat, draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { draw($0.cgContext) }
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

    private static func drawGlyph(_ symbol: String, color: UIColor, box: CGFloat, canvas: CGFloat,
                                  offset: CGPoint = .zero) {
        let configuration = UIImage.SymbolConfiguration(pointSize: box, weight: .semibold)
        guard let glyph = UIImage(systemName: symbol, withConfiguration: configuration)
                ?? UIImage(systemName: PlacePOIMapMarkerKind.generic.symbolName, withConfiguration: configuration) else { return }
        draw(glyph.withTintColor(color, renderingMode: .alwaysOriginal), box: box, canvas: canvas, offset: offset)
    }

    /// Dopasowanie zachowuje proporcje; kwadratowy obszar rozciągał wcześniej sylwetki sportowców.
    private static func draw(_ image: UIImage, box: CGFloat, canvas: CGFloat, offset: CGPoint = .zero) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        let scale = box / max(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: CGRect(x: (canvas - size.width) / 2 + offset.x, y: (canvas - size.height) / 2 + offset.y,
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
