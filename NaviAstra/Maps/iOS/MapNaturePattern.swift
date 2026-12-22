#if os(iOS)
import Foundation

/// Bezszwowe, półprzezroczyste wzory wody, trawy i koron drzew.
/// Kolor podłoża zostaje w warstwie mapy, a wzór dodaje tylko światło i cień.
/// To dekoracja kartograficzna: nie opisuje fal, gatunków ani położenia drzew.
nonisolated enum MapNaturePattern {
    nonisolated enum Material: Hashable {
        case water, grass
        case canopy(Leaf)
    }
    /// Nieznany typ liści dostaje te same neutralne korony co las liściasty.
    nonisolated enum Leaf: String, CaseIterable { case neutral, needleleaved, mixed }

    /// Rozmiar w pikselach. Obraz ma skalę 2, więc kafel zajmuje połowę tej liczby punktów.
    static func size(_ material: Material) -> Int { material == .water ? 512 : 384 }

    /// Piksele RGBA z kanałami przemnożonymi przez krycie.
    static func pixels(_ material: Material, dark: Bool) -> [UInt8] {
        var canvas = Canvas(size: size(material))
        switch material {
        case .water: drawWater(on: &canvas, dark: dark)
        case .grass: drawGrass(on: &canvas, dark: dark)
        case .canopy(let leaf): drawCanopy(on: &canvas, leaf: leaf, dark: dark)
        }
        return canvas.bytes
    }

    /// Wszystkie wzory naraz, po jednym na rdzeń procesora.
    static func pixels(_ variants: [(material: Material, dark: Bool)]) -> [[UInt8]] {
        var results = [[UInt8]](repeating: [], count: variants.count)
        results.withUnsafeMutableBufferPointer { buffer in
            // Każdy przebieg zapisuje wyłącznie własny element.
            nonisolated(unsafe) let output = buffer
            DispatchQueue.concurrentPerform(iterations: variants.count) { index in
                output[index] = pixels(variants[index].material, dark: variants[index].dark)
            }
        }
        return results
    }

    // MARK: - Woda

    /// Długie, miękkie zmarszczki. Każda fala ma całkowitą liczbę okresów w kaflu,
    /// więc krawędzie zawsze się schodzą.
    private static func drawWater(on canvas: inout Canvas, dark: Bool) {
        let size = canvas.size
        let light: RGB = dark ? (0.55, 0.78, 0.88) : (1, 1, 1)
        let deep: RGB = dark ? (0.03, 0.09, 0.15) : (0.16, 0.48, 0.66)
        let turn = 2 * Float.pi / Float(size)
        // Osobne tablice kolumn i wierszy ograniczają liczbę sinusów w pętli.
        let waves: [(x: Float, y: Float, phase: Float, bend: Float)] = [
            (1, 9, 0.4, 1.5), (-2, 13, 2.1, 1.1), (3, 17, 4.4, 0.8)
        ]
        for y in 0..<size {
            let v = Float(y) * turn
            for x in 0..<size {
                let u = Float(x) * turn
                let bendA = sin(2 * u + v + 0.6) + 0.6 * sin(3 * u - 2 * v + 2.4)
                let bendB = sin(3 * u + 2 * v + 4.1)
                var height: Float = 0
                for wave in waves {
                    height += sin(wave.x * u + wave.y * v + wave.phase + wave.bend * bendA + 0.5 * bendB)
                }
                height /= 3
                // Grzbiety łączą się w krótkie pasma zamiast równych linii.
                let group = 0.5 + 0.5 * sin(2 * u - 3 * v + 1.3 * bendB + 1.9)
                let crest = smooth(height, 0.34, 0.86) * (0.25 + 0.75 * group)
                let trough = smooth(-height, 0.10, 0.90)
                canvas.blend(x, y, deep, trough * (dark ? 0.30 : 0.15))
                canvas.blend(x, y, light, crest * (dark ? 0.30 : 0.70))
            }
        }
    }

    // MARK: - Trawa

    private static func drawGrass(on canvas: inout Canvas, dark: Bool) {
        let size = canvas.size
        let turn = 2 * Float.pi / Float(size)
        let shade: RGB = dark ? (0.04, 0.10, 0.06) : (0.30, 0.50, 0.20)
        let light: RGB = dark ? (0.50, 0.68, 0.46) : (0.98, 1, 0.86)
        // Łagodne plamy jaśniejszej i ciemniejszej murawy.
        for y in 0..<size {
            let v = Float(y) * turn
            for x in 0..<size {
                let u = Float(x) * turn
                let patch = sin(2 * u + 1.4 * sin(v + 0.7)) + sin(2 * v + 1.2 * sin(2 * u + 2.2))
                    + 0.6 * sin(3 * u - 2 * v + 4)
                canvas.blend(x, y, shade, smooth(patch, 0.1, 2.2) * (dark ? 0.26 : 0.15))
                canvas.blend(x, y, light, smooth(-patch, 0.1, 2.2) * (dark ? 0.07 : 0.26))
            }
        }
        // Kępki po trzy źdźbła; mniejsze i rzadsze niż symbole mokradeł.
        var random = Random(state: 43)
        let blade: RGB = dark ? (0.45, 0.62, 0.42) : (0.33, 0.55, 0.24)
        for (x, y) in scattered(columns: 9, size: size, random: &random) {
            let height = 7 + 5 * random.next()
            let lean = (random.next() - 0.5) * 3
            for side in [-1, 0, 1] as [Float] {
                canvas.line(from: (x + side * 2.2, y),
                            to: (x + side * 5 + lean, y - height * (side == 0 ? 1 : 0.72)),
                            width: 1.7, color: blade, alpha: dark ? 0.34 : 0.42)
            }
        }
    }

    // MARK: - Korony

    /// Widok lasu z góry: cień, ciemny brzeg korony i światło od północnego zachodu.
    private static func drawCanopy(on canvas: inout Canvas, leaf: Leaf, dark: Bool) {
        var random = Random(state: 71)
        let shadow: RGB = dark ? (0.02, 0.05, 0.04) : (0.12, 0.25, 0.14)
        var crowns = scattered(columns: 9, size: canvas.size, random: &random).map { point in
            (x: point.0, y: point.1, radius: 17 + 10 * random.next(), tone: random.next(), turn: random.next() * 6.28)
        }
        // Korony położone niżej na ekranie zasłaniają dalsze.
        crowns.sort { $0.y < $1.y }
        for crown in crowns {
            canvas.disc(x: crown.x + 5, y: crown.y + 6, radius: crown.radius * 1.04,
                        softness: 7, color: { _, _ in (shadow, dark ? 0.42 : 0.30) })
        }
        for (index, crown) in crowns.enumerated() {
            let needles = leaf == .needleleaved || (leaf == .mixed && index.isMultiple(of: 2))
            let base = crownColor(tone: crown.tone, needles: needles, dark: dark)
            let radius = needles ? crown.radius * 0.86 : crown.radius
            let lobes: Float = needles ? 11 : 6
            let depth: Float = needles ? 0.15 : 0.07
            canvas.disc(x: crown.x, y: crown.y, radius: radius * (1 + depth), softness: 1.6, outline: { angle in
                (1 + depth * sin(lobes * angle + crown.turn)) / (1 + depth)
            }, color: { dx, dy in
                // Kopuła: jasna od strony światła, ciemniejsza przy przeciwległym brzegu.
                let distance = min(1, (dx * dx + dy * dy).squareRoot())
                let facing = -(dx + dy) * 0.5
                var light = 0.98 + facing * 0.34 - distance * distance * 0.16
                if needles { light += (1 - distance) * 0.10 }
                else { light += 0.05 * sin(dx * 9 + crown.turn) * sin(dy * 8 - crown.turn) }
                return ((base.0 * light, base.1 * light, base.2 * light), 0.96)
            })
        }
    }

    /// Kilka naturalnych zieleni. Ten sam zestaw barwi modele 3D.
    static func crownColor(tone: Float, needles: Bool, dark: Bool) -> (Float, Float, Float) {
        let day: [RGB] = needles
            ? [(0.31, 0.49, 0.37), (0.35, 0.53, 0.38), (0.29, 0.46, 0.39)]
            : [(0.47, 0.66, 0.36), (0.55, 0.71, 0.39), (0.42, 0.61, 0.37), (0.60, 0.73, 0.43)]
        let color = day[min(day.count - 1, Int(max(0, tone) * Float(day.count)))]
        return dark ? (color.0 * 0.44, color.1 * 0.47, color.2 * 0.56) : color
    }

    // MARK: - Narzędzia

    typealias RGB = (Float, Float, Float)

    private static func smooth(_ value: Float, _ start: Float, _ end: Float) -> Float {
        let t = max(0, min(1, (value - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    /// Równomierne, lecz nieregularne punkty: jeden losowo przesunięty w każdej komórce.
    private static func scattered(columns: Int, size: Int, random: inout Random) -> [(Float, Float)] {
        let cell = Float(size) / Float(columns)
        var points: [(Float, Float)] = []
        for row in 0..<columns {
            for column in 0..<columns {
                let offset: Float = row.isMultiple(of: 2) ? 0.5 : 0
                points.append(((Float(column) + 0.5 + offset + (random.next() - 0.5) * 0.62) * cell,
                               (Float(row) + 0.5 + (random.next() - 0.5) * 0.62) * cell))
            }
        }
        return points
    }

    private nonisolated struct Random {
        var state: UInt32
        mutating func next() -> Float {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Float((state >> 8) & 0xFFFF) / 65_535
        }
    }

    /// Płótno zawijające rysunek na przeciwległą krawędź kafla.
    private nonisolated struct Canvas {
        let size: Int
        private var values: [Float]

        init(size: Int) {
            self.size = size
            values = Array(repeating: 0, count: size * size * 4)
        }

        mutating func blend(_ x: Int, _ y: Int, _ color: RGB, _ alpha: Float) {
            guard alpha > 0.002 else { return }
            let column = ((x % size) + size) % size, row = ((y % size) + size) % size
            let index = (row * size + column) * 4, rest = 1 - alpha
            values[index] = values[index] * rest + color.0 * alpha
            values[index + 1] = values[index + 1] * rest + color.1 * alpha
            values[index + 2] = values[index + 2] * rest + color.2 * alpha
            values[index + 3] = values[index + 3] * rest + alpha
        }

        /// `color` dostaje położenie względem środka w promieniach.
        mutating func disc(x: Float, y: Float, radius: Float, softness: Float,
                           outline: (Float) -> Float = { _ in 1 },
                           color: (Float, Float) -> (RGB, Float)) {
            let reach = Int((radius + softness).rounded(.up))
            let centerX = Int(x), centerY = Int(y)
            for row in (centerY - reach)...(centerY + reach) {
                for column in (centerX - reach)...(centerX + reach) {
                    let dx = Float(column) - x, dy = Float(row) - y
                    let distance = (dx * dx + dy * dy).squareRoot()
                    guard distance < radius + softness else { continue }
                    let edge = radius * outline(atan2(dy, dx))
                    let cover = 1 - MapNaturePattern.smooth(distance, edge - softness, edge + softness)
                    guard cover > 0 else { continue }
                    let (value, alpha) = color(dx / radius, dy / radius)
                    blend(column, row, value, alpha * cover)
                }
            }
        }

        mutating func line(from a: (Float, Float), to b: (Float, Float), width: Float, color: RGB, alpha: Float) {
            let half = width / 2 + 0.8
            let dx = b.0 - a.0, dy = b.1 - a.1
            let length = max(0.001, dx * dx + dy * dy)
            for row in Int(min(a.1, b.1) - half)...Int(max(a.1, b.1) + half) {
                for column in Int(min(a.0, b.0) - half)...Int(max(a.0, b.0) + half) {
                    let px = Float(column) - a.0, py = Float(row) - a.1
                    let t = max(0, min(1, (px * dx + py * dy) / length))
                    let x = px - dx * t, y = py - dy * t
                    let distance = (x * x + y * y).squareRoot()
                    // Źdźbło zwęża się ku końcowi.
                    let cover = 1 - MapNaturePattern.smooth(distance, 0, half * (1 - 0.45 * t))
                    blend(column, row, color, alpha * cover)
                }
            }
        }

        var bytes: [UInt8] {
            values.map { UInt8(max(0, min(255, ($0 * 255).rounded()))) }
        }
    }
}
#endif
