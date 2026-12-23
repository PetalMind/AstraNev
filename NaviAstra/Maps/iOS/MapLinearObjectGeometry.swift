import MapLibre
import simd

/// Observed centre lines only. Profiles are schematic unless explicit dimensions
/// are supplied. Chains join at identical, degree-two vertices of the same type.
@MainActor
enum MapLinearObjectGeometry {
    struct Output { var shapes: [MLNShape] = []; var key = "" }
    private struct Edge {
        var a: CLLocationCoordinate2D
        var b: CLLocationCoordinate2D
        let kind: String
        let lowered: Bool
        let width: Double
        let height: Double
        let count: Int?
        let uphill: Bool?
        var family: String { "\(kind):\(lowered):\(width):\(height):\(count ?? 0):\(uphill.map(String.init) ?? "")" }
    }
    private struct Segment {
        let edge: Edge
        let a: CLLocationCoordinate2D
        let b: CLLocationCoordinate2D
        let phase: Double
        let startNormal: SIMD2<Double>
        let endNormal: SIMD2<Double>
        /// Słupek na końcu ogrodzenia i w narożniku, niezależnie od rozstawu.
        let startPost: Bool
        let endPost: Bool
        let detail: Detail
        let key: String
        let score: Double
    }
    /// Zależy od liczby punktów ekranu na metr w miejscu odcinka, a nie od samego zoomu.
    private enum Detail: Int { case low, medium, high }
    /// Długie ogrodzenie dzieli się na kawałki, aby tylko bliskie dostały sztachety.
    private static let fenceLikeKinds: Set<String> = ["fence", "guard_rail", "handrail", "cable_barrier", "chain"]
    private static let pieceLength = 24.0
    static let probeLayers = ["traffic_control", "pathway", "railway"]
    private static func id(_ c: CLLocationCoordinate2D) -> String {
        "\(Int((c.latitude * 1e7).rounded())):\(Int((c.longitude * 1e7).rounded()))"
    }
    private static func delta(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> SIMD2<Double> {
        SIMD2((b.longitude - a.longitude) * 111_319.4908 * cos(a.latitude * .pi / 180),
              (b.latitude - a.latitude) * 111_319.4908)
    }

    static func build(from source: MLNVectorTileSource?, on map: MLNMapView, settings: MapSettings) -> Output {
        guard settings.overlays.poi, map.zoomLevel >= 18, let source else { return Output() }
        var edges: [String: Edge] = [:], inspected = 0
        let kinds = ["kerb", "wall", "city_wall", "retaining_wall", "fence", "guard_rail", "handrail",
                     "barrier", "jersey_barrier", "cable_barrier", "chain", "bump", "hump", "cushion", "table"]
        for layer in probeLayers {
            let filter: NSPredicate
            switch layer {
            case "pathway": filter = NSPredicate(format: "class == %@ AND (brunnel == nil OR NOT (brunnel IN %@))", "steps", ["bridge", "tunnel"])
            case "railway": filter = NSPredicate(format: "class IN %@ AND (brunnel == nil OR NOT (brunnel IN %@))", ["rail", "tram", "light_rail", "narrow_gauge"], ["bridge", "tunnel"])
            default: filter = NSPredicate(format: "subclass IN %@", kinds)
            }
            let ground = NSCompoundPredicate(andPredicateWithSubpredicates: [filter, MapObjectModelInput.groundPredicate])
            for feature in source.features(sourceLayerIdentifiers: [layer], predicate: ground) {
                let lines = (feature as? MLNPolyline).map { [$0] } ?? (feature as? MLNMultiPolyline)?.polylines ?? []
                let attributes = feature.attributes
                func number(_ key: String) -> Double? {
                    let value = (attributes[key] as? NSNumber)?.doubleValue ?? (attributes[key] as? String).flatMap(Double.init)
                    return value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
                }
                let kind = layer == "railway" ? "rail" : (layer == "pathway" ? "steps" : attributes["subclass"] as? String ?? "barrier")
                let lowered = (attributes["lowered"] as? NSNumber)?.boolValue == true
                let width = number("width").flatMap { (0.05...15).contains($0) ? $0 : nil } ?? 0
                let height = number("height").flatMap { (0.02...8).contains($0) ? $0 : nil } ?? 0
                for line in lines where line.pointCount >= 2 {
                    for index in 1..<Int(line.pointCount) {
                        inspected += 1
                        guard inspected <= 8_000 else { break }
                        let a = line.coordinates[index - 1], b = line.coordinates[index]
                        guard CLLocationCoordinate2DIsValid(a), CLLocationCoordinate2DIsValid(b),
                              abs(a.latitude) < 85, abs(b.latitude) < 85,
                              simd_length(delta(a, b)) > 0.08 else { continue }
                        let uphill: Bool? = (attributes["incline"] as? String).flatMap { $0 == "up" ? true : ($0 == "down" ? false : nil) }
                        // Clamp before conversion: a finite API number can still exceed Int.max.
                        let count = number("step_count").map { Int(min(64, max(2, $0))) }
                        let edge = Edge(a: a, b: b, kind: kind, lowered: lowered, width: width,
                                        height: height, count: count, uphill: uphill)
                        let key = edge.family + ":" + [id(a), id(b)].sorted().joined(separator: ":")
                        edges[key] = edge
                    }
                    if inspected >= 8_000 { break }
                }
                if inspected >= 8_000 { break }
            }
            if inspected >= 8_000 { break }
        }
        // Join only unbranched observed vertices. No snapping across gaps or intersections.
        let all = edges.sorted { $0.key < $1.key }.map(\.value)
        var nodes: [String: [Int]] = [:]
        for (i, edge) in all.enumerated() {
            nodes[edge.family + ":" + id(edge.a), default: []].append(i)
            nodes[edge.family + ":" + id(edge.b), default: []].append(i)
        }
        var used: Set<Int> = [], chains: [[Edge]] = []
        let seeds = all.indices.sorted {
            let a = all[$0], b = all[$1]
            let first = (nodes[a.family + ":" + id(a.a)]?.count != 2 || nodes[a.family + ":" + id(a.b)]?.count != 2)
            let second = (nodes[b.family + ":" + id(b.a)]?.count != 2 || nodes[b.family + ":" + id(b.b)]?.count != 2)
            return first == second ? $0 < $1 : first
        }
        for seed in seeds where !used.contains(seed) {
            var first = all[seed]
            if nodes[first.family + ":" + id(first.a)]?.count == 2,
               nodes[first.family + ":" + id(first.b)]?.count != 2 { swap(&first.a, &first.b) }
            var chain = [first]; used.insert(seed)
            while let last = chain.last {
                let linked = nodes[last.family + ":" + id(last.b)] ?? []
                guard linked.count == 2, let next = linked.first(where: { !used.contains($0) }) else { break }
                var edge = all[next]
                if id(edge.a) != id(last.b) { swap(&edge.a, &edge.b) }
                used.insert(next); chain.append(edge)
            }
            chains.append(chain)
        }
        let viewport = map.bounds.inset(by: map.contentInset)
        let reach = MapDetailPolicy.reach(of: viewport)
        let clipping = clippingBounds(map.visibleCoordinateBounds)
        let center = CGPoint(x: viewport.midX, y: viewport.midY)
        let constrained = MapDetailPolicy.constrained
        var segments: [Segment] = []
        for chain in chains {
            var phase = 0.0
            func normal(_ edge: Edge) -> SIMD2<Double> {
                let d = simd_normalize(delta(edge.a, edge.b)); return SIMD2(-d.y, d.x)
            }
            func joint(_ left: SIMD2<Double>, _ right: SIMD2<Double>) -> SIMD2<Double> {
                let sum = left + right
                guard simd_length(sum) > 0.1 else { return right }
                let n = simd_normalize(sum), factor = simd_dot(n, right)
                return factor > 0.4 ? n / factor : right
            }
            for (index, edge) in chain.enumerated() {
                let length = simd_length(delta(edge.a, edge.b))
                defer { phase += length }
                let n = normal(edge), fenceLike = fenceLikeKinds.contains(edge.kind)
                // Podział jest przypięty do krawędzi, więc nie wędruje z kamerą.
                let pieces = fenceLike ? min(64, max(1, Int((length / pieceLength).rounded(.up)))) : 1
                func point(_ t: Double) -> CLLocationCoordinate2D {
                    CLLocationCoordinate2D(latitude: edge.a.latitude + (edge.b.latitude - edge.a.latitude) * t,
                                           longitude: edge.a.longitude + (edge.b.longitude - edge.a.longitude) * t)
                }
                for piece in 0..<pieces {
                    let from = Double(piece) / Double(pieces), to = Double(piece + 1) / Double(pieces)
                    guard let (a, b, c0, c1) = clip(pieces == 1 ? edge.a : point(from), pieces == 1 ? edge.b : point(to),
                                                    bounds: clipping) else { continue }
                    let t0 = from + (to - from) * c0, t1 = from + (to - from) * c1
                    let start = map.convert(a, toPointTo: map), end = map.convert(b, toPointTo: map)
                    guard [start.x, start.y, end.x, end.y].allSatisfy(\.isFinite),
                          CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: max(1, abs(start.x - end.x)),
                                 height: max(1, abs(start.y - end.y))).intersects(reach),
                          hypot(start.x - end.x, start.y - end.y) >= 4 else { continue }
                    let first = piece == 0 && c0 == 0, last = piece == pieces - 1 && c1 == 1
                    let startNormal = index > 0 && first ? joint(normal(chain[index - 1]), n) : n
                    let endNormal = index + 1 < chain.count && last ? joint(n, normal(chain[index + 1])) : n
                    let startPost = first && (index == 0 || simd_dot(normal(chain[index - 1]), n) < 0.96)
                    let endPost = last && index + 1 == chain.count
                    let scale = fenceLike ? MapDetailPolicy.projectedSpan(at: CLLocationCoordinate2D(
                        latitude: (a.latitude + b.latitude) / 2, longitude: (a.longitude + b.longitude) / 2), meters: 1, on: map) : 0
                    let detail: Detail = constrained ? .low : fenceLike ? (scale >= 11 ? .high : (scale >= 6 ? .medium : .low))
                        : (map.zoomLevel >= 19 ? .high : .low)
                    let key = "line:\(edge.family):\(id(a)):\(id(b)):\(phase):\(startNormal):\(endNormal):\(startPost):\(endPost)"
                    segments.append(Segment(edge: edge, a: a, b: b, phase: phase + length * t0,
                        startNormal: startNormal, endNormal: endNormal, startPost: startPost, endPost: endPost, detail: detail,
                        key: key, score: hypot((start.x + end.x) / 2 - center.x, (start.y + end.y) / 2 - center.y)))
                }
            }
        }
        var remaining = constrained ? 1_600 : 10_000
        var output = Output()
        for segment in segments.sorted(by: { $0.score == $1.score ? $0.key < $1.key : $0.score < $1.score }).prefix(constrained ? 64 : 224) {
            var detail = segment.detail, parts = parts(for: segment, detail: detail)
            while parts.count * 4 > remaining, let simpler = Detail(rawValue: detail.rawValue - 1) {
                detail = simpler
                parts = self.parts(for: segment, detail: detail)
            }
            guard !parts.isEmpty, parts.count * 4 <= remaining else { continue }
            remaining -= parts.count * 4; output.key += "\(segment.key):\(detail.rawValue):\(parts.count)|"
            output.shapes += MapStreetFurnitureGeometry.merged(parts, attributes: ["_kind": "linear", "_service": false,
                "_thin": fenceLikeKinds.contains(segment.edge.kind)]) {
                MapStreetFurnitureGeometry.coordinate($0, at: segment.a)
            }
        }
        return output
    }

