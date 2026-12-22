import Foundation

/// Polish words that describe a kind of place or a well-known chain.
nonisolated enum SearchVocabulary {
    nonisolated struct Category {
        let aliases: [String]
        /// Principal OSM tag as `key:value`, shared by the Photon and MapKit lookups.
        let tag: String
        /// Overpass filter, when one tag is not enough to describe the category.
        var customFilter: String? = nil

        var filter: String { customFilter ?? "[\(tag.replacingOccurrences(of: ":", with: "="))]" }
    }

    nonisolated struct Brand {
        let title: String
        let displayName: String
        let aliases: [String]
    }

    /// Longer phrases precede their shorter prefixes ("dworzec autobusowy", "dworzec").
    static let categories: [Category] = [
        Category(aliases: ["stacja benzynowa", "stacje benzynowe", "stacji benzynowej", "stacje benzynowa",
                           "stacja paliw", "stacje paliw", "stacji paliw", "paliwo"], tag: "amenity:fuel"),
        Category(aliases: ["ladowarka", "ladowarki", "ladowarke", "stacja ladowania", "stacje ladowania",
                           "stacji ladowania"], tag: "amenity:charging_station"),
        Category(aliases: ["myjnia samochodowa", "myjnia", "myjnie"], tag: "amenity:car_wash"),
        Category(aliases: ["warsztat samochodowy", "mechanik samochodowy", "warsztat", "mechanik",
                           "wulkanizator", "wulkanizacja"], tag: "shop:car_repair",
                 customFilter: "[shop~\"^(car_repair|tyres)$\"]"),
        Category(aliases: ["parking", "parkingi"], tag: "amenity:parking"),
        Category(aliases: ["apteka", "apteki", "apteke"], tag: "amenity:pharmacy"),
        Category(aliases: ["szpital", "szpitale"], tag: "amenity:hospital"),
        Category(aliases: ["przychodnia", "przychodnie"], tag: "amenity:clinic",
                 customFilter: "[amenity~\"^(clinic|doctors)$\"]"),
        Category(aliases: ["lekarz", "lekarza"], tag: "amenity:doctors",
                 customFilter: "[amenity~\"^(doctors|clinic)$\"]"),
        Category(aliases: ["dentysta", "dentyste", "stomatolog"], tag: "amenity:dentist"),
        Category(aliases: ["weterynarz", "weterynarza"], tag: "amenity:veterinary"),
        Category(aliases: ["sklep spozywczy", "sklepy spozywcze", "sklep", "sklepy"], tag: "shop:convenience",
                 customFilter: "[shop~\"^(convenience|supermarket)$\"]"),
        Category(aliases: ["supermarket", "supermarkety"], tag: "shop:supermarket"),
        Category(aliases: ["galeria handlowa", "galerie handlowe", "centrum handlowe", "centra handlowe"],
                 tag: "shop:mall"),
        Category(aliases: ["piekarnia", "piekarnie"], tag: "shop:bakery"),
        Category(aliases: ["drogeria", "drogerie"], tag: "shop:chemist"),
        Category(aliases: ["kwiaciarnia", "kwiaciarnie"], tag: "shop:florist"),
        Category(aliases: ["fryzjer", "fryzjera"], tag: "shop:hairdresser"),
        Category(aliases: ["pralnia", "pralnie"], tag: "shop:laundry",
                 customFilter: "[shop~\"^(laundry|dry_cleaning)$\"]"),
        Category(aliases: ["restauracja", "restauracje"], tag: "amenity:restaurant"),
        Category(aliases: ["fast food", "fast foody"], tag: "amenity:fast_food"),
        Category(aliases: ["pizza", "pizzeria", "pizzerie", "pizze"], tag: "cuisine:pizza",
                 customFilter: "[cuisine~\"(^|;) *pizza *(;|$)\"]"),
        Category(aliases: ["kawa", "kawiarnia", "kawiarnie"], tag: "amenity:cafe"),
        Category(aliases: ["lodziarnia", "lodziarnie", "lody"], tag: "amenity:ice_cream"),
        Category(aliases: ["hotel", "hotele"], tag: "tourism:hotel"),
        Category(aliases: ["kemping", "camping"], tag: "tourism:camp_site"),
        Category(aliases: ["bankomat", "bankomaty"], tag: "amenity:atm"),
        Category(aliases: ["bank", "banki"], tag: "amenity:bank"),
        Category(aliases: ["kantor", "kantory"], tag: "amenity:bureau_de_change"),
        Category(aliases: ["toaleta", "toalety", "toalete"], tag: "amenity:toilets"),
        Category(aliases: ["policja", "komisariat", "komisariat policji"], tag: "amenity:police"),
        Category(aliases: ["dworzec autobusowy", "dworce autobusowe"], tag: "amenity:bus_station"),
        Category(aliases: ["dworzec kolejowy", "stacja kolejowa", "stacje kolejowe", "dworzec pkp", "dworzec"],
                 tag: "railway:station"),
        Category(aliases: ["silownia", "silownie"], tag: "leisure:fitness_centre"),
        // Photon cannot tell a public pool from a private garden one.
        Category(aliases: ["basen", "baseny"], tag: "leisure:water_park",
                 customFilter: "[leisure~\"^(swimming_pool|water_park)$\"][access!~\"^(private|no)$\"]"),
        Category(aliases: ["plac zabaw", "place zabaw"], tag: "leisure:playground"),
        Category(aliases: ["kino", "kina"], tag: "amenity:cinema"),
        Category(aliases: ["teatr", "teatry"], tag: "amenity:theatre"),
        Category(aliases: ["muzeum", "muzea"], tag: "tourism:museum"),
        Category(aliases: ["biblioteka", "biblioteki"], tag: "amenity:library")
    ].map { category in
        // The first matching alias wins, so "komisariat policji" must be tried
        // before "komisariat" regardless of the order in which they are written.
        Category(aliases: category.aliases.sorted { $0.count > $1.count }, tag: category.tag,
                 customFilter: category.customFilter)
    }

    static let brands: [Brand] = [
        Brand(title: "mcdonald's", displayName: "McDonald's", aliases: ["mcdonald's", "mcdonalds", "mcdonald"]),
        Brand(title: "biedronka", displayName: "Biedronka", aliases: ["biedronka", "biedronki", "biedronke"]),
        Brand(title: "lidl", displayName: "Lidl", aliases: ["lidl", "lidla"]),
        Brand(title: "orlen", displayName: "ORLEN", aliases: ["orlen", "orlenu", "orlenie"]),
        Brand(title: "shell", displayName: "Shell", aliases: ["shell"]),
        Brand(title: "bp", displayName: "BP", aliases: ["bp"]),
        Brand(title: "Circle K", displayName: "Circle K", aliases: ["circle k"]),
        Brand(title: "MOYA", displayName: "MOYA", aliases: ["moya"]),
        Brand(title: "AMIC", displayName: "AMIC Energy", aliases: ["amic energy", "amic"]),
        Brand(title: "auchan", displayName: "Auchan", aliases: ["auchan"]),
        Brand(title: "aldi", displayName: "ALDI", aliases: ["aldi"]),
        Brand(title: "kaufland", displayName: "Kaufland", aliases: ["kaufland"]),
        Brand(title: "Netto", displayName: "Netto", aliases: ["netto"]),
        Brand(title: "Dino", displayName: "Dino", aliases: ["dino"]),
        Brand(title: "Carrefour", displayName: "Carrefour", aliases: ["carrefour"]),
        Brand(title: "Stokrotka", displayName: "Stokrotka", aliases: ["stokrotka"]),
        Brand(title: "Lewiatan", displayName: "Lewiatan", aliases: ["lewiatan"]),
        Brand(title: "Intermarché", displayName: "Intermarché", aliases: ["intermarche"]),
        Brand(title: "Żabka", displayName: "Żabka", aliases: ["zabka", "zabki", "zabke"]),
        Brand(title: "rossmann", displayName: "Rossmann", aliases: ["rossmann", "rossman"]),
        Brand(title: "Hebe", displayName: "Hebe", aliases: ["hebe"]),
        Brand(title: "Pepco", displayName: "Pepco", aliases: ["pepco"]),
        Brand(title: "Action", displayName: "Action", aliases: ["action"]),
        Brand(title: "ikea", displayName: "IKEA", aliases: ["ikea"]),
        Brand(title: "JYSK", displayName: "JYSK", aliases: ["jysk"]),
        Brand(title: "Castorama", displayName: "Castorama", aliases: ["castorama"]),
        Brand(title: "Leroy Merlin", displayName: "Leroy Merlin", aliases: ["leroy merlin"]),
        Brand(title: "OBI", displayName: "OBI", aliases: ["obi"]),
        Brand(title: "Decathlon", displayName: "Decathlon", aliases: ["decathlon"]),
        Brand(title: "Media Markt", displayName: "MediaMarkt", aliases: ["media markt", "mediamarkt"]),
        Brand(title: "Empik", displayName: "Empik", aliases: ["empik"]),
        Brand(title: "kfc", displayName: "KFC", aliases: ["kfc"]),
        Brand(title: "Burger King", displayName: "Burger King", aliases: ["burger king"]),
        Brand(title: "Pizza Hut", displayName: "Pizza Hut", aliases: ["pizza hut"]),
        Brand(title: "Domino's", displayName: "Domino's Pizza", aliases: ["domino's pizza", "dominos pizza", "domino's"]),
        Brand(title: "Subway", displayName: "Subway", aliases: ["subway"]),
        Brand(title: "Starbucks", displayName: "Starbucks", aliases: ["starbucks"]),
        Brand(title: "Costa Coffee", displayName: "Costa Coffee", aliases: ["costa coffee"]),
        Brand(title: "doz", displayName: "DOZ", aliases: ["doz"])
    ]

    /// A name for an object that has no name of its own in the source data.
    @MainActor static func fallbackName(for intent: ClassifiedQuery) -> String {
        if intent.parcelQuery != nil { return intent.text.capitalized }
        if intent.intent == .brand {
            return brands.first { $0.title == intent.text }?.displayName ?? intent.text
        }
        if let value = intent.photonTag?.split(separator: ":").last.map(String.init) {
            let title = PlaceCategoryPresentation.title(value)
            if title != PlaceCategoryPresentation.genericTitle { return title }
        }
        return intent.text.capitalized
    }
}

