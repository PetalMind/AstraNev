#if os(iOS)
import Foundation
import simd

/// Obrys w lokalnych metrach: x na wschód, y na południe.
enum BuildingOutline {
    static func area(_ ring: [SIMD2<Double>]) -> Double {
        ring.indices.reduce(0) { sum, i in
            let a = ring[i], b = ring[(i + 1) % ring.count]
            return sum + a.x * b.y - b.x * a.y
        } / 2
    }

    static func side(_ ring: [SIMD2<Double>]) -> Double { area(ring) > 0 ? 1 : -1 }

    static func outward(from a: SIMD2<Double>, to b: SIMD2<Double>, side: Double) -> SIMD2<Double> {
        let edge = b - a
        return SIMD2(edge.y, -edge.x) * side / max(0.001, simd_length(edge))
    }

    /// Usuwa punkty leżące na prostej ścianie, zachowując narożniki.
    static func simplified(_ ring: [SIMD2<Double>]) -> [SIMD2<Double>] {
        var ring = ring
        while ring.count > 4, let index = ring.indices.first(where: { i in
            let a = ring[(i + ring.count - 1) % ring.count], c = ring[(i + 1) % ring.count]
            let edge = c - a, length = simd_length(edge), offset = ring[i] - a
            return length > 0.1 && abs(edge.x * offset.y - edge.y * offset.x) / length < 0.08
        }) { ring.remove(at: index) }
        return ring
    }

    /// Przesunięcie narożników przy odsunięciu wszystkich ścian o metr do środka.
    private static func miters(_ ring: [SIMD2<Double>]) -> [SIMD2<Double>]? {
        let side = side(ring)
        var result: [SIMD2<Double>] = []
        for i in ring.indices {
            let previous = ring[(i + ring.count - 1) % ring.count], next = ring[(i + 1) % ring.count]
            let a = -outward(from: previous, to: ring[i], side: side), b = -outward(from: ring[i], to: next, side: side)
            let spread = 1 + simd_dot(a, b)
            guard spread > 0.2 else { return nil }
            result.append((a + b) / spread)
        }
        return result
    }

    /// Odległość, przy której pierwsza ściana skraca się do zera.
    static func collapseDistance(_ ring: [SIMD2<Double>]) -> Double? {
        guard let miters = miters(ring) else { return nil }
        let limit = ring.indices.reduce(Double.infinity) { limit, i in
            let j = (i + 1) % ring.count, edge = ring[j] - ring[i], length = simd_length(edge)
            let rate = simd_dot(miters[j] - miters[i], edge / max(0.001, length))
            return rate < -1e-6 ? min(limit, -length / rate) : limit
        }
        return limit.isFinite ? limit : nil
    }

    /// Dodatnia odległość zwęża obrys, ujemna go poszerza. `nil` przy samoprzecięciu.
    static func inset(_ ring: [SIMD2<Double>], by distance: Double) -> [SIMD2<Double>]? {
        guard let miters = miters(ring) else { return nil }
        let result = zip(ring, miters).map { $0 + $1 * distance }
        for i in ring.indices {
            let j = (i + 1) % ring.count
            guard simd_dot(result[j] - result[i], ring[j] - ring[i]) >= -1e-6 else { return nil }
            for k in ring.indices where k > i + 1 && !(i == 0 && k == ring.count - 1) {
                if crosses(result[i], result[j], result[k], result[(k + 1) % ring.count]) { return nil }
            }
        }
        return result
    }

    static func isRectangle(_ ring: [SIMD2<Double>]) -> Bool {
        guard ring.count == 4 else { return false }
        return ring.indices.allSatisfy { i in
            let a = ring[(i + 1) % 4] - ring[i], b = ring[(i + 2) % 4] - ring[(i + 1) % 4]
            return abs(simd_dot(a, b)) < 0.05 * simd_length(a) * simd_length(b)
        }
    }