    private static func parts(for s: Segment, detail: Detail) -> [MapStreetFurnitureGeometry.Part] {
        let delta = delta(s.a, s.b), length = simd_length(delta)
        guard length > 0.08, length < 2_000 else { return [] }
        let d = delta / length, n = SIMD2(-d.y, d.x), zero = SIMD2<Double>(repeating: 0)
        func beam(_ a: SIMD2<Double>, _ b: SIMD2<Double>, width: Double, base: Double, top: Double,
                  material: String = "steel", joined: Bool = false) -> MapStreetFurnitureGeometry.Part {
            let first = (joined ? s.startNormal : n) * width / 2, last = (joined ? s.endNormal : n) * width / 2
            return .init(outline: [a - first, b - last, b + last, a + first, a - first], base: base, top: top, material: material)
        }
        func spaced(_ step: Double, _ body: (Double) -> [MapStreetFurnitureGeometry.Part]) -> [MapStreetFurnitureGeometry.Part] {
            var result: [MapStreetFurnitureGeometry.Part] = []
            let first = ceil(s.phase / step) * step - s.phase
            for position in stride(from: first, to: length - 0.001, by: step).prefix(160) { result += body(position) }
            return result
        }
        let e = s.edge
        switch e.kind {
        case "kerb":
            return [beam(zero, delta, width: e.width > 0 ? e.width : 0.18, base: 0,
                         top: e.lowered ? 0.03 : (e.height > 0 ? e.height : 0.14), material: "stone", joined: true)]
        case "wall", "city_wall", "retaining_wall", "barrier":
            return [beam(zero, delta, width: e.width > 0 ? e.width : 0.25, base: 0,
                         top: e.height > 0 ? e.height : 1.3, material: "stone", joined: true)]
        case "jersey_barrier":
            let h = e.height > 0 ? e.height : 0.8
            return [beam(zero, delta, width: 0.50, base: 0, top: h * 0.25, material: "stone", joined: true),
                    beam(zero, delta, width: 0.32, base: h * 0.25, top: h * 0.6, material: "stone", joined: true),
                    beam(zero, delta, width: 0.18, base: h * 0.6, top: h, material: "stone", joined: true)]
        case "rail":
            var parts = [-0.7175, 0.7175].map { offset in
                beam(n * offset, delta + n * offset, width: 0.075, base: 0.10, top: 0.22, joined: true)
            }
            if detail == .high { parts += spaced(0.65) { t in
                let c = d * t
                return [beam(c - d * 0.13, c + d * 0.13, width: 2.35, base: 0.01, top: 0.10, material: "wood")]
            } }
            return parts
        case "steps":
            // Without rise/direction, render shallow tread ribs rather than inventing a hill.
            let count = min(64, max(2, e.count ?? Int(ceil(length / 0.32))))
            let width = e.width > 0 ? e.width : 1.6
            return (0..<count).map { index in
                let low = Double(index) / Double(count), high = Double(index + 1) / Double(count)
                return beam(delta * low, delta * high, width: width, base: 0, top: 0.045, material: "stone")
            }
        case "bump", "hump", "cushion", "table":
            let width = e.width > 0 ? e.width : (e.kind == "table" ? 2.0 : 0.7)
            let h = e.height > 0 ? min(0.3, e.height) : 0.09
            return (0..<5).map { i in
                let offset = (Double(i) - 2) * width / 5
                return beam(n * offset, delta + n * offset, width: width / 5,
                            base: 0, top: h * (1 - abs(Double(i) - 2) / 3), material: "stone")
            }
        default:
            func rail(_ width: Double, _ base: Double, _ top: Double, _ material: String) -> MapStreetFurnitureGeometry.Part {
                beam(zero, delta, width: width, base: base, top: top, material: material, joined: true)
            }
            func post(_ position: Double, _ size: Double, _ top: Double, _ material: String) -> MapStreetFurnitureGeometry.Part {
                beam(d * (position - size / 2), d * (position + size / 2), width: size, base: 0, top: top, material: material)
            }
            let supplied = e.height > 0 ? e.height : nil
            let height: Double, step: Double, material: String
            var parts: [MapStreetFurnitureGeometry.Part]
            switch e.kind {
            case "fence":
                (height, step, material) = (supplied ?? 1.5, 2.5, "fence")
                // Z daleka listwa jest grubsza od rzeczywistej, aby nie migotała poniżej punktu ekranu.
                let bar = detail == .low ? 0.16 : 0.07
                let footing = detail != .low && height >= 0.8 ? 0.2 : 0
                parts = [rail(0.06, height - bar, height, material), rail(0.06, footing + 0.1, footing + 0.1 + bar, material)]
                if footing > 0 { parts.append(rail(0.14, 0, footing, "stone")) }
                if detail == .low { parts.append(rail(0.05, height * 0.55, height * 0.55 + bar, material)) }
                if detail == .high { parts += spaced(0.25) { [post($0, 0.05, height - 0.02, material)] } }
            case "guard_rail":
                (height, step, material) = (supplied ?? 0.78, 4, "steel")
                parts = [rail(0.10, height * 0.6, height, "signFace")]
            case "handrail":
                (height, step, material) = (supplied ?? 1, 1.8, "steel")
                parts = [rail(0.06, height - 0.06, height, material)]
                if detail != .low { parts.append(rail(0.04, height * 0.5, height * 0.5 + 0.04, material)) }
            default:
                (height, step, material) = (supplied ?? 0.78, 2.4, "steel")
                parts = [rail(0.04, height * 0.88, height * 0.94, material)]
            }
            let size = e.kind == "fence" ? 0.10 : 0.08, top = height + 0.03
            parts += spaced(detail == .low ? step * 2 : step) { [post($0, size, top, material)] }
            if s.startPost { parts.append(post(0, size, top, material)) }
            if s.endPost { parts.append(post(length, size, top, material)) }
            return parts
        }
    }

