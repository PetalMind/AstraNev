import Foundation

/// Polish wording for OpenStreetMap tag values. Raw values such as
/// `underground` or `Mo-Fr 08:00-18:00` are data, never interface text.
/// A `nil` result means the value is not understood and should stay hidden.
nonisolated enum OSMValueText {
    static func parkingType(_ value: String) -> String? {
        let titles = [
            "surface": "naziemny", "underground": "podziemny", "multi-storey": "wielopoziomowy",
            "multistorey": "wielopoziomowy", "rooftop": "na dachu", "street_side": "przy ulicy",
            "lane": "na jezdni", "layby": "zatoka postojowa", "on_kerb": "na chodniku",
            "half_on_kerb": "częściowo na chodniku", "shoulder": "na poboczu", "carports": "pod wiatami",
            "garage_boxes": "boksy garażowe", "sheds": "garaże", "garage": "garaż", "parallel": "równolegle",
            "diagonal": "ukośnie", "perpendicular": "prostopadle", "separate": "wydzielony parking",
            "yes": "dostępny", "no": "brak parkingu", "no_parking": "zakaz postoju",
            "no_stopping": "zakaz zatrzymywania się"
        ]
        return joined(value, titles: titles)
    }

    static func surface(_ value: String) -> String? {
        let titles = [
            "asphalt": "asfalt", "concrete": "beton", "concrete:plates": "płyty betonowe",
            "concrete:lanes": "pasy betonowe", "paving_stones": "kostka brukowa", "sett": "kostka kamienna",
            "cobblestone": "bruk", "unhewn_cobblestone": "kocie łby", "paved": "utwardzona",
            "unpaved": "nieutwardzona", "gravel": "tłuczeń", "fine_gravel": "drobny żwir",
            "pebblestone": "żwir", "compacted": "ubita", "ground": "gruntowa", "dirt": "gruntowa",
            "earth": "gruntowa", "mud": "błoto", "sand": "piasek", "grass": "trawa",
            "grass_paver": "płyty ażurowe", "wood": "drewno", "metal": "metal", "tartan": "tartan"
        ]
        return joined(value, titles: titles)
    }

    static func access(_ value: String) -> String? {
        let titles = [
            "yes": "publiczny", "public": "publiczny", "permissive": "publiczny", "customers": "dla klientów",
            "private": "prywatny", "no": "brak dostępu publicznego", "permit": "na zezwolenie",
            "residents": "dla mieszkańców", "destination": "tylko dojazd do celu", "delivery": "dla dostaw",
            "employees": "dla pracowników", "visitors": "dla odwiedzających", "designated": "wyznaczony",
            "disabled": "dla osób z niepełnosprawnością", "guests": "dla gości"
        ]
        return joined(value, titles: titles)
    }

    /// A rule of street parking, a fee or a restriction.
    static func rule(_ value: String) -> String? {
        let titles = [
            "yes": "tak", "no": "nie", "free": "bezpłatnie", "ticket": "z biletem", "disc": "z tarczą postojową",
            "residents": "dla mieszkańców", "customers": "dla klientów", "private": "prywatny",
            "loading": "tylko rozładunek", "loading_only": "tylko rozładunek", "charging_only": "tylko ładowanie pojazdów",
            "no_parking": "zakaz postoju", "no_stopping": "zakaz zatrzymywania się",
            "no_standing": "zakaz postoju", "none": "bez ograniczeń", "permit": "na zezwolenie",
            "designated": "wyznaczone pojazdy", "disabled": "dla osób z niepełnosprawnością"
        ]
        return joined(value, titles: titles)
    }

    /// `no @ (Mo-Fr 08:00-18:00); 2 hours @ (Sa)` → `nie: pn–pt 08:00–18:00; 2 godz.: sb`.
    static func condition(_ value: String) -> String {
        clauses(value).map { clause in
            let parts = clause.split(separator: "@", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let first = parts.first else { return clause }
            let result = rule(first) ?? access(first) ?? price(first)
            guard parts.count == 2 else { return result }
            let restriction = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "() "))
            return "\(result): \(schedule(restriction))"
        }.joined(separator: "; ")
    }

    /// `5 PLN/hour` → `5 zł/godz.`
    static func price(_ value: String) -> String {
        var text = value
        for (pattern, replacement) in [
            (#"(?i)\bPLN\b"#, "zł"), (#"(?i)\bEUR\b"#, "€"),
            (#"(?i)\s*(?:/|\bper\b)\s*(?:hours?|h)\b"#, "/godz."), (#"(?i)\s*(?:/|\bper\b)\s*(?:days?|d)\b"#, "/dzień"),
            (#"(?i)\s*(?:/|\bper\b)\s*(?:minutes?|min)\b"#, "/min"), (#"(?i)\s*(?:/|\bper\b)\s*months?\b"#, "/mies.")
        ] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return duration(text)
    }

    /// Readable form of an opening_hours rule, used when it cannot be evaluated.
    static func schedule(_ value: String) -> String {
        // Quoted comments are free text written for people.
        let pieces = value.components(separatedBy: "\"")
        return pieces.enumerated().map { index, piece in
            guard index.isMultiple(of: 2) else { return "„\(piece)”" }
            var text = piece
            for (pattern, replacement) in scheduleTerms {
                text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
            }
            return duration(text)
        }.joined()
    }

    private static let scheduleTerms: [(String, String)] = {
        let words = [
            "Mo": "pn", "Tu": "wt", "We": "śr", "Th": "czw", "Fr": "pt", "Sa": "sb", "Su": "nd",
            "PH": "święta", "SH": "ferie i wakacje", "off": "zamknięte", "closed": "zamknięte", "open": "otwarte",
            "unknown": "nieznane", "week": "tydzień", "easter": "Wielkanoc", "sunrise": "wschód słońca",
            "sunset": "zachód słońca", "dawn": "świt", "dusk": "zmierzch", "stay": "postój", "duration": "postój",
            "AND": "i", "Jan": "sty", "Feb": "lut", "Mar": "mar", "Apr": "kwi", "May": "maj", "Jun": "cze",
            "Jul": "lip", "Aug": "sie", "Sep": "wrz", "Oct": "paź", "Nov": "lis", "Dec": "gru"
        ]
        return [(#"24/7"#, "całodobowo"), (#"\s*\|\|\s*"#, " lub ")]
            + words.map { (#"\b"# + $0.key + #"\b"#, $0.value) }
            // Only ranges: a dash between digits, days or months.
            + [(#"(?<=[\p{L}\d])\s*-\s*(?=[\p{L}\d])"#, "–")]
    }()

    private static func duration(_ value: String) -> String {
        var text = value
        for (pattern, replacement) in [(#"(?i)(\d)\s*(?:hours?|hrs?|h)\b"#, "$1 godz."),
                                       (#"(?i)(\d)\s*(?:minutes?|mins?)\b"#, "$1 min"),
                                       (#"(?i)\b1\s*days?\b"#, "1 dzień"), (#"(?i)(\d)\s*days?\b"#, "$1 dni")] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return text
    }

    static func maxStay(_ value: String) -> String {
        rule(value) ?? duration(value)
    }

    static func cuisine(_ value: String) -> String? {
        let titles = [
            "polish": "polska", "pizza": "pizza", "italian": "włoska", "kebab": "kebab", "burger": "burgery",
            "sushi": "sushi", "japanese": "japońska", "chinese": "chińska", "asian": "azjatycka",
            "vietnamese": "wietnamska", "thai": "tajska", "indian": "indyjska", "turkish": "turecka",
            "greek": "grecka", "mexican": "meksykańska", "american": "amerykańska", "french": "francuska",
            "spanish": "hiszpańska", "georgian": "gruzińska", "ukrainian": "ukraińska", "korean": "koreańska",
            "mediterranean": "śródziemnomorska", "regional": "regionalna", "international": "międzynarodowa",
            "seafood": "owoce morza", "fish": "ryby", "fish_and_chips": "ryba z frytkami", "steak_house": "steki",
            "chicken": "kurczak", "barbecue": "grill", "grill": "grill", "sandwich": "kanapki", "pasta": "makarony",
            "noodle": "makarony azjatyckie", "ramen": "ramen", "soup": "zupy", "salad": "sałatki", "dumpling": "pierogi",
            "dumplings": "pierogi", "pierogi": "pierogi", "breakfast": "śniadania", "coffee_shop": "kawa", "coffee": "kawa",
            "tea": "herbata", "cake": "ciasta", "dessert": "desery", "ice_cream": "lody", "donut": "pączki",
            "pancake": "naleśniki", "crepe": "naleśniki", "waffle": "gofry", "juice": "soki",
            "vegetarian": "wegetariańska", "vegan": "wegańska", "european": "europejska", "arab": "arabska",
            "lebanese": "libańska", "balkan": "bałkańska", "hungarian": "węgierska", "czech": "czeska"
        ]
        return joined(value, titles: titles, dropsUnknown: true)
    }

    /// Payment tags as short Polish names, in a stable order.
    static func payments(in tags: [String: String]) -> [String]? {
        func accepts(_ names: [String]) -> Bool {
            names.contains { ["yes", "only"].contains(tags["payment:\($0)"]?.lowercased() ?? "") }
        }
        var values: [String] = []
        if accepts(["cash", "coins", "notes"]) { values.append("gotówka") }
        if accepts(["cards", "credit_cards", "debit_cards", "visa", "mastercard", "maestro", "visa_electron", "visa_debit"]) {
            values.append("karta")
        }
        if accepts(["contactless"]) { values.append("zbliżeniowo") }
        if accepts(["blik"]) { values.append("BLIK") }
        if accepts(["apple_pay"]) { values.append("Apple Pay") }
        if accepts(["google_pay"]) { values.append("Google Pay") }
        if accepts(["app"]) { values.append("aplikacja") }
        if accepts(["dkv", "uta", "fuel_cards", "routex"]) { values.append("karta paliwowa") }
        if tags["payment:cash"]?.lowercased() == "no" { values.append("bez gotówki") }
        return values.isEmpty ? nil : values
    }

    /// Connectors of a charging station, for example `Typ 2 × 2 · 22 kW`.
    static func chargingSockets(in tags: [String: String]) -> [String]? {
        let titles = [("type2", "Typ 2"), ("type2_cable", "Typ 2 z przewodem"), ("type2_combo", "CCS"),
                      ("chademo", "CHAdeMO"), ("type1", "Typ 1"), ("tesla_supercharger", "Tesla Supercharger"),
                      ("tesla_supercharger_ccs", "Tesla Supercharger CCS"), ("schuko", "Gniazdo 230 V"), ("typee", "Gniazdo 230 V")]
        let values = titles.compactMap { key, title -> String? in
            guard let count = tags["socket:\(key)"]?.lowercased(), !["no", "0"].contains(count) else { return nil }
            var text = title
            if let number = Int(count), number > 0 { text += " × \(number)" }
            if let output = tags["socket:\(key):output"],
               let match = output.range(of: #"\d+(?:[.,]\d+)?"#, options: .regularExpression),
               output.range(of: #"^\s*\d+(?:[.,]\d+)?\s*(?:kW)?\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil,
               let power = Double(output[match].replacingOccurrences(of: ",", with: ".")), power > 0, power <= 1_000 {
                text += " · \(power.formatted(FloatingPointFormatStyle<Double>(locale: Locale(identifier: "pl_PL")).precision(.fractionLength(0...1)))) kW"
            }
            return text
        }
        return values.isEmpty ? nil : values
    }

    private static func joined(_ value: String, titles: [String: String], dropsUnknown: Bool = false) -> String? {
        let keys = value.lowercased().split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        let known = keys.compactMap { titles[$0] }
        guard !known.isEmpty, dropsUnknown || known.count == keys.count else { return nil }
        var unique: [String] = []
        for title in known where !unique.contains(title) { unique.append(title) }
        return unique.joined(separator: ", ")
    }

    /// Splits on semicolons outside parentheses; a condition may contain its own.
    private static func clauses(_ value: String) -> [String] {
        var result: [String] = [], current = "", depth = 0
        for character in value {
            if character == "(" { depth += 1 } else if character == ")" { depth = max(0, depth - 1) }
            if character == ";", depth == 0 {
                result.append(current)
                current = ""
            } else { current.append(character) }
        }
        result.append(current)
        return result.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
