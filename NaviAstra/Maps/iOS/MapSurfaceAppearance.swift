#if os(iOS)
import Foundation
import MapLibre
import UIKit

/// Wspólny wygląd jezdni, chodników, parkingów, torów i oznakowania poziomego.
/// Mapa bazowa, Planet i geometria szczegółowa biorą stąd barwy i wymiary, więc
/// powierzchnia nie zmienia koloru ani szerokości, gdy przejmuje ją inne źródło.
@MainActor
enum MapSurfaceAppearance {
    enum Tone {
        case asphalt, asphaltEdge, marking
        case pavement, pedestrian, cycleway, cyclewayFocus, unpaved, kerb, loweredKerb, steps
        case parking, parkingDisabled, parkingCharging
        case rail, sleeper

        func hex(dark: Bool) -> UInt32 {
            switch self {
            case .asphalt: dark ? NaviAstraColorPalette.mapAsphaltNight : NaviAstraColorPalette.mapAsphaltDay
            case .asphaltEdge: dark ? NaviAstraColorPalette.mapAsphaltOutlineNight : NaviAstraColorPalette.mapAsphaltOutlineDay
            case .marking: dark ? 0xB8C6CB : 0xFFFFFF
            case .pavement: dark ? 0x2A323C : 0xFCFBF9
            case .pedestrian: dark ? 0x303742 : 0xF1EADD
            case .cycleway: dark ? 0x2C4143 : 0xD9E8DF
            case .cyclewayFocus: dark ? 0x699594 : 0xB5D2C8
            case .unpaved: dark ? 0x38362F : 0xE9E0CC
            case .kerb: dark ? 0x46515E : 0xC9CBCC
            case .loweredKerb: dark ? 0x38424E : 0xDDDDDB
            case .steps: dark ? 0x5F6B78 : 0xB4B8BB
            case .parking: dark ? 0x2D3641 : 0xE2E5E9
            case .parkingDisabled: dark ? 0x2F4C5E : 0xCFE1EE
            case .parkingCharging: dark ? 0x2F4A41 : 0xD3E7DB
            case .rail: dark ? 0x77838E : 0x949CA3
            case .sleeper: dark ? 0x474E57 : 0xC3BDB3
            }
        }
        func uiColor(dark: Bool) -> UIColor { UIColor(naviHex: hex(dark: dark)) }
        func expression(dark: Bool) -> NSExpression { NSExpression(forConstantValue: uiColor(dark: dark)) }
        func json(dark: Bool) -> [Any] { MapSurfaceAppearance.rgb(hex(dark: dark)) }
    }

    // MARK: Ścieżki

    /// Umowna szerokość wstęgi w metrach, wspólna dla kafli i połączonej sieci chodników.
    static let pathWidths = ["track": 3.2, "cycleway": 2.4, "pedestrian": 3.0, "platform": 3.0]
    static let defaultPathWidth = 2.0

    static func pathColor(dark: Bool, cycling: Bool) -> [Any] {
        // MapLibre iOS cannot bridge the multi-branch case containing a compound
        // predicate to a native color expression reliably. Use binary cases and
        // the existing class match; preserve track and explicit paved semantics.
        let trackColor: [Any] = ["case", ["==", ["get", "paved"], true],
                                 Tone.pavement.json(dark: dark), Tone.unpaved.json(dark: dark)]
        let pavedColor: [Any] = ["match", ["get", "class"],
            "track", trackColor,
            "cycleway", (cycling ? Tone.cyclewayFocus : .cycleway).json(dark: dark),
            "pedestrian", Tone.pedestrian.json(dark: dark), Tone.pavement.json(dark: dark)]
        return ["case", ["==", ["get", "paved"], false], Tone.unpaved.json(dark: dark), pavedColor]
    }

