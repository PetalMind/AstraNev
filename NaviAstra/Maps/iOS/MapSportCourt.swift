#if os(iOS)
import Foundation
import simd

/// Schematyczne boisko w metrach od środka obrysu: x wzdłuż dłuższego boku.
/// Linie mają przepisowe wymiary, a mniejszy obrys zmniejsza je proporcjonalnie,
/// więc koła pozostają kołami. To symbol dyscypliny, a nie pomiar oznaczeń.
struct MapSportCourt {
    typealias Part = MapStreetFurnitureGeometry.Part
    enum Tone: String, CaseIterable { case apron, field, stripe, key }

    /// Pola wewnątrz obrysu, od spodu. Sam obrys ma ton `apron` albo `field`.
    private(set) var areas: [(ring: [SIMD2<Double>], tone: Tone)] = []
    private(set) var markings: [[SIMD2<Double>]] = []
    private(set) var equipment: [Part] = []
    var outlineTone: Tone { areas.isEmpty ? .field : .apron }

    private let length: Double
    private let width: Double

    init(sport: MapSportKind, length: Double, width: Double) {
        self.length = length
        self.width = width
        switch sport {
        case .soccer: soccer()
        case .basketball: basketball()
        case .tennis: tennis()
        case .volleyball: volleyball()
        case .handball: handball()
        case .badminton: badminton()
        case .padel: padel()
        default: break
        }
        // Nieznana dyscyplina lub kilka boisk w jednym obrysie: sama linia obwodowa.
        if markings.isEmpty {
            let margin = min(1, width * 0.05)
            box(-length / 2 + margin, -width / 2 + margin, length / 2 - margin, width / 2 - margin)
        }
    }

    // MARK: Dyscypliny

    private mutating func soccer() {
        guard width >= 12 else { return }
        let margin = min(3, max(0.8, width * 0.045))
        let l = length / 2 - margin, w = width / 2 - margin
        let s = min(1, 2 * l / 105, 2 * w / 68), full = s > 0.72
        area(-l, -w, l, w, .field)
        // Pasy koszenia, parzyste po obu stronach środka.
        let bands = max(4, Int((2 * l / max(4, 5.5 * s)).rounded() / 2) * 2)
        for band in stride(from: 0, to: bands, by: 2) {
            let step = 2 * l / Double(bands), x = -l + Double(band) * step
            area(x, -w, x + step, w, .stripe)
        }
        box(-l, -w, l, w)
        line(0, -w, 0, w)
        arc(.zero, 9.15 * s)
        spot(.zero)
        let goal = full ? 7.32 : (length >= 45 ? 5 : min(3, width * 0.3))
        for side in [-1.0, 1.0] {
            let depth = 16.5 * s, half = max(20.16 * s, goal / 2 + 1)
            box(side * l, -half, side * (l - depth), half)
            let penalty = SIMD2(side * (l - 11 * s), 0)
            spot(penalty)
            if full {
                box(side * l, -9.16 * s, side * (l - 5.5 * s), 9.16 * s)
                let angle = acos(5.5 / 9.15), middle = side < 0 ? 0 : Double.pi
                arc(penalty, 9.15 * s, from: middle - angle, to: middle + angle)
            }
            for y in [-w, w] {
                let start = side < 0 ? (y < 0 ? 0 : -Double.pi / 2) : (y < 0 ? Double.pi / 2 : Double.pi)
                arc(SIMD2(side * l, y), max(0.6, s), from: start, to: start + .pi / 2)
                if full { part(side * l, y, 0.05, 0.05, 0, 1.5, "flag") }
            }
            addGoal(x: side * l, side: side, opening: goal, height: full ? 2.44 : 2, depth: full ? 1.8 : 1.1)
        }
    }

    private mutating func handball() {
        guard let s = fit(40, 20) else { return }
        let l = 20 * s, w = 10 * s
        area(-l, -w, l, w, .field)
        box(-l, -w, l, w)
        line(0, -w, 0, w)
        for side in [-1.0, 1.0] {
            // Pole bramkowe i linia rzutów wolnych: ćwiartki wokół słupków.
            func throwLine(_ radius: Double) -> [SIMD2<Double>] {
                var points: [SIMD2<Double>] = []
                for (post, from) in [(-1.5, -Double.pi / 2), (1.5, 0.0)] {
                    for step in 0...10 {
                        let angle = from + Double(step) * .pi / 20
                        points.append(SIMD2(side * (l - cos(angle) * radius * s),
                                            max(-w, min(w, (post + sin(angle) * radius) * s))))
                    }
                }
                return points
            }
            let goalArea = throwLine(6)
            areas.append((goalArea + [goalArea[0]], .key))
            markings.append(goalArea)
            dash(throwLine(9))
            line(side * (l - 7 * s), -0.5 * s, side * (l - 7 * s), 0.5 * s)
            addGoal(x: side * l, side: side, opening: 3 * s, height: 2, depth: 1)
        }
    }