    /// Granice przycinania są przypięte do siatki. Dokładny brzeg ekranu zmieniał kształt
    /// płotów przy każdym ruchu mapy i wymuszał wymianę całego źródła modeli.
    private static func clippingBounds(_ visible: MLNCoordinateBounds) -> MLNCoordinateBounds {
        func step(_ span: Double) -> Double { pow(2, log2(max(1e-6, span) / 16).rounded(.up)) }
        let latitude = step(visible.ne.latitude - visible.sw.latitude)
        let longitude = step(visible.ne.longitude - visible.sw.longitude)
        return MLNCoordinateBounds(
            sw: CLLocationCoordinate2D(latitude: (visible.sw.latitude / latitude).rounded(.down) * latitude,
                                       longitude: (visible.sw.longitude / longitude).rounded(.down) * longitude),
            ne: CLLocationCoordinate2D(latitude: (visible.ne.latitude / latitude).rounded(.up) * latitude,
                                       longitude: (visible.ne.longitude / longitude).rounded(.up) * longitude))
    }

    private static func clip(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D, bounds: MLNCoordinateBounds)
        -> (CLLocationCoordinate2D, CLLocationCoordinate2D, Double, Double)? {
        guard bounds.ne.longitude > bounds.sw.longitude, bounds.ne.longitude - bounds.sw.longitude < 180 else { return nil }
        let dx = b.longitude - a.longitude, dy = b.latitude - a.latitude
        var start = 0.0, end = 1.0
        for (p, q) in [(-dx, a.longitude - bounds.sw.longitude), (dx, bounds.ne.longitude - a.longitude),
                       (-dy, a.latitude - bounds.sw.latitude), (dy, bounds.ne.latitude - a.latitude)] {
            if abs(p) < 1e-12 { if q < 0 { return nil }; continue }
            let t = q / p
            if p < 0 { start = max(start, t) } else { end = min(end, t) }
            if start >= end { return nil }
        }
        return (CLLocationCoordinate2D(latitude: a.latitude + dy * start, longitude: a.longitude + dx * start),
                CLLocationCoordinate2D(latitude: a.latitude + dy * end, longitude: a.longitude + dx * end), start, end)
    }
}
