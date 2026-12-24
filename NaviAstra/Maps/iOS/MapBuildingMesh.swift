import Foundation
import MapLibre
import simd

struct BuildingWallInstance {
    var origin: SIMD4<Float> // local x/y in meters, base, top
    var edge: SIMD4<Float> // local dx/dy, wall length, floor spacing
    var layout: SIMD4<Float> // window width/height, columns, floors
    var light: SIMD4<Float> // seed, probability, detail, signed facade profile (positive permits windows)
    var normal: SIMD4<Float> // outward normal, seed of the whole building, unused
}

struct BuildingRoofFinish {
    var color: SIMD4<Float> // day color, BuildingRoofMaterial
    var normal: SIMD4<Float> // surface normal, detail
}

struct BuildingFacadeMesh {
    var origin = SIMD2<Double>(repeating: 0) // normalized Mercator, retained in double precision
    var metersPerWorld = 1.0
    var walls: [BuildingWallInstance] = []
    var wallColors: [SIMD4<Float>] = []
    var roofs: [SIMD4<Float>] = []
    var roofFinishes: [BuildingRoofFinish] = []
    /// Kolejne odcinki `roofs` i budynek, do którego należą (ten sam znacznik co `normal.z` ściany).
    var roofOwners: [(building: Float, vertices: Int)] = []
    /// Miękkie przejście bryły w grunt: x/y, prawdopodobieństwo światła, siła.
    var ground: [SIMD4<Float>] = []
    var signature = 0
}

/// One instance per wall; the GPU evaluates window cells, so a tall building
/// does not allocate a separate mesh for every window. Roofs are triangles.
enum BuildingMeshGenerator {
    static let circumference = 40_075_016.68557849
    static let maximumBuildings = 240
    static let maximumWalls = 3_000
    static let maximumRoofVertices = 90_000
    private static let heightKeys = ["_top", "height", "render_height"]
    private static let baseKeys = ["_base", "height_min", "render_min_height"]
    private static let attributeKeys = heightKeys + baseKeys + BuildingFacadeStyle.tagKeys
        + ["levels", "building:levels", "building:min_level", "group_id", "osm_id", "facade_color", "colour",
           "roof_color", "roof:colour", "roof_material", "roof:material", "roof_shape", "roof:shape"]

    static func mercator(_ coordinate: CLLocationCoordinate2D) -> SIMD2<Double> {
        let latitude = min(85.05112878, max(-85.05112878, coordinate.latitude)) * .pi / 180
        return SIMD2((coordinate.longitude + 180) / 360,
                     (1 - log(tan(.pi / 4 + latitude / 2)) / .pi) / 2)
    }

    /// Dachy wystające ponad bryłę istnieją tylko tam, gdzie widać elewacje.
    /// Maski głębokości drzew i latarni korzystają z tej samej reguły.
    @MainActor static func showsDetail(on map: MLNMapView, retained: Bool = true) -> Bool {
        map.zoomLevel >= (retained ? 16.8 : 17) && map.camera.pitch > (retained ? 22 : 27)
    }

    @MainActor private static var cache: [Int: BuildingFacadeMesh] = [:]

