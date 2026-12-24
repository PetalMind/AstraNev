import Foundation

/// Rozmieszcza umowne drzewa wewnątrz obszarów, które dostawca opisał jako las.
/// Siatka jest przypięta do współrzędnych świata, dlatego to samo drzewo stoi
/// zawsze w tym samym miejscu, niezależnie od ruchu kamery i podziału na kafle.
struct MapForestPlanting {
    struct Point {
        var longitude: Double
        var latitude: Double
    }
    struct Area {
        /// Pierścień zewnętrzny i ewentualne otwory.
        var rings: [[Point]]
        var leaf: MapNaturePattern.Leaf = .neutral
        /// Odstęp drzew od krawędzi obszaru zajętego, w metrach.
        var clearance = 0.0
    }
    struct Line {
        var points: [Point]
        var clearance: Double
    }
    struct Tree {
        let column: Int
        let row: Int
        let point: Point
        let conifer: Bool
        /// Wartości 0–1, stałe dla danego drzewa.
        let size: Double
        let tone: Double
        let turn: Double
        let variant: Int
        /// Drzewo gęstnieje razem z lasem przed pojazdem: od 0 na progu zasięgu do 1.
        var presence = 1.0
        var key: String { "las:\(column):\(row)" }
    }

    static let spacing = 8.5
    private static let metersPerDegree = 111_319.4908

    private struct Vector {
        var x: Double
        var y: Double
    }
    private struct Edge {
        let a: Vector
        let b: Vector
    }
    private struct Cell: Hashable {
        let x: Int
        let y: Int
    }
    /// Krawędzie wielokątów pogrupowane według wierszy siatki.
    private struct Coverage {
        private var rows: [Int: [(area: Int, edge: Edge)]] = [:]

        mutating func add(_ edge: Edge, area: Int, rowsInView: ClosedRange<Int>) {
            guard edge.a.y != edge.b.y else { return }
            let low = Int(floor(min(edge.a.y, edge.b.y) / spacing))
            let high = Int(floor(max(edge.a.y, edge.b.y) / spacing))
            guard high >= rowsInView.lowerBound, low <= rowsInView.upperBound else { return }
            for row in max(low, rowsInView.lowerBound)...min(high, rowsInView.upperBound) {
                rows[row, default: []].append((area, edge))
            }
        }

        /// Reguła parzystości działa osobno dla każdego obszaru: sąsiednie kafle
        /// zachodzą na siebie i wspólne zliczanie dawałoby dziury na styku.
        func area(at point: Vector) -> Int? {
            var crossings: [Int: Int] = [:]
            for (area, edge) in rows[Int(floor(point.y / spacing))] ?? [] {
                guard (edge.a.y > point.y) != (edge.b.y > point.y) else { continue }
                let x = edge.a.x + (point.y - edge.a.y) / (edge.b.y - edge.a.y) * (edge.b.x - edge.a.x)
                if x > point.x { crossings[area, default: 0] += 1 }
            }
            return crossings.filter { !$0.value.isMultiple(of: 2) }.keys.min()
        }
    }

