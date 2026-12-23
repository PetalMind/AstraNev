import Foundation

enum PlacePOIMapMarkerKind: String, CaseIterable, Sendable {
    case fuel, parking, charging, food, shopping, parcels, health, attraction, transit, lodging, cafe, nature, culture, airport
    case education, sport, generic

    var symbolName: String {
        switch self {
        case .fuel: "fuelpump.fill"
        case .parking: "parkingsign"
        case .charging: "bolt.car.fill"
        case .food: "fork.knife"
        case .shopping: "bag.fill"
        case .parcels: "shippingbox.fill"
        case .health: "cross.case.fill"
        case .attraction: "camera.fill"
        case .transit: "tram.fill"
        case .lodging: "bed.double.fill"
        case .cafe: "cup.and.saucer.fill"
        case .nature: "leaf.fill"
        case .culture: "building.columns.fill"
        case .airport: "airplane"
        case .education: "graduationcap.fill"
        case .sport: "sportscourt.fill"
        case .generic: "mappin"
        }
    }

    var accessibilityName: String {
        switch self {
        case .fuel: "Stacja paliw"
        case .parking: "Parking"
        case .charging: "Ładowarka samochodów elektrycznych"
        case .food: "Gastronomia"
        case .shopping: "Sklep"
        case .parcels: "Automat paczkowy lub punkt odbioru przesyłek"
        case .health: "Ochrona zdrowia"
        case .attraction: "Atrakcja"
        case .transit: "Transport publiczny"
        case .lodging: "Nocleg"
        case .cafe: "Kawiarnia"
        case .nature: "Park i rekreacja"
        case .culture: "Kultura i zabytki"
        case .airport: "Lotnisko"
        case .education: "Placówka edukacyjna"
        case .sport: "Obiekt sportowy"
        case .generic: "Miejsce"
        }
    }

    /// Rozpoznaje kategorie OSM (`fast_food`, `shop=bakery`) i Apple (`MKPOICategoryGasStation`).
    /// Kolejność ma znaczenie: „public transport” nie jest pubem, a targ spożywczy restauracją.
    init?(category: String?) {
        guard let category else { return nil }
        let value = category.lowercased().replacingOccurrences(of: "mkpoicategory", with: "")
            .filter { $0.isLetter || $0.isNumber }
        guard !value.isEmpty else { return nil }
        func has(_ parts: String...) -> Bool { parts.contains { value.contains($0) } }
        func ends(_ parts: String...) -> Bool { parts.contains { value.hasSuffix($0) } }

        if has("parcellocker", "parcelpickup", "postoffice") { self = .parcels }
        else if has("gasstation", "fuel") { self = .fuel }
        else if has("parking") { self = .parking }
        else if has("chargingstation", "evcharger", "evcharging") { self = .charging }
        else if has("policestation", "firestation") { return nil }
        else if ends("mall") || has("shop", "market", "grocery", "clothes", "convenience", "store") { self = .shopping }
        else if has("cafe") { self = .cafe }
        else if has("museum", "monument", "castle", "palace", "theatre", "theater", "archaeologicalsite") { self = .culture }
        else if has("airport", "aerodrome") { self = .airport }
        else if ends("school", "university", "college", "kindergarten") { self = .education }
        else if ends("pitch", "stadium", "sportscentre", "sportscenter", "fitnesscentre", "fitnesscenter") { self = .sport }
        else if ends("themepark") { self = .attraction }
        else if ends("park") { self = .nature }
        else if has("food", "restaurant", "bakery") || ends("bar", "pub") { self = .food }
        else if has("hospital", "pharmacy", "doctor", "clinic") { self = .health }
        else if has("attraction", "viewpoint") { self = .attraction }
        else if has("busstop", "rail", "station", "tram", "subway", "publictransport") || value == "bus" { self = .transit }
        else if has("lodging", "hotel", "hostel", "motel", "guesthouse", "campsite") { self = .lodging }
        else { return nil }
    }
}

extension PlacePOIMapMarkerKind {
    /// Category identity stays consistent across map tiles, search pins and nearby filters.
    func colorHex(dark: Bool) -> UInt32 {
        switch self {
        case .fuel: dark ? 0xC49BEB : 0x8054A8
        case .parking, .transit, .airport: dark ? 0x82B4EC : 0x286DB5
        case .charging, .nature: dark ? 0x81C698 : 0x327D4B
        case .food, .cafe: dark ? 0xF1AF70 : 0xAF5C20
        case .shopping: dark ? 0x85AFDD : 0x456FA4
        case .parcels: dark ? 0xE8C477 : 0x986A1A
        case .health: dark ? 0xF19B9B : 0xBD444A
        case .attraction, .culture: dark ? 0xB49BEB : 0x7953AF
        case .lodging: dark ? 0xD69CCA : 0x995785
        case .education: dark ? 0xA9B1F2 : 0x5560B0
        case .sport: dark ? 0x74C9BE : 0x1B7A70
        case .generic: dark ? 0xACBAC8 : 0x5B6B7C
        }
    }
}

/// Neutral marker rims separate category colors from the underlying map.
enum PlacePOIMapPalette {
    static func backgroundHex(dark: Bool) -> UInt32 { dark ? 0x26313D : 0xFFFFFF }
}

#if os(macOS)
import AppKit

extension PlacePOIMapPalette {
    static func accentColor(dark: Bool) -> NSColor {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua) ?? NSAppearance.currentDrawing()
        let fallback = NSColor(naviHex: dark
            ? NaviAstraColorPalette.brandPrimaryNight : NaviAstraColorPalette.brandPrimaryDay)
        guard let namedColor = NSColor(named: NSColor.Name("AccentColor")) else { return fallback }
        var resolvedColor: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            resolvedColor = namedColor.usingColorSpace(.deviceRGB)
        }
        return resolvedColor ?? fallback
    }
}
#endif