    private static func crosses(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>, _ d: SIMD2<Double>) -> Bool {
        func cross(_ p: SIMD2<Double>, _ q: SIMD2<Double>, _ r: SIMD2<Double>) -> Double {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        return cross(a, b, c) * cross(a, b, d) < -1e-9 && cross(c, d, a) * cross(c, d, b) < -1e-9
    }
}

/// Kształt dachu nad bryłą dostawcy. Obrys i wysokość ścian pozostają dokładne.
/// `roof_shape` ma pierwszeństwo; bez niego skośny dach dostaje tylko niski dom.
struct BuildingRoofPlan {
    enum Shape: Equatable { case flat, gabled, hipped }
    let shape: Shape
    let ring: [SIMD2<Double>] // uproszczony obrys zewnętrzny
    let run: Double // pozioma szerokość połaci
    let rise: Double
    var isPitched: Bool { shape != .flat }

    static func resolve(rings: [[SIMD2<Double>]], style: BuildingFacadeStyle, attributes: [String: Any],
                        bodyHeight: Double, seed: UInt64) -> BuildingRoofPlan {
        let ring = BuildingOutline.simplified(rings[0]), area = abs(BuildingOutline.area(ring))
        let flat = BuildingRoofPlan(shape: .flat, ring: ring, run: 0, rise: 0)
        guard rings.count == 1, (4...12).contains(ring.count), area >= 24 else { return flat }
        let rectangle = BuildingOutline.isRectangle(ring)
        var shape: Shape
        switch ((attributes["roof_shape"] ?? attributes["roof:shape"]) as? String)?.lowercased() {
        case "gabled", "gambrel", "half_hipped", "saltbox": shape = .gabled
        case "hipped", "mansard", "pyramidal": shape = .hipped
        case nil:
            // Bez klasy domem jest tylko obrys o typowej dla domu powierzchni.
            let house = style == .residential ? bodyHeight <= 12 && area <= 420
                : style == .neutral && (3.5...10).contains(bodyHeight) && (48...260).contains(area)
            guard house else { return flat }
            shape = seed % 4 == 0 ? .hipped : .gabled
        default: return flat
        }
        if !rectangle { shape = .hipped }
        guard let collapse = BuildingOutline.collapseDistance(ring), collapse >= 1.2 else { return flat }
        for share in rectangle ? [1.0] : [0.96, 0.6, 0.35] {
            let run = collapse * share
            guard BuildingOutline.inset(ring, by: run) != nil else { continue }
            let slope = 0.62 + Double((seed >> 9) % 5) * 0.045
            return BuildingRoofPlan(shape: shape, ring: ring, run: run,
                                    rise: min(run * slope, 4.2, bodyHeight * 0.75))
        }
        return flat
    }
}

struct BuildingRoofBuilder {
    let height: Double
    let detail: Float
    let wall: SIMD3<Float>
    let roof: SIMD3<Float>
    let material: BuildingRoofMaterial
    private(set) var vertices: [SIMD4<Float>] = []
    private(set) var finishes: [BuildingRoofFinish] = []

    init(height: Double, detail: Float, wall: SIMD3<Float>, roof: SIMD3<Float>, material: BuildingRoofMaterial) {
        self.height = height; self.detail = detail; self.wall = wall; self.roof = roof; self.material = material
    }

    mutating func append(_ plan: BuildingRoofPlan, rings: [[SIMD2<Double>]]) {
        switch plan.shape {
        case .flat:
            appendCap(rings, z: height)
            for (index, ring) in rings.enumerated() { appendParapet(BuildingOutline.simplified(ring), hole: index > 0) }
            if rings.count == 1 { appendRooftopRooms(plan.ring) }
        case .gabled: appendGables(plan)
        case .hipped: appendHips(plan)
        }
    }