/// Distinguishes a requested town or street from a business that mentions it.
@MainActor
enum SearchLocality {
    private static let townCategories: Set<String> = ["city", "town", "village", "hamlet", "municipality"]
    private static let areaKeys: Set<String> = ["place", "boundary", "highway"]
    private static let genericWords: Set<String> = [
        "ul", "ulica", "ulicy", "al", "aleja", "aleje", "alei", "pl", "plac", "placu", "os", "osiedle", "osiedlu",
        "rondo", "gmina", "powiat", "miasto"
    ]

    static func isTown(_ result: SearchResult) -> Bool {
        !result.isPOI && result.placeKey == "place" && townCategories.contains(result.category ?? "")
    }

    /// "Kraków" means the city, not the closest hamlet that shares its name.
    static func townRank(_ result: SearchResult) -> Int {
        guard isTown(result) else { return 0 }
        switch result.category {
        case "city": return 3
        case "town", "municipality": return 2
        default: return 1
        }
    }

    /// A city or a town wins at any distance. Hundreds of villages share names with
    /// streets, so a village competes with them by distance: "apteka Długa" in Łódź
    /// is the nearby street.
    static func scopeRank(_ result: SearchResult) -> Int {
        let rank = townRank(result)
        return rank >= 2 ? rank : 0
    }