    static func pathWidth(edge: Bool) -> NSExpression {
        func stop(_ zoom: Double, extra: Double) -> Any {
            var match: [Any] = ["match", ["get", "class"]]
            for (kind, width) in pathWidths.sorted(by: { $0.key < $1.key }) {
                match += [kind, points(width, zoom: zoom) + extra]
            }
            return match + [points(defaultPathWidth, zoom: zoom) + extra]
        }
        let kerb = 2 * MapSurfaceNetworkGeometry.kerbWidth
        return NSExpression(mglJSONObject: ["interpolate", ["exponential", 2], ["zoom"],
            15, edge ? 1.6 : 0.7, 16, edge ? 3.0 : 1.9,
            17, stop(17, extra: edge ? 1.1 : 0),
            18, stop(18, extra: edge ? points(kerb, zoom: 18) : 0),
            22, stop(22, extra: edge ? points(kerb, zoom: 22) : 0)])
    }

    static let stepsDash: [Double] = [0.18, 0.32]

    // MARK: Jezdnie mapy bazowej

    /// Do z16 liczy się czytelność klasy drogi, od z17 szerokość w metrach.
    /// Bazowa jezdnia jest nieco węższa od szczegółowej, która przykrywa ją bez progu.
    static func roadWidth(for id: String) -> NSExpression {
        let far: [Double], meters: Double // zoom 10, 15, 16
        if id.contains("path") || id.contains("pedestrian") { (far, meters) = ([0.4, 1.35, 1.9], 2) }
        else if id.contains("service") || id.contains("track") { (far, meters) = ([0.2, 1.6, 3.4], 3.1) }
        else if id.contains("link") { (far, meters) = ([0.6, 3.8, 6.2], 3.2) }
        else if id.contains("motorway") || id.contains("trunk") || id.contains("primary") { (far, meters) = ([1.5, 6.5, 11], 6) }
        else if id.contains("secondary") || id.contains("tertiary") { (far, meters) = ([0.5, 4.6, 8.4], 5) }
        else { (far, meters) = ([0.4, 3, 6.2], 4.5) }
        let casing = id.contains("casing"), outline = casing ? 0.65 : 0
        return NSExpression(mglJSONObject: ["interpolate", ["exponential", 2], ["zoom"],
            10, far[0] + (casing ? 0.4 : 0), 15, far[1] + (casing ? 1.5 : 0), 16, far[2] + (casing ? 1.7 : 0),
            17, points(meters, zoom: 17) + (casing ? 2 : 0),
            18, points(meters + outline, zoom: 18), 22, points(meters + outline, zoom: 22)])
    }

    // MARK: Tory i linie

    static let railGauge = 1.435, sleeperLength = 2.5
    static let sleeperDash: [Double] = [0.10, 0.20]

    static func railOffset(side: Double) -> NSExpression {
        NSExpression(mglJSONObject: ["interpolate", ["exponential", 2], ["zoom"],
            17, side * points(railGauge / 2, zoom: 17), 22, side * points(railGauge / 2, zoom: 22)])
    }

    /// Linia o stałej szerokości w terenie; z daleka nie schodzi poniżej `minimum` punktu.
    static func lineWidth(meters: Double, minimum: Double, from start: Double = 17) -> NSExpression {
        let crossover = max(start, min(21.9, 18 + log2(minimum / points(meters, zoom: 18))))
        var stops: [Any] = ["interpolate", ["exponential", 2], ["zoom"]]
        if crossover > start { stops += [start, minimum] }
        stops += [crossover, points(meters, zoom: crossover), 22, points(meters, zoom: 22)]
        return NSExpression(mglJSONObject: stops)
    }

    // MARK: Pomocnicze

    /// Punkty ekranu na metr terenu przy 52° szerokości geograficznej (środek Polski).
    /// Między 49° a 55° błąd nie przekracza 7%.
    static func points(_ meters: Double, zoom: Double) -> Double {
        meters * 512 * pow(2, zoom) / (40_075_016.7 * 0.615_66)
    }

    static func fade(_ start: Double, _ end: Double, maximum: Double) -> NSExpression {
        NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], start, 0, end, maximum])
    }

    /// Kolor w JSON musi mieć jawny typ; sam napis pozostaje w `NSExpression` tekstem.
    static func rgb(_ value: UInt32) -> [Any] {
        ["rgb", (value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF]
    }

    static func color(_ value: UInt32) -> NSExpression { NSExpression(forConstantValue: UIColor(naviHex: value)) }

    static func pavingName(dark: Bool) -> String { MapEnvironmentStyle.prefix + "paving-" + (dark ? "night" : "day") }
}
#endif
