import Foundation

/// Short Polish sentences for spoken guidance. The router supplies names in the
/// nominative ("Skręć w lewo w Uniwersytecka"), so the app builds the sentence
/// itself and keeps the provider text only for manoeuvres it does not describe.
nonisolated enum VoiceGuidancePhrases {
    // MARK: Distances

    /// "Za 300 metrów ", or nil when the event is too close for a distance to help.
    static func distancePrefix(_ distance: Double) -> String? {
        guard distance.isFinite, distance >= 45 else { return nil }
        return "Za \(length(distance)) "
    }

    /// Rounded the way a passenger would say it; GPS precision does not justify more.
    static func length(_ distance: Double) -> String {
        let step: Double = distance < 100 ? 10 : distance < 400 ? 50 : 100
        let meters = Int((distance / step).rounded() * step)
        if meters == 1_000 { return "kilometr" }
        if meters == 1_500 { return "półtora kilometra" }
        if meters < 2_000 { return "\(meters) metrów" }
        let kilometers = Int((distance / 1_000).rounded())
        return "\(kilometers) \(plural(kilometers, one: "kilometr", few: "kilometry", many: "kilometrów"))"
    }

    static func plural(_ value: Int, one: String, few: String, many: String) -> String {
        if value == 1 { return one }
        let tens = value % 100
        return (2...4).contains(value % 10) && !(12...14).contains(tens) ? few : many
    }

    static func minutes(_ seconds: Double) -> String {
        let value = max(1, Int((seconds / 60).rounded()))
        return value == 1 ? "minutę" : "\(value) \(plural(value, one: "minutę", few: "minuty", many: "minut"))"
    }

    /// "sześćdziesięciu" after "do". The system voice reads digits only in the nominative.
    static func genitive(_ value: Int) -> String {
        guard (1...199).contains(value) else { return String(value) }
        let units = ["", "jednego", "dwóch", "trzech", "czterech", "pięciu", "sześciu", "siedmiu", "ośmiu", "dziewięciu",
                     "dziesięciu", "jedenastu", "dwunastu", "trzynastu", "czternastu", "piętnastu", "szesnastu",
                     "siedemnastu", "osiemnastu", "dziewiętnastu"]
        let tens = ["", "", "dwudziestu", "trzydziestu", "czterdziestu", "pięćdziesięciu", "sześćdziesięciu",
                    "siedemdziesięciu", "osiemdziesięciu", "dziewięćdziesięciu"]
        let rest = value % 100
        var words = value >= 100 ? ["stu"] : []
        words += rest < 20 ? [units[rest]] : [tens[rest / 10], rest % 10 == 1 ? "jeden" : units[rest % 10]]
        return words.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Joins an optional distance with a sentence that starts with a capital letter.
    static func sentence(_ text: String, distance: Double?) -> String {
        guard let prefix = distance.flatMap(distancePrefix), let first = text.first else { return text }
        // Keep abbreviations such as "STOP" or "MOP" intact.
        let isAcronym = text.dropFirst().first?.isUppercase == true
        return prefix + (isAcronym ? text : first.lowercased() + text.dropFirst())
    }

    // MARK: Roads

    /// "w ulicę Piotrkowską", "w aleję Adama Mickiewicza", "na drogę 488".
    static func onto(_ rawName: String) -> String? {
        let name = rawName.filter { !"„”“\"".contains($0) }.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let road = roadNumber(name) { return "na \(road)" }
        let words = name.split(separator: " ").map(String.init)
        let rest = words.dropFirst().joined(separator: " ")
        guard let first = words.first?.lowercased() else { return nil }
        let places: Set<String> = ["rondo", "most", "wiadukt", "osiedle", "bulwar", "skwer", "rynek", "węzeł"]
        guard !rest.isEmpty else { return places.contains(first) ? "na \(first)" : "w ulicę \(accusative(name))" }
        switch first {
        case "ulica", "ul.": return "w ulicę \(accusative(rest))"
        case "aleja", "al.": return "w aleję \(accusative(rest))"
        case "aleje": return "w \(name)"
        case "droga": return "w drogę \(accusative(rest))"
        case "trasa": return "na trasę \(accusative(rest))"
        case "szosa": return "na szosę \(accusative(rest))"
        case "obwodnica": return "na obwodnicę \(rest)"
        case "autostrada": return "na autostradę \(accusative(rest))"
        case "plac", "pl.": return "na plac \(rest)"
        case _ where places.contains(first): return "na \(first) \(rest)"
        default: return "w ulicę \(accusative(name))"
        }
    }

    static func roadNumber(_ name: String) -> String? {
        let compact = name.replacingOccurrences(of: " ", with: "").uppercased()
        guard compact.count <= 6, compact.contains(where: \.isNumber) else { return nil }
        // At most one trailing letter ("12a"), so "3 Maja" stays a street name.
        let digits = compact.drop(while: \.isLetter)
        guard digits.first?.isNumber == true,
              digits.dropFirst().dropLast().allSatisfy(\.isNumber),
              digits.last.map({ $0.isNumber || $0.isLetter }) == true else { return nil }
        let letters = compact.prefix(while: \.isLetter)
        switch letters {
        case "A": return "autostradę A\(digits)"
        case "S": return "drogę ekspresową S\(digits)"
        case "", "DK", "DW": return "drogę numer \(digits)"
        case "E": return "drogę E\(digits)"
        default: return nil
        }
    }

    /// Changes only forms that are certainly feminine adjectives. Surnames in the
    /// genitive ("Sienkiewicza", "Moniuszki", "Chopina") are already correct.
    static func accusative(_ name: String) -> String {
        let words = name.split(separator: " ").map(String.init)
        let common: Set<String> = ["długa", "krótka", "szeroka", "wysoka", "wielka", "mała", "biała", "zielona",
                                   "czerwona", "czarna", "złota", "srebrna", "stara", "prosta", "cicha", "boczna",
                                   "jasna", "nowa", "dolna", "górna", "główna", "polna", "leśna", "wodna"]
        let adjectives = words.map { word -> Bool in
            let value = word.lowercased()
            return common.contains(value) || ["ska", "cka", "dzka", "owa", "zna", "lna", "tna", "wna", "rna", "dna", "żna", "śna", "czna", "nia"]
                .contains(where: value.hasSuffix) && value.count > 4
        }
        guard !words.isEmpty, adjectives.allSatisfy({ $0 }) else { return name }
        return words.map { String($0.dropLast()) + "ą" }.joined(separator: " ")
    }

    // MARK: Manoeuvres

    static func ordinalExit(_ count: Int) -> String {
        let ordinals = ["pierwszym", "drugim", "trzecim", "czwartym", "piątym", "szóstym", "siódmym", "ósmym"]
        return ordinals.indices.contains(count - 1) ? "\(ordinals[count - 1]) zjazdem" : "zjazdem numer \(count)"
    }

    /// The action alone, used right before the junction and in "potem" chains.
    static func action(_ maneuver: Maneuver) -> String? {
        switch maneuver.kind {
        case .roundaboutEnter:
            guard let count = maneuver.roundabout?.exitCount, count > 0 else { return "Wjedź na rondo" }
            return "Na rondzie zjedź \(ordinalExit(count))"
        case .roundaboutExit: return "Zjedź z ronda"
        case .none, .start, .startRight, .startLeft, .becomes: return nil
        default: return maneuver.kind.instructionTitle
        }
    }

    /// The action with the road or signposted direction, without a final full stop.
    static func full(_ maneuver: Maneuver, following: Maneuver? = nil) -> String? {
        guard var text = action(maneuver) else { return nil }
        let toward = direction(maneuver)
        switch maneuver.kind {
        case .roundaboutEnter:
            if let toward { return "\(text), \(toward)" }
            guard following?.kind == .roundaboutExit, let road = following?.streetName.flatMap(onto) else { return text }
            return "\(text) \(road)"
        case .roundaboutExit, .destination, .destinationRight, .destinationLeft, .ferryEnter, .ferryExit:
            return text
        case .exitRight, .exitLeft, .rampRight, .rampLeft, .rampStraight:
            if maneuver.kind == .exitRight || maneuver.kind == .exitLeft,
               let number = maneuver.exitNumber, number.first?.isNumber == true { text += " zjazdem \(number)" }
            if let road = maneuver.exitRoad.flatMap(roadNumber) { text += " na \(road)" }
        case .stayRight, .stayLeft, .stayStraight, .straight:
            break
        case .merge:
            if let road = maneuver.streetName.flatMap(roadNumber) { text += " na \(road)" }
        default:
            let names = (maneuver.information?.beginStreetNames ?? []) + maneuver.streetNames
            if let road = names.first(where: { !$0.isEmpty }).flatMap(onto) { text += " \(road)" }
        }
        return toward.map { "\(text), \($0)" } ?? text
    }

    private static func direction(_ maneuver: Maneuver) -> String? {
        var towns = maneuver.information?.exitDirections ?? []
        if towns.isEmpty, let toward = maneuver.exitToward { towns = [toward] }
        // Two names fit on one breath; road numbers on signs only lengthen it.
        let spoken = towns.filter { !$0.isEmpty && roadNumber($0) == nil }.prefix(2)
        return spoken.isEmpty ? nil : "kierunek \(spoken.joined(separator: ", "))"
    }

    /// Warns about the second turn when there is no time for a separate announcement.
    static func chained(_ following: Maneuver?, distance: Double?, speed: Double) -> String? {
        guard let following, let distance, distance.isFinite, distance > 0,
              distance <= max(120, max(0, speed) * 8),
              !following.kind.isRoundabout || following.kind == .roundaboutEnter,
              ![.straight, .stayStraight, .merge, .destination, .destinationRight, .destinationLeft]
                .contains(following.kind),
              let action = action(following), let first = action.first else { return nil }
        return "Potem od razu \(first.lowercased())\(action.dropFirst())."
    }

    /// "Trzymaj się prawej strony" already covers a single outer lane; name lanes only when they add something.
    static func lanes(_ guidance: LaneGuidance?, for maneuver: Maneuver) -> String? {
        guard let text = guidance?.spokenInstruction else { return nil }
        guard maneuver.kind == .stayRight || maneuver.kind == .stayLeft, text.hasPrefix("Trzymaj się") else { return text }
        guard guidance?.selectedIndices.count ?? 0 > 1 else { return nil }
        return "Jedź jednym z" + text.dropFirst("Trzymaj się".count)
    }

    // MARK: Alerts

    static func alert(_ alert: RoadSafetyAlert) -> String {
        let limit = alert.speedLimitKph.map { ", ograniczenie do \(genitive($0))" } ?? ""
        switch alert.type {
        case .speedCamera: return "Fotoradar" + limit
        case .averageSpeedStart: return "Początek odcinkowego pomiaru prędkości" + limit
        case .averageSpeedEnd: return "Koniec odcinkowego pomiaru prędkości"
        case .redLightCamera: return "Kamera na światłach"
        case .stopSign: return "Znak STOP"
        case .speedLimitSign where alert.signCode?.hasSuffix("B-34") != true:
            return alert.speedLimitKph.map { "Ograniczenie prędkości do \(genitive($0))" } ?? alert.title
        case .speedLimitChange:
            return alert.speedLimitKph.map { "Ograniczenie prędkości do \(genitive($0))" } ?? alert.title
        default: return alert.title
        }
    }
}

/// One warning in time to react and, for cameras only, one short reminder.
nonisolated enum RoadAlertVoicePolicy {
    static func stage(distance: Double, speed: Double, isEnforcement: Bool) -> Int? {
        guard distance.isFinite, distance >= 0 else { return nil }
        let speed = speed.isFinite ? max(0, speed) : 0
        if isEnforcement, distance <= min(220, max(60, speed * 6)) { return 1 }
        return distance <= min(1_200, max(400, speed * 35)) ? 0 : nil
    }
}

/// Speaks only after a sustained, clear excess, then stays quiet for a while.
nonisolated struct SpeedLimitVoiceReminder {
    private var exceededSince: Date?
    private var lastReminder: (limit: Int, date: Date)?

    mutating func shouldRemind(speed: Double, limit: Int?, at date: Date) -> Bool {
        guard let limit, limit > 0, speed.isFinite, speed * 3.6 > Double(limit) + 10 else {
            exceededSince = nil
            return false
        }
        guard let start = exceededSince else { exceededSince = date; return false }
        guard date.timeIntervalSince(start) >= 5 else { return false }
        if let lastReminder, date.timeIntervalSince(lastReminder.date) < (lastReminder.limit == limit ? 300 : 60) {
            return false
        }
        lastReminder = (limit, date)
        return true
    }
}