    /// True only when the area itself carries the requested name. A partial or
    /// fuzzy geocoder hit ("Sphinx" → "Sfinksa") is not evidence of a locality.
    static func names(_ result: SearchResult, location: String) -> Bool {
        guard !result.isPOI, !result.isContact else { return false }
        if result.placeProvider == .openStreetMap, let key = result.placeKey, !areaKeys.contains(key),
           result.street == nil { return false }
        let requested = words(location).filter { !genericWords.contains($0) }
        guard !requested.isEmpty else { return false }
        let title = words(result.street ?? String(result.destination.name.prefix { $0 != "," }))
            .filter { !genericWords.contains($0) }
        let surroundings = words([result.city, result.houseNumber, result.destination.address, result.destination.name]
            .compactMap { $0 }.joined(separator: " "))
        guard !title.isEmpty else { return false }
        return title.allSatisfy { word in requested.contains { sameWord($0, word) } || word == result.houseNumber?.lowercased() }
            && requested.allSatisfy { word in
                title.contains { sameWord(word, $0) } || surroundings.contains { sameWord(word, $0) }
            }
    }

    static func nearest(_ results: [SearchResult], to center: Coordinate?) -> Coordinate? {
        guard let center else { return results.first?.destination.coordinate }
        return results.map(\.destination.coordinate).min { center.distance(to: $0) < center.distance(to: $1) }
    }

