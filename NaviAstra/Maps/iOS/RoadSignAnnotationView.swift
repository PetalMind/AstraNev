#if os(iOS)
import MapLibre
import SwiftUI
import UIKit

/// Obrazy znaków powstają raz i służą wszystkim znacznikom oraz tarczom 3D.
@MainActor
enum RoadSignImages {
    private struct Key: Hashable {
        let symbol: RoadSignSymbol
        let size: CGFloat
        let scale: CGFloat
    }

    private static var images: [Key: UIImage] = [:]

    /// Obraz ma po 4 punkty zapasu na cień z każdej strony.
    static func image(_ symbol: RoadSignSymbol, size: CGFloat, scale: CGFloat = 3) -> UIImage? {
        let key = Key(symbol: symbol, size: size, scale: scale)
        if let image = images[key] { return image }
        let renderer = ImageRenderer(content: RoadSignView(symbol: symbol, size: size))
        renderer.scale = scale
        guard let image = renderer.uiImage else { return nil }
        // Wartości limitów są dowolne, dlatego zbiór ma górną granicę.
        if images.count >= 160 { images.removeAll() }
        images[key] = image
        return image
    }
}

/// Znaki z jednego miejsca stoją jeden pod drugim, jak na słupku. Licznik oznacza pozostałe punkty grupy.
@MainActor
final class RoadSignAnnotationView: MLNAnnotationView {
    static let reuseID = "road-sign"
    private static let visibleSigns = 2
    private let pole = UIView()
    private let pictures = (0..<RoadSignAnnotationView.visibleSigns).map { _ in UIImageView() }
    private let badge = UILabel()

    private func prepare() {
        guard pole.superview == nil else { return }
        pole.isUserInteractionEnabled = false
        addSubview(pole)
        pictures.forEach(pole.addSubview)
        badge.textAlignment = .center
        badge.textColor = .white
        badge.font = .systemFont(ofSize: 10, weight: .bold)
        badge.backgroundColor = UIColor(naviHex: 0x17212B)
        badge.layer.borderColor = UIColor.white.cgColor
        badge.layer.borderWidth = 1
        badge.layer.cornerRadius = 8
        badge.clipsToBounds = true
        pole.addSubview(badge)
        isAccessibilityElement = true
        accessibilityLanguage = "pl-PL"
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        pole.transform = .identity
    }

    func show(_ signs: [RoadSignSymbol], groupCount: Int, navigating: Bool, directionUncertain: Bool) {
        prepare()
        var seen: Set<RoadSignSymbol> = []
        let shown = signs.sorted { $0.prominence > $1.prominence }.filter { seen.insert($0).inserted }
            .prefix(Self.visibleSigns)
        let images = shown.compactMap { RoadSignImages.image($0, size: $0.displaySize(isNavigating: navigating)) }
        // Zapasy na cień sąsiednich znaków zachodzą na siebie, więc tarcze dzielą 2 punkty.
        let overlap: CGFloat = 6
        let height = images.reduce(0) { $0 + $1.size.height } - overlap * CGFloat(max(0, images.count - 1))
        let width = images.map(\.size.width).max() ?? 0
        frame = CGRect(x: 0, y: 0, width: max(44, width), height: max(44, height))
        pole.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        pole.center = CGPoint(x: bounds.midX, y: bounds.midY)
        var y: CGFloat = 0
        for (index, picture) in pictures.enumerated() {
            picture.isHidden = index >= images.count
            guard index < images.count else { continue }
            let image = images[index]
            picture.image = image
            picture.frame = CGRect(x: (width - image.size.width) / 2, y: y,
                                   width: image.size.width, height: image.size.height)
            y += image.size.height - overlap
        }
        let hidden = groupCount - images.count
        badge.isHidden = hidden <= 0
        if hidden > 0 {
            badge.text = "+\(hidden)"
            let badgeWidth: CGFloat = hidden > 9 ? 26 : 20
            badge.frame = CGRect(x: width - badgeWidth / 2 - 4, y: -4, width: badgeWidth, height: 16)
        }
        pole.alpha = directionUncertain ? 0.66 : 1
    }

    func setEmphasized(_ emphasized: Bool) {
        let transform = emphasized ? CGAffineTransform(scaleX: 1.3, y: 1.3) : .identity
        guard !UIAccessibility.isReduceMotionEnabled else {
            pole.transform = transform
            return
        }
        UIView.animate(withDuration: 0.24, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0.3,
                       options: [.beginFromCurrentState]) { self.pole.transform = transform }
    }
}
#endif