    private mutating func basketball() {
        // Prawie kwadratowe boisko ma zwykle jeden kosz.
        let half = length / width < 1.35
        guard let s = fit(half ? 14 : 28, 15) else { return }
        let l = (half ? 7 : 14) * s, w = 7.5 * s
        area(-l, -w, l, w, .field)
        for side in half ? [-1.0] : [-1.0, 1.0] {
            func x(_ distance: Double) -> Double { side * (l - distance * s) }
            let inward = side < 0 ? 0 : Double.pi, hoop = SIMD2(x(1.575), 0)
            area(x(0), -2.45 * s, x(5.8), 2.45 * s, .key)
            box(x(0), -2.45 * s, x(5.8), 2.45 * s)
            arc(SIMD2(x(5.8), 0), 1.8 * s, from: inward - .pi / 2, to: inward + .pi / 2)
            let angle = asin(6.6 / 6.75)
            var three = [SIMD2(x(0), 6.6 * s * side)]
            three += points(hoop, 6.75 * s, from: inward - angle, to: inward + angle)
            three.append(SIMD2(x(0), -6.6 * s * side))
            markings.append(three)
            // Słup, wysięgnik, tablica i obręcz.
            part(x(-0.1), 0, 0.16, 0.16, 0, 3.5, "steel")
            part((x(-0.1) + x(1.2)) / 2, 0, abs(x(1.2) - x(-0.1)), 0.10, 3.38, 3.5, "steel")
            part(x(1.2), 0, 0.06, 1.8, 2.9, 3.95, "board")
            for i in 0..<12 {
                let a = hoop + rotated(Double(i) * .pi / 6) * 0.23, b = hoop + rotated(Double(i + 1) * .pi / 6) * 0.23
                let d = simd_normalize(b - a), n = SIMD2(-d.y, d.x) * 0.02
                equipment.append(Part(outline: [a - n, b - n, b + n, a + n, a - n], base: 3.03, top: 3.08, material: "hoop"))
            }
        }
        box(-l, -w, l, w)
        if half { arc(SIMD2(l, 0), 1.8 * s, from: .pi / 2, to: .pi * 1.5) }
        else { line(0, -w, 0, w); arc(.zero, 1.8 * s) }
    }

    private mutating func tennis() {
        guard let s = fit(23.77, 10.97) else { return }
        let l = 11.885 * s, w = 5.485 * s, singles = 4.115 * s, service = 6.4 * s
        area(-l, -w, l, w, .field)
        box(-l, -w, l, w)
        for y in [-singles, singles] { line(-l, y, l, y) }
        for x in [-service, service] { line(x, -singles, x, singles) }
        line(-service, 0, service, 0)
        for side in [-1.0, 1.0] { line(side * l, 0, side * (l - 0.35), 0) }
        addNet(half: w + 0.5, bottom: 0.05, top: 1.0)
    }

    private mutating func volleyball() {
        guard let s = fit(18, 9) else { return }
        let l = 9 * s, w = 4.5 * s
        area(-l, -w, l, w, .field)
        area(-3 * s, -w, 3 * s, w, .key)
        box(-l, -w, l, w)
        for x in [-3 * s, 0, 3 * s] { line(x, -w, x, w) }
        addNet(half: w + 0.6, bottom: 1.43, top: 2.43)
    }

    private mutating func badminton() {
        guard let s = fit(13.4, 6.1) else { return }
        let l = 6.7 * s, w = 3.05 * s
        area(-l, -w, l, w, .field)
        box(-l, -w, l, w)
        for y in [-2.59 * s, 2.59 * s] { line(-l, y, l, y) }
        for side in [-1.0, 1.0] {
            line(side * 1.98 * s, -w, side * 1.98 * s, w)
            line(side * 5.94 * s, -w, side * 5.94 * s, w)
            line(side * 1.98 * s, 0, side * l, 0)
        }
        addNet(half: w, bottom: 0.79, top: 1.55)
    }

    private mutating func padel() {
        guard let s = fit(20, 10) else { return }
        let l = 10 * s, w = 5 * s
        area(-l, -w, l, w, .field)
        for x in [-6.95 * s, 6.95 * s] { line(x, -w, x, w) }
        line(-6.95 * s, 0, 6.95 * s, 0)
        box(-l, -w, l, w)
        addNet(half: w, bottom: 0.05, top: 0.9)
        // Klatka: ażurowa rama zamiast nieprzezroczystych szyb.
        for y in [-w, w] {
            for i in 0...10 { part(-l + Double(i) * l / 5, y, 0.07, 0.07, 0, 3, "steel") }
            for z in [1.5, 2.94] { part(0, y, 2 * l, 0.05, z, z + 0.06, "steel") }
        }
        for x in [-l, l] {
            for i in 1..<5 { part(x, -w + Double(i) * w * 0.4, 0.07, 0.07, 0, 3, "steel") }
            for z in [1.5, 2.94] { part(x, 0, 0.05, 2 * w, z, z + 0.06, "steel") }
        }
    }