    static func containsWords(of phrase: String, in name: String) -> Bool {
        let available = Set(words(name))
        let requested = words(phrase)
        return !requested.isEmpty && requested.allSatisfy(available.contains)
    }

    static func words(_ value: String) -> [String] {
        QueryClassifier.normalize(value).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// "Krakowie" and "Kraków" name the same town; "Krakowska" does not.
    private static func sameWord(_ requested: String, _ actual: String) -> Bool {
        if requested == actual { return true }
        guard requested.allSatisfy(\.isLetter), actual.allSatisfy(\.isLetter) else { return false }
        let shared = zip(requested, actual).prefix { $0 == $1 }.count
        return shared >= 3 && requested.count - shared <= 3 && actual.count - shared <= 1
    }

    /// Geocoders index base forms. These are the locatives used most often in
    /// queries such as "apteka w Katowicach"; other forms go to the service unchanged.
    static func nominative(of location: String) -> String? {
        locatives[QueryClassifier.normalize(location)]
    }

    private static let locatives: [String: String] = [
        "warszawie": "Warszawa", "krakowie": "Kraków", "lodzi": "Łódź", "wroclawiu": "Wrocław",
        "poznaniu": "Poznań", "gdansku": "Gdańsk", "szczecinie": "Szczecin", "bydgoszczy": "Bydgoszcz",
        "lublinie": "Lublin", "bialymstoku": "Białystok", "katowicach": "Katowice", "gdyni": "Gdynia",
        "czestochowie": "Częstochowa", "radomiu": "Radom", "sosnowcu": "Sosnowiec", "toruniu": "Toruń",
        "kielcach": "Kielce", "rzeszowie": "Rzeszów", "gliwicach": "Gliwice", "zabrzu": "Zabrze",
        "olsztynie": "Olsztyn", "bielsku-bialej": "Bielsko-Biała", "bielsku bialej": "Bielsko-Biała",
        "bytomiu": "Bytom", "zielonej gorze": "Zielona Góra", "rybniku": "Rybnik", "rudzie slaskiej": "Ruda Śląska",
        "opolu": "Opole", "tychach": "Tychy", "gorzowie wielkopolskim": "Gorzów Wielkopolski",
        "elblagu": "Elbląg", "plocku": "Płock", "dabrowie gorniczej": "Dąbrowa Górnicza",
        "walbrzychu": "Wałbrzych", "wloclawku": "Włocławek", "tarnowie": "Tarnów", "chorzowie": "Chorzów",
        "koszalinie": "Koszalin", "kaliszu": "Kalisz", "legnicy": "Legnica", "grudziadzu": "Grudziądz",
        "slupsku": "Słupsk", "jaworznie": "Jaworzno", "jastrzebiu-zdroju": "Jastrzębie-Zdrój",
        "nowym saczu": "Nowy Sącz", "jeleniej gorze": "Jelenia Góra", "siedlcach": "Siedlce",
        "myslowicach": "Mysłowice", "koninie": "Konin", "pile": "Piła",
        "piotrkowie trybunalskim": "Piotrków Trybunalski", "inowroclawiu": "Inowrocław", "lubinie": "Lubin",
        "ostrowie wielkopolskim": "Ostrów Wielkopolski", "suwalkach": "Suwałki", "gnieznie": "Gniezno",
        "sopocie": "Sopot", "zakopanem": "Zakopane", "zamosciu": "Zamość", "lomzy": "Łomża",
        "kolobrzegu": "Kołobrzeg", "swinoujsciu": "Świnoujście", "przemyslu": "Przemyśl", "elku": "Ełk"
    ]
}

/// Accepts coordinates copied from maps, messages and geotagged links.
nonisolated enum CoordinateQueryParser {
    static func coordinate(in raw: String) -> Coordinate? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{2212}", with: "-")
        guard text.count <= 2_000, text.contains(where: \.isNumber) else { return nil }
        if isLink(text) { return linkedCoordinate(in: text.removingPercentEncoding ?? text) }
        return decimalPair(in: text) ?? sexagesimalPair(in: text)
    }

