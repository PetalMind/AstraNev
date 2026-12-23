#if os(iOS)
import Foundation

/// O pokazaniu punktu decyduje wolne miejsce wokół niego, a nie sam poziom zbliżenia.
/// Na wsi sklep widać wcześniej, a w centrum ustępuje ważniejszym sąsiadom aż do dalszego
/// zbliżenia. Próg zależy od położenia punktów, więc przesuwanie i przechylanie go nie zmienia.
nonisolated enum MapPOISpacing {
    struct Candidate {
        let latitude: Double
        let longitude: Double
        /// Najwcześniejsze zbliżenie wynikające z ważności.
        let floor: Double
        /// Punkty tego samego rodzaju potrzebują większego odstępu.
        let kind: Int
    }

    static let firstLevel = 12.0
    /// Od tego zbliżenia widać wszystko, co się mieści. Resztę rozstrzygają kolizje symboli.
    static let lastLevel = 19.0
    private static let sameKindFactor = 1.6

    /// Najmniejszy odstęp między środkami ikon, w punktach ekranu.
    static func spacing(at level: Double) -> Double {
        let stops: [(level: Double, value: Double)] = [(15, 92), (16, 80), (17, 60), (18, 42), (lastLevel, 0)]
        guard let next = stops.firstIndex(where: { level < $0.level }) else { return 0 }
        guard next > 0 else { return stops[0].value }
        let from = stops[next - 1], to = stops[next]
        return from.value + (to.value - from.value) * (level - from.level) / (to.level - from.level)
    }

    /// Kandydaci muszą być ułożeni od najważniejszego. Raz pokazany punkt zostaje przy dalszym zbliżaniu.
    static func thresholds(for candidates: [Candidate]) -> [Double] {
        var result = [Double](repeating: lastLevel, count: candidates.count)
        guard let first = candidates.first else { return result }
        // Jedna skala dla całego widoku wystarcza: w jego obrębie cosinus prawie się nie zmienia.
        let east = 111_320 * max(0.1, cos(first.latitude * .pi / 180))
        let points = candidates.map { (x: ($0.longitude - first.longitude) * east, y: ($0.latitude - first.latitude) * 111_320) }
        let metersPerPoint = 78_271.517 * max(0.1, cos(first.latitude * .pi / 180))

        struct Cell: Hashable { let x, y: Int }
        var waiting = Array(candidates.indices)
        var shown: [Int] = []
        var level = firstLevel
        while level < lastLevel, !waiting.isEmpty {
            let general = spacing(at: level) * metersPerPoint / pow(2, level)
            let sameKind = general * sameKindFactor
            func cell(_ index: Int) -> Cell {
                Cell(x: Int((points[index].x / sameKind).rounded(.down)), y: Int((points[index].y / sameKind).rounded(.down)))
            }
            var grid: [Cell: [Int]] = [:]
            for index in shown { grid[cell(index), default: []].append(index) }
            func isFree(_ index: Int, _ center: Cell) -> Bool {
                for x in center.x - 1...center.x + 1 {
                    for y in center.y - 1...center.y + 1 {
                        for other in grid[Cell(x: x, y: y)] ?? [] {
                            let dx = points[other].x - points[index].x, dy = points[other].y - points[index].y
                            let limit = candidates[other].kind == candidates[index].kind ? sameKind : general
                            if dx * dx + dy * dy < limit * limit { return false }
                        }
                    }
                }
                return true
            }
            waiting.removeAll { index in
                guard candidates[index].floor <= level else { return false }
                let center = cell(index)
                guard isFree(index, center) else { return false }
                grid[center, default: []].append(index)
                shown.append(index)
                result[index] = level
                return true
            }
            level += 0.5
        }
        return result
    }
}
#endif