    /// Even-odd scanline tessellation preserves concave outlines and courtyard holes.
    /// Between adjacent vertex heights each intersection follows the same straight edge.
    mutating func appendCap(_ rings: [[SIMD2<Double>]], z: Double) {
        let heights = Array(Set(rings.flatMap { $0.map(\.y) })).sorted()
        let edges = rings.flatMap { ring in ring.indices.map { (ring[$0], ring[($0 + 1) % ring.count]) } }
        for (bottom, top) in zip(heights, heights.dropFirst()) where top - bottom > 0.001 {
            let middle = (bottom + top) / 2
            func x(_ edge: (SIMD2<Double>, SIMD2<Double>), _ y: Double) -> Double {
                edge.0.x + (edge.1.x - edge.0.x) * (y - edge.0.y) / (edge.1.y - edge.0.y)
            }
            let crossing = edges.filter { min($0.0.y, $0.1.y) < middle && max($0.0.y, $0.1.y) > middle }
                .sorted { x($0, middle) < x($1, middle) }
            guard crossing.count.isMultiple(of: 2) else { continue }
            for pair in stride(from: 0, to: crossing.count, by: 2) {
                let left = crossing[pair], right = crossing[pair + 1]
                quad(SIMD3(x(left, bottom), bottom, z), SIMD3(x(right, bottom), bottom, z),
                     SIMD3(x(right, top), top, z), SIMD3(x(left, top), top, z), material, roof)
            }
        }
    }

    /// Attyka nadaje płaskiemu dachowi krawędź i cień wewnątrz.
    private mutating func appendParapet(_ ring: [SIMD2<Double>], hole: Bool) {
        guard let inner = BuildingOutline.inset(ring, by: hole ? -0.35 : 0.35) else { return }
        let top = height + (height >= 6 ? 0.55 : 0.25)
        let side = BuildingOutline.side(ring) * (hole ? -1 : 1)
        for i in ring.indices {
            let j = (i + 1) % ring.count
            let a = ring[i], b = ring[j], c = inner[j], d = inner[i]
            let out = SIMD3(BuildingOutline.outward(from: a, to: b, side: side), 0)
            quad(SIMD3(a, height), SIMD3(b, height), SIMD3(b, top), SIMD3(a, top), .wall, wall, facing: out)
            quad(SIMD3(a, top), SIMD3(b, top), SIMD3(c, top), SIMD3(d, top), .trim, wall)
            quad(SIMD3(d, height), SIMD3(c, height), SIMD3(c, top), SIMD3(d, top), .wall, wall * 0.9, facing: -out)
        }
    }

    /// Nadbudówki klatek schodowych i wind na wyższych, prostych budynkach.
    private mutating func appendRooftopRooms(_ ring: [SIMD2<Double>]) {
        guard height >= 12, BuildingOutline.isRectangle(ring), abs(BuildingOutline.area(ring)) >= 160 else { return }
        let (axis, cross, length, depth) = Self.axes(ring)
        guard depth >= 8 else { return }
        let count = max(1, min(4, Int(length / 26)))
        let center = ring.reduce(.zero, +) / 4
        for index in 0..<count {
            let along = ((Double(index) + 0.5) / Double(count) - 0.5) * length
            appendBox(center: center + axis * along, axis: axis, cross: cross, size: SIMD2(min(5, length * 0.3), min(3.6, depth * 0.32)),
                      from: height, to: height + 2.3, color: wall * 0.96)
        }
    }

    private mutating func appendGables(_ plan: BuildingRoofPlan) {
        let (axis, cross, length, depth) = Self.axes(plan.ring)
        let center = plan.ring.reduce(.zero, +) / 4
        let slope = plan.rise / (depth / 2), overhang = 0.35, ridge = height + plan.rise
        let half = length / 2 + overhang
        for side in [-1.0, 1.0] {
            let eave = center + cross * side * (depth / 2 + overhang), low = height - overhang * slope
            quad(SIMD3(eave - axis * half, low), SIMD3(eave + axis * half, low),
                 SIMD3(center + axis * half, ridge), SIMD3(center - axis * half, ridge), material, roof)
            let end = center + axis * side * length / 2
            triangle(SIMD3(end - cross * depth / 2, height), SIMD3(end + cross * depth / 2, height),
                     SIMD3(end, ridge), .wall, wall, facing: SIMD3(axis * side, 0))
        }
        appendBox(center: center + axis * length * 0.22 + cross * depth * 0.14, axis: axis, cross: cross,
                  size: SIMD2(0.9, 0.6), from: height, to: ridge + 0.7, color: SIMD3(0.62, 0.45, 0.38))
    }