    /// A pasted link is not a readable name of a destination.
    static func title(for query: String, coordinate: Coordinate) -> String {
        guard isLink(query.trimmingCharacters(in: .whitespacesAndNewlines)) else { return query }
        let style = FloatingPointFormatStyle<Double>(locale: Locale(identifier: "pl_PL"))
            .precision(.fractionLength(5))
        return "\(coordinate.latitude.formatted(style)); \(coordinate.longitude.formatted(style))"
    }

    private static func isLink(_ text: String) -> Bool {
        let value = text.lowercased()
        return value.hasPrefix("geo:") || value.hasPrefix("http://") || value.hasPrefix("https://")
    }

    private static func linkedCoordinate(in text: String) -> Coordinate? {
        // Google stores the selected place separately from the map centre.
        for pattern in [#"!3d(-?\d{1,2}\.\d+)!4d(-?\d{1,3}\.\d+)"#,
                        #"(?:geo:|[?&](?:q|ll|query|destination|daddr|coordinate)=|/@)(-?\d{1,2}(?:\.\d+)?),\+?\s*(-?\d{1,3}(?:\.\d+)?)"#,
                        #"[?&]mlat=(-?\d{1,2}(?:\.\d+)?)&mlon=(-?\d{1,3}(?:\.\d+)?)"#] {
            guard let groups = firstMatch(pattern, in: text), let latitude = Double(groups[0] ?? ""),
                  let longitude = Double(groups[1] ?? "") else { continue }
            if let value = valid(latitude, longitude) { return value }
        }
        return nil
    }

    private static func decimalPair(in text: String) -> Coordinate? {
        let number = #"([+-]?\d{1,3}(?:[.,]\d+)?)"#
        let pattern = #"^([NSEW])?\s*"# + number + #"\s*°?\s*([NSEW])?(?:\s*[,;]\s*|\s+)([NSEW])?\s*"#
            + number + #"\s*°?\s*([NSEW])?$"#
        guard let groups = firstMatch(pattern, in: text),
              let first = decimal(groups[1]), let second = decimal(groups[4]) else { return nil }
        return oriented(first, groups[0] ?? groups[2], second, groups[3] ?? groups[5])
    }