    @MainActor static func make(features: [MLNFeature], map: MLNMapView) -> BuildingFacadeMesh {
        let center = mercator(map.centerCoordinate)
        var mesh = BuildingFacadeMesh()
        mesh.origin = SIMD2((floor(center.x * 32_768) + 0.5) / 32_768,
                            (floor(center.y * 32_768) + 0.5) / 32_768)
        mesh.metersPerWorld = circumference * cos(atan(sinh(.pi * (1 - 2 * mesh.origin.y))))
        let detailed = showsDetail(on: map)
        var input = Hasher()
        input.combine(MapDetailPolicy.viewportKey(on: map))
        input.combine(MapDetailPolicy.constrained)
        input.combine(detailed)
        input.combine(mesh.origin)
        for identity in features.map(Self.identity).sorted() { input.combine(identity) }
        // Geometry follows entirely from this input, which therefore also identifies it.
        mesh.signature = input.finalize()
        if let retained = cache[mesh.signature] { return retained }

        let fragmented = fragmentedIdentifiers(features)
        let sorted = features.sorted {
            simd_length_squared(mercator($0.coordinate) - center) < simd_length_squared(mercator($1.coordinate) - center)
        }
        var seen = Set<String>()
        var detailedBuildings = 0
        let detailBudget = MapDetailPolicy.constrained ? 48 : 90
        for feature in sorted.prefix(maximumBuildings) {
            let attributes = feature.attributes
            func number(_ keys: String...) -> Double? {
                keys.lazy.compactMap { MapBuildingAppearance.number(attributes[$0]) }.first
            }
            // Match the native extrusion exactly; never fabricate missing geometry.
            guard let height = heightKeys.lazy.compactMap({ MapBuildingAppearance.number(attributes[$0]) }).first,
                  height > 0, height <= 1_000 else { continue }
            let base = max(0, baseKeys.lazy.compactMap { MapBuildingAppearance.number(attributes[$0]) }.first ?? 0)
            guard base < height else { continue }
            // Drzewa i wyposażenie trafiają tu tylko jako maska głębokości.
            let isBuilding = attributes["_top"] == nil
            let style = BuildingFacadeStyle.resolve(attributes: attributes)
            let variant = MapBuildingAppearance.variant(attributes: attributes, identifier: feature.identifier)
            let levels = number("building:levels", "levels").flatMap { $0 > 0 && $0 <= 200 ? $0 : nil }
            let minimumLevel = max(0, min(200, number("building:min_level") ?? 0))
            let floors = max(1, min(100, Int(levels.map { $0 - minimumLevel } ?? (height - base) / style.floorHeight)))
            let floorHeight = (height - base) / Double(floors)
            var decorated = false
            for polygon in polygons(feature).prefix(8) {
                let shapes = [polygon] + (polygon.interiorPolygons ?? [])
                guard shapes.allSatisfy({ $0.pointCount >= 4 && $0.pointCount <= 128 }),
                      shapes.reduce(0, { $0 + Int($1.pointCount) }) <= 256,
                      mesh.walls.count < maximumWalls, mesh.roofs.count < maximumRoofVertices else { continue }
                let outline = outlineKey(shapes)
                guard seen.insert("\(outline):\(height):\(base)").inserted else { continue }
                let rings = shapes.compactMap { ring($0, origin: mesh.origin, metersPerWorld: mesh.metersPerWorld) }
                guard let outer = rings.first else { continue }

                let screen = map.convert(polygon.coordinate, toPointTo: map)
                let radius = hypot(screen.x - map.bounds.midX, screen.y - map.bounds.midY)
                    / max(1, hypot(map.bounds.width, map.bounds.height) / 2)
                let projected = MapDetailPolicy.projectedSpan(at: polygon.coordinate, meters: 3, on: map)
                // Ostatnie budynki budżetu dostają wykończenie stopniowo, gdy ich kolejność rośnie.
                let left = Double(detailBudget - detailedBuildings)
                let room: Double = max(0, min(1, left / (Double(detailBudget) * 0.35)))
                let closeness: Double = max(0, min(1, (1.05 - Double(radius)) / 0.45))
                let size: Double = MapDetailPolicy.smooth(projected, from: 1, to: 4.5)
                let detail = Float(closeness * size * room)
                let eligible = detailed && isBuilding && height - base >= 2.4
                    && detailedBuildings < detailBudget && radius < 1.15 && detail > 0.02
                decorated = decorated || eligible

                let identity = feature.identifier.map { String(describing: $0) } ?? outline
                let seed = MapEnvironmentMeshCatalog.stableHash(identity)
                let variation = Float(seed % 1_021) / 1_020
                let wallColor = MapBuildingAppearance.facade(style, attributes: attributes, variant: variant)
                let whole = eligible && !fragmented.contains(identity) && !touchesTileEdge(polygon)
                let plan = whole ? BuildingRoofPlan.resolve(rings: rings, style: style, attributes: attributes,
                    bodyHeight: height - base, seed: seed) : nil
                let windowWidth = style.windowWidth * (0.94 + variation * 0.12)
                let gap = style.gap * (0.90 + variation * 0.20)
                let hasWindows = eligible && style.hasWindows && height - base >= 3 && floorHeight >= 2.4
                    && (style != .neutral || height - base >= 9 || plan?.isPitched == true)
                    && floorHeight >= Double(style.windowHeight) + 0.65
                let middle = outer.reduce(SIMD2<Double>.zero, +) / Double(outer.count)
                // All sampled buildings occlude, including those without window detail.
                for (ringIndex, ring) in rings.enumerated() {
                    let side = ringIndex == 0 ? BuildingOutline.side(ring) : -BuildingOutline.side(ring)
                    for index in ring.indices {
                        var a = ring[index], b = ring[(index + 1) % ring.count]
                        let normal = BuildingOutline.outward(from: a, to: b, side: side)
                        // Canonical direction avoids reseeding a wall when ring winding changes.
                        if a.x > b.x || (a.x == b.x && a.y > b.y) { swap(&a, &b) }
                        let edge = b - a, length = simd_length(edge)
                        guard length > 0.05 else { continue }
                        let columns = min(256, max(0, Int((length - 1) / Double(windowWidth + gap))))
                        let wallSeed = (seed &+ UInt64(abs(Int(((a.x - middle.x) * 10).rounded()))) &* 31
                            &+ UInt64(abs(Int(((a.y - middle.y) * 10).rounded()))) &* 131) % 16_777_213
                        let windows = hasWindows && columns > 0 && length < 500
                        mesh.walls.append(BuildingWallInstance(
                            origin: SIMD4(Float(a.x), Float(a.y), Float(base), Float(height)),
                            edge: SIMD4(Float(edge.x), Float(edge.y), Float(length), Float(floorHeight)),
                            layout: SIMD4(windowWidth, style.windowHeight, Float(columns), Float(floors)),
                            light: SIMD4(Float(wallSeed), style.litProbability, detail,
                                         eligible ? Float(style.rawValue) * (windows ? 1 : -1) : 0),
                            normal: SIMD4(Float(normal.x), Float(normal.y), Float(seed % 16_777_213), 0)))
                        mesh.wallColors.append(SIMD4(wallColor, variation))
                    }
                }
                let material = BuildingRoofMaterial.resolve(attributes: attributes, pitched: plan?.isPitched == true)
                var roof = BuildingRoofBuilder(height: height, detail: eligible ? detail : 0, wall: wallColor,
                    roof: MapBuildingAppearance.roof(material, attributes: attributes, variant: variant), material: material)
                if let plan { roof.append(plan, rings: rings) } else { roof.appendCap(rings, z: height) }
                guard mesh.roofs.count + roof.vertices.count <= maximumRoofVertices else { continue }
                mesh.roofs += roof.vertices
                mesh.roofFinishes += roof.finishes
                mesh.roofOwners.append((Float(seed % 16_777_213), roof.vertices.count))
                if whole, base < 0.5 { appendGround(outer, glow: hasWindows ? style.litProbability : 0, to: &mesh.ground, strength: detail) }
            }
            if decorated { detailedBuildings += 1 }
        }
        // Elewacje, światło latarni, znaki, drzewa i wyposażenie pytają o osobne zestawy.
        if cache.count >= 8 { cache.removeAll() }
        cache[mesh.signature] = mesh
        return mesh
    }

