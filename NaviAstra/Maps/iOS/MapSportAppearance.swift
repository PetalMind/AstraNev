#if os(iOS)
import UIKit

/// A discipline comes from a provider tag, never from a name or the shape of a pitch.
enum MapSportKind: String, CaseIterable {
    case soccer, basketball, tennis, volleyball, handball, badminton, tableTennis
    case padel, athletics, swimming, baseball, rugby, hockey, golf, skating, fitness, multi, other

    static func resolve(layer: String, attributes: [String: Any]) -> Self? {
        guard layer == "poi_sport" || layer == "poi" else { return nil }
        let raw = attributes["sport"] as? String
            ?? (layer == "poi_sport" ? attributes["class"] as? String
                : (attributes["subclass"] as? String ?? attributes["class"] as? String))
        guard let raw else { return layer == "poi_sport" ? .other : nil }
        let values = raw.lowercased().split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if values.count > 1 { return .multi }
        switch values.first ?? "" {
        case "soccer", "futsal": return .soccer
        case "basketball": return .basketball
        case "tennis": return .tennis
        case "volleyball", "beachvolleyball": return .volleyball
        case "handball": return .handball
        case "badminton": return .badminton
        case "table_tennis": return .tableTennis
        case "padel": return .padel
        case "athletics", "running": return .athletics
        case "swimming": return .swimming
        case "baseball", "softball": return .baseball
        case "rugby", "rugby_union", "rugby_league": return .rugby
        case "hockey", "field_hockey", "ice_hockey": return .hockey
        case "golf": return .golf
        case "skateboard", "skating", "ice_skating", "roller_skating": return .skating
        case "fitness", "gymnastics": return .fitness
        case "multi": return .multi
        default: return layer == "poi_sport" ? .other : nil
        }
    }

    var title: String {
        switch self {
        case .soccer: "Piłka nożna"
        case .basketball: "Koszykówka"
        case .tennis: "Tenis"
        case .volleyball: "Siatkówka"
        case .handball: "Piłka ręczna"
        case .badminton: "Badminton"
        case .tableTennis: "Tenis stołowy"
        case .padel: "Padel"
        case .athletics: "Lekkoatletyka"
        case .swimming: "Pływanie"
        case .baseball: "Baseball"
        case .rugby: "Rugby"
        case .hockey: "Hokej"
        case .golf: "Golf"
        case .skating: "Sporty na rolkach, łyżwach i deskorolce"
        case .fitness: "Ćwiczenia i gimnastyka"
        case .multi: "Obiekt wielofunkcyjny"
        case .other: "Obiekt sportowy"
        }
    }

    var symbol: String {
        switch self {
        case .soccer: "soccerball"
        case .basketball: "basketball.fill"
        case .tennis, .padel: "tennis.racket"
        case .volleyball: "volleyball.fill"
        case .handball: "figure.handball"
        case .badminton: "figure.badminton"
        case .tableTennis: "figure.table.tennis"
        case .athletics: "figure.run"
        case .swimming: "figure.pool.swim"
        case .baseball: "baseball.fill"
        case .rugby: "figure.rugby"
        case .hockey: "figure.hockey"
        case .golf: "figure.golf"
        case .skating: "figure.skating"
        case .fitness: "dumbbell.fill"
        case .multi, .other: "sportscourt.fill"
        }
    }

    func colorHex(dark: Bool) -> UInt32 {
        switch self {
        case .soccer: dark ? 0x4C8063 : 0x81B284
        case .basketball: dark ? 0x946B50 : 0xCF9974
        case .tennis, .padel: dark ? 0x4B7C88 : 0x77AFBB
        case .volleyball: dark ? 0x94845A : 0xCCB881
        case .handball: dark ? 0x79648C : 0xAC96BE
        default: dark ? 0x62816A : 0x91AF8D
        }
    }

    /// Nawierzchnia pod liniami; ikona punktu zachowuje `colorHex`.
    func surfaceHex(_ tone: MapSportCourt.Tone, dark: Bool) -> UInt32 {
        // Fiolet znacznika piłki ręcznej jest zbyt mocny dla dużej powierzchni.
        let field = self == .handball ? (dark ? 0x586985 : 0x9DAFCB) : colorHex(dark: dark)
        switch tone {
        case .field: return field
        case .stripe: return Self.blend(field, 0xFFFFFF, dark ? 0.05 : 0.12)
        case .key: return Self.blend(field, 0x1A2530, dark ? 0.18 : 0.14)
        case .apron:
            // Trawa przechodzi w pobocze, a twarde korty otacza stonowana zieleń.
            return self == .soccer ? Self.blend(field, 0x4A6B45, dark ? 0.20 : 0.14) : (dark ? 0x3F5848 : 0xA9C3A3)
        }
    }

    private static func blend(_ from: UInt32, _ to: UInt32, _ amount: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { result, shift in
            let a = Double((from >> UInt32(shift)) & 255), b = Double((to >> UInt32(shift)) & 255)
            return result | UInt32((a + (b - a) * amount).rounded()) << UInt32(shift)
        }
    }

    func imageName(dark: Bool) -> String { "naviastra-sport-\(rawValue)-\(dark)" }

    @MainActor func image(dark: Bool) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 36, height: 36)).image { context in
            context.cgContext.setFillColor(UIColor(naviHex: colorHex(dark: dark)).cgColor)
            context.cgContext.fillEllipse(in: CGRect(x: 2, y: 2, width: 32, height: 32))
            let glyph = UIImage(systemName: symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
                ?? UIImage(systemName: "sportscourt.fill")
            glyph?.withTintColor(.white, renderingMode: .alwaysOriginal)
                .draw(in: CGRect(x: 9, y: 9, width: 18, height: 18))
        }
    }
}
#endif