    private mutating func appendHips(_ plan: BuildingRoofPlan) {
        let slope = plan.rise / plan.run, overhang = 0.35
        guard let top = BuildingOutline.inset(plan.ring, by: plan.run) else { return appendCap([plan.ring], z: height) }
        let eaves = BuildingOutline.inset(plan.ring, by: -overhang)
        let low = eaves == nil ? height : height - overhang * slope, bottom = eaves ?? plan.ring
        for i in plan.ring.indices {
            let j = (i + 1) % plan.ring.count
            quad(SIMD3(bottom[i], low), SIMD3(bottom[j], low),
                 SIMD3(top[j], height + plan.rise), SIMD3(top[i], height + plan.rise), material, roof)
        }
        if abs(BuildingOutline.area(top)) > 0.05 { appendCap([top], z: height + plan.rise) }
    }

    /// Oś dłuższego boku prostokąta wraz z jego wymiarami.
    private static func axes(_ ring: [SIMD2<Double>]) -> (SIMD2<Double>, SIMD2<Double>, Double, Double) {
        let a = ring[1] - ring[0], b = ring[2] - ring[1]
        let (long, short) = simd_length(a) >= simd_length(b) ? (a, b) : (b, a)
        let axis = long / simd_length(long)
        return (axis, SIMD2(-axis.y, axis.x), simd_length(long), simd_length(short))
    }

    private mutating func appendBox(center: SIMD2<Double>, axis: SIMD2<Double>, cross: SIMD2<Double>, size: SIMD2<Double>,
                                    from base: Double, to top: Double, color: SIMD3<Float>) {
        let x = axis * size.x / 2, y = cross * size.y / 2
        let ring = [center - x - y, center + x - y, center + x + y, center - x + y]
        for i in 0..<4 {
            let a = ring[i], b = ring[(i + 1) % 4], out = simd_normalize((a + b) / 2 - center)
            quad(SIMD3(a, base), SIMD3(b, base), SIMD3(b, top), SIMD3(a, top), .wall, color, facing: SIMD3(out, 0))
        }
        quad(SIMD3(ring[0], top), SIMD3(ring[1], top), SIMD3(ring[2], top), SIMD3(ring[3], top), .trim, color)
    }

    private mutating func quad(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>, _ d: SIMD3<Double>,
                               _ material: BuildingRoofMaterial, _ color: SIMD3<Float>, facing: SIMD3<Double>? = nil) {
        // Kalenica może sprowadzać jeden z trójkątów do odcinka.
        let normal = facing ?? Self.normal(a, b, c) ?? Self.normal(a, c, d)
        triangle(a, b, c, material, color, facing: normal)
        triangle(a, c, d, material, color, facing: normal)
    }

    private mutating func triangle(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>,
                                   _ material: BuildingRoofMaterial, _ color: SIMD3<Float>, facing: SIMD3<Double>?) {
        guard Self.normal(a, b, c) != nil, let facing else { return }
        let finish = BuildingRoofFinish(color: SIMD4(color, Float(material.rawValue)),
                                        normal: SIMD4(SIMD3<Float>(facing), detail))
        for point in [a, b, c] {
            vertices.append(SIMD4(SIMD3<Float>(point), 1))
            finishes.append(finish)
        }
    }

    /// Połacie są zwrócone ku górze niezależnie od kierunku obrysu.
    private static func normal(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>) -> SIMD3<Double>? {
        let cross = simd_cross(b - a, c - a), length = simd_length(cross)
        guard length > 1e-6 else { return nil }
        return cross.z < 0 ? -cross / length : cross / length
    }
}
#endif