    static func trees(woods: [Area], blocked: [Area], lines: [Line], center: Point,
                      radius: Double, limit: Int) -> [Tree] {
        guard !woods.isEmpty, limit > 0, radius > 0, abs(center.latitude) < 80 else { return [] }
        // Skala długości geograficznej jest stała w pasie 0,25°, więc siatka nie pływa.
        let band = (floor(center.latitude * 4) + 0.5) / 4
        let longitudeScale = metersPerDegree * cos(band * .pi / 180)
        func local(_ point: Point) -> Vector {
            Vector(x: point.longitude * longitudeScale, y: point.latitude * metersPerDegree)
        }
        let middle = local(center)
        let rows = Int(floor((middle.y - radius) / spacing))...Int(floor((middle.y + radius) / spacing))
        let columns = Int(floor((middle.x - radius) / spacing))...Int(floor((middle.x + radius) / spacing))

        func coverage(_ areas: [Area]) -> Coverage {
            var result = Coverage()
            for (index, area) in areas.enumerated() {
                for ring in area.rings where ring.count >= 3 {
                    var previous = local(ring[ring.count - 1])
                    for point in ring {
                        let next = local(point)
                        result.add(Edge(a: previous, b: next), area: index, rowsInView: rows)
                        previous = next
                    }
                }
            }
            return result
        }
        let forest = coverage(woods), occupied = coverage(blocked)

        // Drogi, tory i ściany trafiają do siatki 16 m razem z wymaganym odstępem.
        let cellSize = 16.0
        var obstacles: [Cell: [(edge: Edge, clearance: Double)]] = [:]
        func addObstacle(_ points: [Point], clearance: Double, closed: Bool) {
            guard points.count >= 2 else { return }
            let reach = radius + clearance + cellSize
            var previous = local(points[0])
            for point in points.dropFirst() + (closed ? [points[0]] : []) {
                let next = local(point)
                defer { previous = next }
                guard max(previous.x, next.x) > middle.x - reach, min(previous.x, next.x) < middle.x + reach,
                      max(previous.y, next.y) > middle.y - reach, min(previous.y, next.y) < middle.y + reach else { continue }
                let length = hypot(next.x - previous.x, next.y - previous.y)
                let parts = max(1, min(400, Int((length / 24).rounded(.up))))
                for part in 0..<parts {
                    let start = Double(part) / Double(parts), end = Double(part + 1) / Double(parts)
                    let a = Vector(x: previous.x + (next.x - previous.x) * start, y: previous.y + (next.y - previous.y) * start)
                    let b = Vector(x: previous.x + (next.x - previous.x) * end, y: previous.y + (next.y - previous.y) * end)
                    guard abs((a.x + b.x) / 2 - middle.x) < reach + 24, abs((a.y + b.y) / 2 - middle.y) < reach + 24 else { continue }
                    for x in Int(floor((min(a.x, b.x) - clearance) / cellSize))...Int(floor((max(a.x, b.x) + clearance) / cellSize)) {
                        for y in Int(floor((min(a.y, b.y) - clearance) / cellSize))...Int(floor((max(a.y, b.y) + clearance) / cellSize)) {
                            obstacles[Cell(x: x, y: y), default: []].append((Edge(a: a, b: b), clearance))
                        }
                    }
                }
            }
        }
        for line in lines { addObstacle(line.points, clearance: line.clearance, closed: false) }
        for area in blocked where area.clearance > 0 {
            for ring in area.rings { addObstacle(ring, clearance: area.clearance, closed: true) }
        }
        func isClear(_ point: Vector) -> Bool {
            let cell = Cell(x: Int(floor(point.x / cellSize)), y: Int(floor(point.y / cellSize)))
            return !(obstacles[cell] ?? []).contains { obstacle in
                let edge = obstacle.edge
                let dx = edge.b.x - edge.a.x, dy = edge.b.y - edge.a.y
                let length = dx * dx + dy * dy
                let t = length > 0 ? max(0, min(1, ((point.x - edge.a.x) * dx + (point.y - edge.a.y) * dy) / length)) : 0
                return hypot(point.x - edge.a.x - dx * t, point.y - edge.a.y - dy * t) < obstacle.clearance
            }
        }

        var ranked: [(rank: Double, tree: Tree)] = []
        for row in rows {
            for column in columns {
                var random = Hash(column: column, row: row)
                let priority = random.next()
                let point = Vector(x: (Double(column) + 0.5 + (random.next() - 0.5) * 0.7) * spacing,
                                   y: (Double(row) + 0.5 + (random.next() - 0.5) * 0.7) * spacing)
                // Gęstość maleje ku brzegowi, więc zasięg drzew nie tworzy widocznego koła.
                let edge = min(1, hypot(point.x - middle.x, point.y - middle.y) / radius)
                let fade = max(0, min(1, (1 - edge) / 0.55))
                let density = 0.92 * fade * fade * (3 - 2 * fade)
                guard density > 0.001, priority < density,
                      let area = forest.area(at: point), occupied.area(at: point) == nil, isClear(point) else { continue }
                let leaf = woods[area].leaf
                let mixed = random.next()
                let depth = max(0.03, min(0.25, 0.92 - priority))
                ranked.append((priority / density, Tree(column: column, row: row,
                    point: Point(longitude: point.x / longitudeScale, latitude: point.y / metersPerDegree),
                    conifer: leaf == .needleleaved || (leaf == .mixed && mixed < 0.5),
                    size: random.next(), tone: random.next(), turn: random.next(),
                    variant: Int(random.next() * 1_000), presence: min(1, (density - priority) / depth))))
            }
        }
        ranked.sort { $0.rank == $1.rank ? ($0.tree.row, $0.tree.column) < ($1.tree.row, $1.tree.column) : $0.rank < $1.rank }
        // Limit odcina drzewa o najsłabszej kolejności. Tuż przed nim też maleją do zera.
        let cutoff = ranked.count > limit ? ranked[limit].rank : .infinity
        return ranked.prefix(limit).map { item in
            var tree = item.tree
            if cutoff.isFinite { tree.presence *= min(1, max(0, (cutoff - item.rank) / (cutoff * 0.3))) }
            return tree
        }
    }

    /// Powtarzalne liczby 0–1 wyłącznie z położenia komórki.
    private struct Hash {
        private var state: UInt64

        init(column: Int, row: Int) {
            state = UInt64(bitPattern: Int64(column)) &* 0x9E37_79B9_7F4A_7C15
                ^ UInt64(bitPattern: Int64(row)) &* 0xC2B2_AE3D_27D4_EB4F
        }

        mutating func next() -> Double {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((value ^ (value >> 31)) >> 11) / Double(UInt64(1) << 53)
        }
    }
}