    private static func identity(_ feature: MLNFeature) -> Int {
        var hash = Hasher()
        hash.combine(feature.identifier.map { String(describing: $0) })
        for key in attributeKeys { hash.combine(feature.attributes[key].map { String(describing: $0) }) }
        for polygon in polygons(feature) {
            for ring in [polygon] + (polygon.interiorPolygons ?? []) {
                for index in 0..<Int(ring.pointCount) {
                    hash.combine(ring.coordinates[index].latitude)
                    hash.combine(ring.coordinates[index].longitude)
                }
            }
        }
        return hash.finalize()
    }

    private static func polygons(_ feature: MLNFeature) -> [MLNPolygon] {
        if let polygon = feature as? MLNPolygon { return [polygon] }
        return (feature as? MLNMultiPolygon)?.polygons ?? []
    }

    private static func outlineKey(_ shapes: [MLNPolygon]) -> String {
        shapes.flatMap { shape in
            (0..<Int(shape.pointCount)).map {
                "\(Int((shape.coordinates[$0].latitude * 1e6).rounded())):\(Int((shape.coordinates[$0].longitude * 1e6).rounded()))"
            }
        }.sorted().joined(separator: ";")
    }

    /// Budynek przecięty kaflem ma kilka obrysów pod jednym identyfikatorem.
    /// Bez pełnego obrysu nie wiadomo, gdzie jest kalenica.
    private static func fragmentedIdentifiers(_ features: [MLNFeature]) -> Set<String> {
        var outlines: [String: Set<String>] = [:]
        for feature in features {
            guard let id = feature.identifier.map({ String(describing: $0) }) else { continue }
            for polygon in polygons(feature) {
                outlines[id, default: []].insert(outlineKey([polygon] + (polygon.interiorPolygons ?? [])))
            }
        }
        return Set(outlines.filter { $0.value.count > 1 }.keys)
    }

