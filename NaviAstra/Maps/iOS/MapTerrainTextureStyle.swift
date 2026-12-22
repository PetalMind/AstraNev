#if os(iOS)
import CoreGraphics
import Foundation
import MapLibre
import OSLog
import UIKit

/// Seamless low-poly patterns, toned for cartography rather than lit PBR materials.
/// All surfaces use provider polygons; no geometry or material survey is inferred.
@MainActor
enum MapTerrainTextureStyle {
    typealias Material = MapTerrainPattern.Material

    static let prefix = MapEnvironmentStyle.prefix + "terrain-"
    private static var images: [String: UIImage] = [:]
    private static let logger = Logger(subsystem: "NaviAstra", category: "TerrainTextures")

    static func imageName(_ material: Material, dark: Bool) -> String {
        prefix + material.rawValue + (dark ? "-night" : "-day")
    }

    /// Prepare each 256 px tile only once, including across style reloads.
    /// Geometry and bounded flat tones stay identical across style reloads.
    static func image(_ material: Material, dark: Bool) -> UIImage? {
        let name = imageName(material, dark: dark)
        if let cached = images[name] { return cached }
        guard let source = MapTerrainPattern.image(material, dark: dark) else {
            logger.error("Nie udało się przygotować wzoru terenu: \(material.rawValue, privacy: .public). Pozostaje podstawowy wygląd mapy.")
            return nil
        }
        let result = UIImage(cgImage: source, scale: 1, orientation: .up)
        images[name] = result
        return result
    }

    // MARK: - Woda, trawa i korony

    static func natureName(_ material: MapNaturePattern.Material, dark: Bool) -> String {
        let name = switch material {
        case .water: "water"
        case .grass: "grass"
        case .canopy(let leaf): "canopy-" + leaf.rawValue
        }
        return prefix + name + (dark ? "-night" : "-day")
    }

    /// Nieznany typ liści zachowuje neutralną koronę.
    static func canopyPattern(dark: Bool) -> NSExpression {
        NSExpression(mglJSONObject: ["match", ["get", "leaf_type"],
            "needleleaved", natureName(.canopy(.needleleaved), dark: dark),
            "mixed", natureName(.canopy(.mixed), dark: dark),
            natureName(.canopy(.neutral), dark: dark)])
    }

