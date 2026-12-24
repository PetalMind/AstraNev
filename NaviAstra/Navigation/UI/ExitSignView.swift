import SwiftUI

/// Treść tablicy przed zjazdem: numer, drogi i kierunki z danych trasy.
nonisolated struct ExitSign: Equatable, Sendable {
    nonisolated struct Road: Equatable, Sendable, Identifiable {
        nonisolated enum Kind: Equatable, Sendable { case national, regional, european }
        let name: String
        let kind: Kind
        var id: String { name }
    }

    let number: String?
    let roads: [Road]
    let directions: [String]
    /// W Polsce tablice prowadzące na autostradę są niebieskie, a pozostałe zielone.
    let leadsToMotorway: Bool

    init?(_ maneuver: Maneuver?) {
        guard let maneuver else { return nil }
        let information = maneuver.information
        func values(_ list: [String]?, _ single: String?) -> [String] {
            var seen = Set<String>()
            return ((list?.isEmpty == false ? list : nil) ?? single.map { [$0] } ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && seen.insert($0).inserted }
        }
        let signed = values(information?.exitRoads, maneuver.exitRoad)
            + values(information?.exitDirections, maneuver.exitToward)
        var roads: [Road] = []
        var directions: [String] = []
        for text in signed {
            if let road = Self.road(text) {
                if !roads.contains(road) { roads.append(road) }
            } else if !directions.contains(text) {
                directions.append(text)
            }
        }
        if directions.isEmpty { directions = values(information?.exitNames, nil) }
        let number = values(information?.exitNumbers, maneuver.exitNumber).first
        guard number != nil || !roads.isEmpty || !directions.isEmpty else { return nil }
        self.number = number
        self.roads = Array(roads.prefix(3))
        self.directions = Array(directions.prefix(3))
        leadsToMotorway = roads.contains { $0.name.hasPrefix("A") }
    }

    /// Kolor tarczy: krajowe, ekspresowe i autostrady są czerwone, wojewódzkie żółte, europejskie zielone.
    private static func road(_ text: String) -> Road? {
        guard VoiceGuidancePhrases.roadNumber(text) != nil else { return nil }
        let compact = text.replacingOccurrences(of: " ", with: "").uppercased()
        let letters = String(compact.prefix(while: \.isLetter))
        let digits = String(compact.drop(while: \.isLetter))
        switch letters {
        case "E": return Road(name: compact, kind: .european)
        case "DW": return Road(name: digits, kind: .regional)
        case "DK": return Road(name: digits, kind: .national)
        case "": return Road(name: digits, kind: digits.filter(\.isNumber).count >= 3 ? .regional : .national)
        default: return Road(name: compact, kind: .national)
        }
    }

    var accessibilityText: String {
        [number.map { "Zjazd \($0)" },
         roads.isEmpty ? nil : "droga \(roads.map(\.name).joined(separator: ", "))",
         directions.isEmpty ? nil : "kierunek \(directions.joined(separator: ", "))"]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

/// Tablica w barwach polskich znaków, żeby kierowca dopasował ją do tej nad drogą.
struct ExitSignView: View {
    let sign: ExitSign
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 6 : 9) {
            if let number = sign.number {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(compact ? .caption2 : .footnote, weight: .heavy))
                    Text(number).monospacedDigit()
                }
                .padding(.horizontal, compact ? 5 : 7)
                .padding(.vertical, 2)
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white, lineWidth: 1.5))
                .fixedSize()
            }
            ForEach(sign.roads) { road in
                Text(road.name)
                    .monospacedDigit()
                    .foregroundStyle(road.kind == .regional ? Color.black : .white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(color(of: road.kind), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(.white.opacity(0.9), lineWidth: 1))
                    .fixedSize()
            }
            if !sign.directions.isEmpty {
                Text(sign.directions.joined(separator: " · "))
                    .lineLimit(compact ? 1 : 2)
                    .minimumScaleFactor(0.8)
            }
        }
        .font(.system(compact ? .footnote : .headline, weight: .bold))
        .foregroundStyle(.white)
        .padding(.horizontal, compact ? 8 : 12)
        .padding(.vertical, compact ? 4 : 8)
        .background(Color(naviHex: sign.leadsToMotorway
                          ? NaviAstraColorPalette.motorwaySign : NaviAstraColorPalette.exitSign),
                    in: RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: compact ? 6 : 8, style: .continuous)
            .inset(by: 1.5)
            .strokeBorder(.white.opacity(0.85), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sign.accessibilityText)
    }

    private func color(of kind: ExitSign.Road.Kind) -> Color {
        switch kind {
        case .national: Color(naviHex: NaviAstraColorPalette.nationalRoadShield)
        case .regional: Color(naviHex: NaviAstraColorPalette.regionalRoadShield)
        case .european: Color(naviHex: NaviAstraColorPalette.exitSign)
        }
    }
}
