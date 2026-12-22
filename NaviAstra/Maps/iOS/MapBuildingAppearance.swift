#if os(iOS)
import Foundation
import MapLibre
import simd

/// Jedna paleta zabudowy: ta sama barwa trafia do natywnej bryły, obrysu 2D
/// i warstwy elewacji, więc budynek nie zmienia koloru przy dochodzeniu detalu.
enum MapBuildingAppearance {
    static let cornerDistance = 0.25
    /// Noc nie ma osobnej palety. Barwa dzienna ustępuje temu odcieniowi.
    static let nightTint: UInt32 = 0x101722
    static let nightRetention = 0.15
    private static let suppliedWeight = 0.6
    private static let variants = 4

    // MARK: Natywny styl MapLibre

    static func color(dark: Bool) -> NSExpression {
        let supplied: [Any] = ["coalesce", ["get", "facade_color"], ["get", "colour"]]
        let day = mix(functionalColor, ["to-color", supplied, functionalColor], suppliedWeight)
        return NSExpression(mglJSONObject: dark ? mix(colorExpression(nightTint), day, nightRetention) : day)
    }

    static func outline(dark: Bool) -> NSExpression {
        NSExpression(mglJSONObject: colorExpression(dark ? 0x46505B : 0xC4BCAF))
    }

    static func apply(to layer: MLNFillExtrusionStyleLayer, dark: Bool) {
        layer.fillExtrusionColor = color(dark: dark)
        layer.fillExtrusionHasVerticalGradient = NSExpression(forConstantValue: true)
        layer.fillExtrusionRoundedCornerDistance = NSExpression(forConstantValue: cornerDistance)
        // Opacity below 1 switches Metal to a depth/stencil prepass that can
        // mask the front extrusion with geometry behind it (MapLibre #1589).
        // Keep the opaque path active even while other style properties fade.
        layer.fillExtrusionPattern = nil
        layer.fillExtrusionOpacityTransition = MLNTransition(duration: 0, delay: 0)
        layer.fillExtrusionOpacity = NSExpression(forConstantValue: 1)
    }

    static func apply(to layer: MLNFillStyleLayer, dark: Bool, navigating: Bool) {
        layer.fillColor = color(dark: dark)
        layer.fillOutlineColor = outline(dark: dark)
        layer.fillOpacity = NSExpression(forConstantValue: navigating ? 0.50 : 0.88)
    }

    private static let functionalColor: [Any] = {
        func colors(_ style: BuildingFacadeStyle) -> [Any] {
            let palette = style.facadeColors
            var result: [Any] = ["match", variantExpression]
            for index in 0..<(variants - 1) { result += [index, colorExpression(palette[index])] as [Any] }
            result.append(colorExpression(palette[variants - 1]))
            return result
        }
        func match(_ key: String, fallback: [Any]) -> [Any] {
            var result: [Any] = ["match", ["get", key]]
            for style in BuildingFacadeStyle.allCases where !style.tags.isEmpty {
                result += [style.tags, colors(style)] as [Any]
            }
            result.append(fallback)
            return result
        }
        return BuildingFacadeStyle.tagKeys.reversed().reduce(colors(.neutral)) { match($1, fallback: $0) }
    }()

    // Buildings has unique IDs at native z14/15, which are retained while
    // overzooming. Parent IDs keep parts of one building in the same shade.
    private static let variantExpression: [Any] = {
        let height: [Any] = ["*", ["coalesce", ["get", "height"], ["get", "render_height"], 0], 13]
        let identity: [Any] = ["to-number", ["coalesce", ["get", "group_id"], ["get", "osm_id"], ["id"], height], height]
        return ["%", ["abs", ["floor", identity]], variants]
    }()

    private static func mix(_ from: [Any], _ to: [Any], _ amount: Double) -> [Any] {
        ["interpolate", ["linear"], amount, 0, from, 1, to]
    }
    private static func colorExpression(_ value: UInt32) -> [Any] {
        ["rgb", (value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF]
    }

    // MARK: Warstwa elewacji

    /// Odpowiednik `variantExpression` dla obiektu odczytanego z mapy.
    static func variant(attributes: [String: Any], identifier: Any?) -> Int {
        let height = (number(attributes["height"] ?? attributes["render_height"]) ?? 0) * 13
        let identity = number(attributes["group_id"] ?? attributes["osm_id"] ?? identifier) ?? height
        return Int(abs(identity.rounded(.down)).truncatingRemainder(dividingBy: Double(variants)))
    }

    static func facade(_ style: BuildingFacadeStyle, attributes: [String: Any], variant: Int) -> SIMD3<Float> {
        shade(style.facadeColors[variant], supplied: attributes["facade_color"] ?? attributes["colour"])
    }

    static func roof(_ material: BuildingRoofMaterial, attributes: [String: Any], variant: Int) -> SIMD3<Float> {
        shade(material.colors[variant], supplied: attributes["roof_color"] ?? attributes["roof:colour"])
    }

    static func rgb(_ hex: UInt32) -> SIMD3<Float> {
        SIMD3(Float((hex >> 16) & 255), Float((hex >> 8) & 255), Float(hex & 255)) / 255
    }

    static func number(_ value: Any?) -> Double? {
        let number = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init)
        return number.flatMap { $0.isFinite ? $0 : nil }
    }

    private static func shade(_ hex: UInt32, supplied: Any?) -> SIMD3<Float> {
        let base = rgb(hex)
        guard let supplied = hexadecimal(supplied) else { return base }
        return base + (supplied - base) * Float(suppliedWeight)
    }