    /// Piksele powstają raz na uruchomienie, równolegle, a obrazy są wspólne dla kolejnych stylów.
    private static func installNatureImages(in style: MLNStyle) {
        let materials: [MapNaturePattern.Material] = [.water, .grass]
            + MapNaturePattern.Leaf.allCases.map { .canopy($0) }
        let variants = materials.flatMap { material in [false, true].map { (material: material, dark: $0) } }
        let missing = variants.filter { images[natureName($0.material, dark: $0.dark)] == nil }
        if !missing.isEmpty {
            for (variant, pixels) in zip(missing, MapNaturePattern.pixels(missing)) {
                let name = natureName(variant.material, dark: variant.dark)
                let size = MapNaturePattern.size(variant.material)
                guard let provider = CGDataProvider(data: Data(pixels) as CFData),
                      let source = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                          bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
                    logger.error("Nie udało się przygotować wzoru: \(name, privacy: .public). Pozostaje kolor podłoża.")
                    continue
                }
                images[name] = UIImage(cgImage: source, scale: 2, orientation: .up)
            }
        }
        for variant in variants {
            let name = natureName(variant.material, dark: variant.dark)
            if let image = images[name] { style.setImage(image, forName: name) }
        }
    }

    static func configure(in style: MLNStyle) {
        installNatureImages(in: style)
        for material in [Material.forestGround, .sand, .rock, .asphalt] {
            for dark in [false, true] {
                if let image = image(material, dark: dark) {
                    style.setImage(image, forName: imageName(material, dark: dark))
                }
            }
        }
        let landscape = style.layers.first {
            guard $0 is MLNFillStyleLayer || $0 is MLNLineStyleLayer,
                  let vector = $0 as? MLNVectorStyleLayer else { return false }
            return vector.sourceLayerIdentifier == "water" || vector.sourceLayerIdentifier == "waterway"
        }
        if let source = style.source(withIdentifier: "openmaptiles"), let landscape {
            for (material, predicate): (Material, NSPredicate) in [
                (.sand, NSPredicate(format: "class == %@ OR subclass IN %@", "sand", ["sand", "beach", "dune"])),
                (.rock, NSPredicate(format: "class == %@ OR subclass IN %@", "rock", ["bare_rock", "scree"]))
            ] {
                install(material, in: style, source: source, sourceLayer: "landcover", predicate: predicate,
                        minimumZoom: 14, below: landscape)
            }
        }
        let planet = style.source(withIdentifier: MapTilerEnvironmentStyle.sourceID)
        let base = style.source(withIdentifier: "openmaptiles")
        if let source = planet ?? base, let landscape {
            let canopyID = planet == nil ? "naviastra-forest-tree-pattern"
                : MapEnvironmentStyle.prefix + "planet-wood-pattern"
            let canopy = style.layer(withIdentifier: canopyID) ?? landscape
            install(.forestGround, in: style, source: source, sourceLayer: planet == nil ? "landcover" : "wood",
                    predicate: planet == nil
                        ? NSPredicate(format: "class == %@ OR subclass IN %@", "wood", ["wood", "forest"]) : nil,
                    minimumZoom: 15, below: canopy)
        }
        // Preserve the exact parking filter, including underground exclusions.
        // Planet has no surface-material field: this is only a neutral pattern.
        let parkingID = MapEnvironmentStyle.prefix + (planet == nil ? "parking" : "planet-parking")
        if let parking = style.layer(withIdentifier: parkingID) as? MLNFillStyleLayer,
           let source = planet ?? base {
            install(.asphalt, in: style, source: source, sourceLayer: parking.sourceLayerIdentifier ?? "landuse",
                    predicate: parking.predicate, minimumZoom: 17, above: parking)
        }
    }

    private static func install(_ material: Material, in style: MLNStyle, source: MLNSource,
                                sourceLayer: String, predicate: NSPredicate?, minimumZoom: Float,
                                below: MLNStyleLayer? = nil, above: MLNStyleLayer? = nil) {
        let id = prefix + material.rawValue
        guard style.layer(withIdentifier: id) == nil,
              style.image(forName: imageName(material, dark: false)) != nil,
              style.image(forName: imageName(material, dark: true)) != nil else { return }
        let layer = MLNFillStyleLayer(identifier: id, source: source)
        layer.sourceLayerIdentifier = sourceLayer
        layer.predicate = predicate
        layer.minimumZoomLevel = minimumZoom
        layer.fillPattern = NSExpression(forConstantValue: imageName(material, dark: false))
        layer.fillOpacity = NSExpression(forConstantValue: 0)
        layer.fillAntialiased = NSExpression(forConstantValue: true)
        if let above { style.insertLayer(layer, above: above) }
        else if let below { style.insertLayer(layer, below: below) }
    }

    static func apply(to style: MLNStyle, settings: MapSettings, dark: Bool) {
        for material in [Material.forestGround, .sand, .rock, .asphalt] {
            guard let layer = style.layer(withIdentifier: prefix + material.rawValue) as? MLNFillStyleLayer else { continue }
            let start = Double(layer.minimumZoomLevel)
            let strength = settings.context.isNavigating ? 0.55 : 1.0
            let maximum = material == .asphalt ? 0.26 : 0.60
            layer.fillPattern = NSExpression(forConstantValue: imageName(material, dark: dark))
            layer.fillOpacity = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"],
                start, 0, start + 1, maximum * 0.65 * strength, start + 2, maximum * strength])
        }
    }

    static func grassOpacity(navigating: Bool) -> NSExpression {
        let strength = navigating ? 0.75 : 1.0
        return NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"],
            14.5, 0, 16, 0.70 * strength, 18, strength])
    }

    static func waterOpacity(navigating: Bool) -> NSExpression {
        let strength = navigating ? 0.75 : 1.0
        return NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"],
            12, 0, 14, 0.40 * strength, 16, 0.85 * strength, 18, strength])
    }

    /// Płaskie korony ustępują modelom 3D, ale zostają w tle jako dalszy las.
    static func canopyOpacity(navigating: Bool, models: Bool) -> NSExpression {
        let strength = navigating ? 0.75 : 1.0
        let stops: [Double] = models ? [0.60, 0.38, 0.22] : [0.60, 0.70, 0.80]
        return NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"],
            14, 0, 15.5, stops[0] * strength, 16.5, stops[1] * strength, 18, stops[2] * strength])
    }
}
#endif