    private static func touchesTileEdge(_ polygon: MLNPolygon) -> Bool {
        let points = (0..<Int(polygon.pointCount)).map { mercator(polygon.coordinates[$0]) * 65_536 } // z16
        func alongEdge(_ a: Double, _ b: Double) -> Bool {
            abs(a - b) < 1e-5 && abs(a - a.rounded()) < 1.0 / 2_048
        }
        return zip(points, points.dropFirst()).contains { a, b in
            alongEdge(a.x, b.x) || alongEdge(a.y, b.y)
        }
    }

    private static func ring(_ shape: MLNPolygon, origin: SIMD2<Double>, metersPerWorld: Double) -> [SIMD2<Double>]? {
        var ring: [SIMD2<Double>] = []
        for index in 0..<Int(shape.pointCount) {
            let coordinate = shape.coordinates[index]
            guard CLLocationCoordinate2DIsValid(coordinate) else { continue }
            var point = mercator(coordinate) - origin
            point.x -= point.x.rounded() // nearest world copy at the antimeridian
            point *= metersPerWorld
            if let previous = ring.last, simd_distance(previous, point) < 0.02 { continue }
            ring.append(point)
        }
        if let first = ring.first, let last = ring.last, simd_distance(first, last) < 0.02 { ring.removeLast() }
        return ring.count >= 3 ? ring : nil
    }

    private static func appendGround(_ ring: [SIMD2<Double>], glow: Float, to vertices: inout [SIMD4<Float>], strength: Float) {
        let inner = BuildingOutline.simplified(ring)
        guard let outer = BuildingOutline.inset(inner, by: -2.4) else { return }
        for i in inner.indices {
            let j = (i + 1) % inner.count
            func vertex(_ point: SIMD2<Double>, _ strength: Float) -> SIMD4<Float> {
                SIMD4(Float(point.x), Float(point.y), glow, strength)
            }
            let a = vertex(inner[i], strength), b = vertex(inner[j], strength)
            let c = vertex(outer[j], 0), d = vertex(outer[i], 0)
            vertices += [a, b, c, a, c, d]
        }
    }
}