    private static func sexagesimalPair(in text: String) -> Coordinate? {
        let angle = #"(\d{1,3})\s*°\s*(\d{1,2}(?:[.,]\d+)?)\s*['′’]\s*(?:(\d{1,2}(?:[.,]\d+)?)\s*(?:["″”]|''|′′))?\s*([NSEW])"#
        guard let groups = firstMatch("^" + angle + #"[\s,;]*"# + angle + "$", in: text),
              let first = sexagesimal(groups[0], groups[1], groups[2]),
              let second = sexagesimal(groups[4], groups[5], groups[6]) else { return nil }
        return oriented(first, groups[3], second, groups[7])
    }

    private static func oriented(_ first: Double, _ firstAxis: String?, _ second: Double, _ secondAxis: String?) -> Coordinate? {
        let firstAxis = firstAxis?.uppercased(), secondAxis = secondAxis?.uppercased()
        func signed(_ value: Double, _ axis: String?) -> Double {
            axis == "S" || axis == "W" ? -abs(value) : value
        }
        let firstIsLongitude = firstAxis == "E" || firstAxis == "W"
        let secondIsLatitude = secondAxis == "N" || secondAxis == "S"
        if firstIsLongitude {
            guard secondAxis == nil || secondIsLatitude else { return nil }
            return valid(signed(second, secondAxis), signed(first, firstAxis))
        }
        guard !secondIsLatitude else { return nil }
        return valid(signed(first, firstAxis), signed(second, secondAxis))
    }

    private static func valid(_ latitude: Double, _ longitude: Double) -> Coordinate? {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        return Coordinate(latitude: latitude, longitude: longitude)
    }

    private static func decimal(_ value: String?) -> Double? {
        value.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
    }

    private static func sexagesimal(_ degrees: String?, _ minutes: String?, _ seconds: String?) -> Double? {
        guard let degrees = decimal(degrees), let minutes = decimal(minutes), minutes < 60 else { return nil }
        let seconds = decimal(seconds) ?? 0
        guard seconds < 60 else { return nil }
        return degrees + minutes / 60 + seconds / 3_600
    }

    private static func firstMatch(_ pattern: String, in text: String) -> [String?]? {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
    }
}

/// Formats structured address fields. Villages without named streets use the
/// locality in place of the street: "Kowalewko 12, 62-200", never "12, 62-200 Kowalewko".
nonisolated enum PostalAddressText {
    static func line(street: String?, houseNumber: String?, place: String?,
                     postcode: String?, city: String?) -> String? {
        let street = nonempty(street), number = nonempty(houseNumber), city = nonempty(city)
        let postcode = nonempty(postcode)
        let streetLine: String?
        var locality = city
        if let street {
            streetLine = [street, number].compactMap { $0 }.joined(separator: " ")
        } else if let number {
            let village = nonempty(place) ?? city
            streetLine = [village, number].compactMap { $0 }.joined(separator: " ")
            if village == city { locality = nil }
        } else {
            streetLine = nil
        }
        let area = [postcode, locality].compactMap { $0 }.joined(separator: " ")
        let line = [streetLine, area.isEmpty ? nil : area].compactMap { $0 }.joined(separator: ", ")
        return line.isEmpty ? nil : line
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}

/// The primary category of an OSM object, independent of the source of its tags.
nonisolated enum OSMPlaceCategory {
    static let keys = ["amenity", "shop", "tourism", "leisure", "office", "craft", "historic", "healthcare",
                       "railway", "aeroway", "public_transport", "natural", "emergency", "man_made"]

    static func value(in tags: [String: String]) -> String? {
        for key in keys {
            guard let value = tags[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty, value != "no" else { continue }
            // "shop=yes" says as much as its key.
            return value == "yes" ? key : value
        }
        return nil
    }
}