    // MARK: Elementy

    /// Skala przepisowego pola w obrysie. `nil`, gdy obrys mieści kilka boisk albo jest za mały.
    private func fit(_ fieldLength: Double, _ fieldWidth: Double) -> Double? {
        guard length <= fieldLength * 2.1, width <= fieldWidth * 2.1 else { return nil }
        let scale = min(1, (length - 0.6) / fieldLength, (width - 0.6) / fieldWidth)
        return scale >= 0.4 ? scale : nil
    }

    private mutating func addGoal(x: Double, side: Double, opening: Double, height: Double, depth: Double) {
        let back = x + side * depth, half = opening / 2, middle = (x + back) / 2
        for y in [-half, half] {
            part(x, y, 0.12, 0.12, 0, height, "goal")
            part(middle, y, depth, 0.05, 0.02, 0.07, "steel")
            part(back, y, 0.06, 0.06, 0, height, "steel")
            for row in 1...4 { part(middle, y, depth, 0.03, height * Double(row) / 5, height * Double(row) / 5 + 0.03, "net") }
        }
        part(x, 0, 0.12, opening + 0.12, height - 0.12, height, "goal")
        part(back, 0, 0.05, opening, 0.02, 0.07, "steel")
        for row in 1...5 { part(back, 0, 0.03, opening, height * Double(row) / 5 - 0.03, height * Double(row) / 5, "net") }
        let columns = max(4, Int(opening / 0.6))
        for column in 1..<columns {
            let y = -half + opening * Double(column) / Double(columns)
            part(back, y, 0.03, 0.03, 0, height, "net")
            part(middle, y, depth, 0.03, height - 0.04, height - 0.01, "net")
        }
    }

    private mutating func addNet(half: Double, bottom: Double, top: Double) {
        for y in [-half, half] { part(0, y, 0.09, 0.09, 0, top + 0.06, "steel") }
        part(0, 0, 0.05, 2 * half, top - 0.07, top, "goal")
        for row in 0..<4 {
            let z = bottom + (top - bottom) * Double(row) / 4
            part(0, 0, 0.025, 2 * half, z, z + 0.025, "net")
        }
        let columns = max(6, Int(half * 2 / 0.5))
        for column in 1..<columns {
            part(0, -half + 2 * half * Double(column) / Double(columns), 0.025, 0.025, bottom, top, "net")
        }
    }

    private mutating func part(_ x: Double, _ y: Double, _ w: Double, _ d: Double,
                               _ base: Double, _ top: Double, _ material: String) {
        equipment.append(MapStreetFurnitureGeometry.box(x: x, y: y, width: w, depth: d, base: base, top: top, material: material))
    }

    private func rectangle(_ x: Double, _ y: Double, _ u: Double, _ v: Double) -> [SIMD2<Double>] {
        [SIMD2(x, y), SIMD2(u, y), SIMD2(u, v), SIMD2(x, v), SIMD2(x, y)]
    }

    private mutating func area(_ x: Double, _ y: Double, _ u: Double, _ v: Double, _ tone: Tone) {
        areas.append((rectangle(x, y, u, v), tone))
    }

    private mutating func box(_ x: Double, _ y: Double, _ u: Double, _ v: Double) { markings.append(rectangle(x, y, u, v)) }
    private mutating func line(_ x: Double, _ y: Double, _ u: Double, _ v: Double) { markings.append([SIMD2(x, y), SIMD2(u, v)]) }
    private mutating func spot(_ center: SIMD2<Double>) { arc(center, 0.12) }

    private mutating func dash(_ path: [SIMD2<Double>]) {
        for i in stride(from: 0, to: path.count - 1, by: 2) { markings.append([path[i], path[i + 1]]) }
    }

    private mutating func arc(_ center: SIMD2<Double>, _ radius: Double, from: Double = 0, to: Double = 2 * .pi) {
        markings.append(points(center, radius, from: from, to: to))
    }

    private func points(_ center: SIMD2<Double>, _ radius: Double, from: Double, to: Double) -> [SIMD2<Double>] {
        let steps = max(6, Int(abs(to - from) / (2 * .pi) * (radius < 0.5 ? 8 : 40)))
        return (0...steps).map { center + rotated(from + (to - from) * Double($0) / Double(steps)) * radius }
    }

    private func rotated(_ angle: Double) -> SIMD2<Double> { SIMD2(cos(angle), sin(angle)) }
}
#endif
