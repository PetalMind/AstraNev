#if os(iOS)
import MapLibre
import UIKit

/// Wyróżniony przystanek: wybrany, na trasie, następny albo miejsce wysiadania.
/// Tarcza jest tym samym obrazem, którego używa warstwa pozostałych przystanków.
@MainActor
final class TransitStopAnnotationView: MLNAnnotationView {
    static let reuseID = "transit-stop"
    private static let pulseKey = "transit-active-stop-pulse"
    private let picture = UIImageView()
    private let badge = UILabel()
    private let nameLabel = UILabel()

    private func prepare() {
        guard picture.superview == nil else { return }
        badge.text = "WYSIĄDŹ"
        badge.font = .systemFont(ofSize: 10, weight: .bold)
        nameLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingTail
        for label in [badge, nameLabel] {
            label.textAlignment = .center
            label.layer.cornerRadius = 7
            label.clipsToBounds = true
        }
        [picture, badge, nameLabel].forEach(addSubview)
        isAccessibilityElement = true
        accessibilityLanguage = "pl-PL"
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        picture.layer.removeAnimation(forKey: Self.pulseKey)
    }

    func show(_ presentation: TransitStopMapPresentation, stop: TransitStop, dark: Bool) {
        prepare()
        let hex = Self.colorHex(for: presentation, dark: dark)
        let image = MapMarkerAppearance.stop(modes: presentation.modes, size: CGFloat(presentation.markerSize),
                                             hex: hex, dark: dark, highlighted: presentation.isHighlighted)
        picture.image = image
        let surface = UIColor(naviHex: PlacePOIMapPalette.backgroundHex(dark: dark))
        nameLabel.isHidden = presentation.name == nil
        nameLabel.text = presentation.name
        nameLabel.textColor = UIColor(naviHex: dark ? NaviAstraColorPalette.mapLabelNight : NaviAstraColorPalette.mapLabelDay)
        nameLabel.backgroundColor = surface.withAlphaComponent(0.94)
        badge.isHidden = !presentation.showsAlightingBadge
        badge.backgroundColor = UIColor(naviHex: hex)
        badge.textColor = MapMarkerAppearance.contentColor(on: hex)

        let nameSize = nameLabel.isHidden ? .zero
            : CGSize(width: min(170, ceil(nameLabel.intrinsicContentSize.width) + 12), height: 17)
        let badgeSize = badge.isHidden ? .zero
            : CGSize(width: ceil(badge.intrinsicContentSize.width) + 12, height: 16)
        let width = max(image.size.width, nameSize.width, badgeSize.width)
        let height = image.size.height + badgeSize.height + nameSize.height
            + (badge.isHidden || nameLabel.isHidden ? 0 : 2)
        frame = CGRect(x: 0, y: 0, width: width, height: height)
        // Środek tarczy pozostaje w miejscu przystanku, niezależnie od podpisu.
        centerOffset = CGVector(dx: 0, dy: (height - image.size.height) / 2)
        picture.bounds = CGRect(origin: .zero, size: image.size)
        picture.center = CGPoint(x: width / 2, y: image.size.height / 2)
        var y = image.size.height
        if !badge.isHidden {
            badge.frame = CGRect(x: (width - badgeSize.width) / 2, y: y, width: badgeSize.width, height: badgeSize.height)
            y += badgeSize.height + 2
        }
        nameLabel.frame = CGRect(x: (width - nameSize.width) / 2, y: y, width: nameSize.width, height: nameSize.height)

        alpha = CGFloat(presentation.opacity)
        layer.zPosition = presentation.isAlighting || presentation.isSelected ? 2 : presentation.isActive ? 1 : 0
        setPulsing(presentation.isActive && !presentation.isAlighting)
        accessibilityLabel = presentation.accessibilityLabel(stopName: stop.name)
        accessibilityValue = stop.lines.isEmpty ? nil : "Linie: " + stop.lines.prefix(5).joined(separator: ", ")
    }

    static func colorHex(for presentation: TransitStopMapPresentation, dark: Bool) -> UInt32 {
        if presentation.isAlighting || (presentation.isSelected && !presentation.isActive) {
            return dark ? NaviAstraColorPalette.brandPrimaryNight : NaviAstraColorPalette.brandPrimaryDay
        }
        if presentation.isActive || presentation.isOnRoute {
            return dark ? NaviAstraColorPalette.navigationActiveNight : NaviAstraColorPalette.navigationActiveDay
        }
        return PlacePOIMapMarkerKind.transit.colorHex(dark: dark)
    }

    /// Animacja samej skali nie przelicza cienia w każdej klatce.
    private func setPulsing(_ pulsing: Bool) {
        guard pulsing, !UIAccessibility.isReduceMotionEnabled else {
            picture.layer.removeAnimation(forKey: Self.pulseKey)
            return
        }
        guard picture.layer.animation(forKey: Self.pulseKey) == nil else { return }
        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.fromValue = 1
        pulse.toValue = 1.1
        pulse.duration = 1.4
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        pulse.isRemovedOnCompletion = false
        picture.layer.add(pulse, forKey: Self.pulseKey)
    }
}
#endif