    private static func hexadecimal(_ raw: Any?) -> SIMD3<Float>? {
        guard let text = raw as? String, text.hasPrefix("#") else { return nil }
        var value = String(text.dropFirst())
        if value.count == 3 { value = value.map { "\($0)\($0)" }.joined() }
        guard value.count == 6, let hex = UInt32(value, radix: 16) else { return nil }
        return rgb(hex)
    }
}

/// Rodzaj zabudowy wynika wyłącznie z tagów obrysu; punkt najemcy go nie zmienia.
/// Okna i podziały są dekoracją, a nie inwentaryzacją.
enum BuildingFacadeStyle: Int, CaseIterable {
    case residential = 1, office, hotel, retail, civic, industrial, landmark, neutral

    /// Dokładniejszy tag ma pierwszeństwo przed ogólną klasą dostawcy.
    static let tagKeys = ["subclass", "class"]
    private static let byTag = Dictionary(uniqueKeysWithValues: allCases.flatMap { style in style.tags.map { ($0, style) } })

    static func resolve(attributes: [String: Any]) -> BuildingFacadeStyle {
        tagKeys.lazy.compactMap { (attributes[$0] as? String).flatMap { byTag[$0] } }.first ?? .neutral
    }

    var tags: [String] {
        switch self {
        case .residential: return ["residential", "apartments", "house", "detached", "semidetached_house",
            "bungalow", "terrace", "terraced_house", "dormitory"]
        case .office: return ["office"]
        case .hotel: return ["hotel"]
        case .retail: return ["retail", "commercial", "supermarket", "shop", "kiosk"]
        case .civic: return ["medical", "hospital", "education", "school", "university", "college", "kindergarten",
            "civic", "government", "public"]
        case .industrial: return ["industrial", "factory", "warehouse", "manufacture", "garage", "garages",
            "shed", "barn", "farm_auxiliary", "greenhouse", "hangar"]
        case .landmark: return ["religious", "church", "cathedral", "chapel", "mosque", "synagogue", "temple",
            "monastery", "castle", "historic", "landmark", "entertainment", "stadium", "sports_centre",
            "sports_hall", "grandstand", "train_station", "transportation"]
        case .neutral: return []
        }
    }

    /// Ciepłe tynki tworzą tło miasta; funkcja budynku zmienia tylko ich odcień.
    var facadeColors: [UInt32] {
        switch self {
        case .residential: return [0xF0E6D6, 0xE9DAC5, 0xE6E3DB, 0xEED9C6]
        case .neutral: return [0xEBE5DA, 0xE4DCCF, 0xE2E2DD, 0xE8DDD0]
        case .office: return [0xD3DCE1, 0xDCE0E1, 0xCBD6DC, 0xD9DCDA]
        case .hotel: return [0xEAD9CC, 0xE4D3C8, 0xEBDFCF, 0xDFD5CE]
        case .retail: return [0xECDCC4, 0xE6D6C0, 0xE8E0D0, 0xE3D1BA]
        case .civic: return [0xE7DEC9, 0xE3D8C6, 0xDFDED3, 0xE8D8C8]
        case .industrial: return [0xD3D6D6, 0xDAD9D4, 0xCBD0D2, 0xD6D2CA]
        case .landmark: return [0xE4D5BD, 0xDCCDB8, 0xE6DCCB, 0xDBC7B2]
        }
    }

    var hasWindows: Bool { self != .industrial && self != .landmark }
    var floorHeight: Double {
        switch self {
        case .office: return 3.5
        case .retail: return 4.0
        case .civic: return 3.4
        default: return 3.1
        }
    }
    var windowWidth: Float {
        switch self { case .office: 2.3; case .retail: 2.1; case .hotel: 1.25; case .civic: 1.5; default: 1.2 }
    }
    var windowHeight: Float {
        switch self { case .office: 2.3; case .retail: 2.2; case .hotel, .civic: 1.75; default: 1.55 }
    }
    var gap: Float {
        switch self { case .office: 0.3; case .hotel: 0.95; default: 1.35 }
    }
    var litProbability: Float {
        switch self {
        case .residential: return 0.28
        case .hotel: return 0.45
        case .retail: return 0.22
        case .civic: return 0.12
        case .office, .neutral: return 0.18
        case .industrial, .landmark: return 0
        }
    }
}

/// Numer przypadku trafia do shadera jako rodzaj powierzchni.
enum BuildingRoofMaterial: Int {
    case membrane = 0, tiles, metal, trim, wall

    static func resolve(attributes: [String: Any], pitched: Bool) -> BuildingRoofMaterial {
        let material = (attributes["roof:material"] ?? attributes["roof_material"]) as? String
        switch material?.lowercased() {
        case "metal", "zinc", "copper", "aluminium", "steel", "sheet_metal": return .metal
        case "roof_tiles", "tiles", "slate", "shingle", "shingles": return .tiles
        default: return pitched ? .tiles : .membrane
        }
    }

    var colors: [UInt32] {
        switch self {
        case .tiles: return [0xB26A50, 0x8E5A49, 0x6F7479, 0xA5745C]
        case .metal: return [0x7F8B91, 0x8C9496, 0x74848A, 0x969A98]
        case .membrane, .trim, .wall: return [0xBDB8AF, 0xB3B2AD, 0xC4BDB1, 0xACB0B0]
        }
    }
}
#endif
