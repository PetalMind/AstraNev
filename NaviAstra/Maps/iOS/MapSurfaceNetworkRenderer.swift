import MapLibre
import OSLog
import UIKit

/// Joins the loaded vector geometry without additional network requests or routing changes.
@MainActor
final class MapSurfaceNetworkRenderer {
    private static let prefix = MapEnvironmentStyle.prefix + "network-"
    private static let sourceID = prefix + "source"
    private static let original = MapEnvironmentStyle.prefix + "planet-"
    private var task: Task<Void, Never>?
    private var revision = 0
    private var requestedKey: Int?
    private weak var outputSource: MLNShapeSource?
    private var appearanceKey = ""
    private var latestAppearance: (settings: MapSettings, dark: Bool)?
    private var replacingPaths = false
    private var layerIDs: [String] = []
    private struct PlaneKey: Hashable { let layer: Int; let bridge: Bool }
    private var installedPlanes: Set<PlaneKey> = []
    /// Asfalt zmienia się tylko z publikacją jezdni, więc nie trzeba go przepisywać przy każdym odświeżeniu.
    private struct Road { let surface: MapSurfaceNetworkGeometry.Surface; let south, west, north, east: Double; let count, identity: Int }
    private var roadCache: (publication: Int, roads: [Road])?
    private var fallbackMaxima: [String: Float] = [:]
    private let logger = Logger(subsystem: "NaviAstra", category: "SurfaceNetwork")

    func suspend() {
        revision &+= 1
        task?.cancel(); task = nil; requestedKey = nil
    }

    func configure(in style: MLNStyle) {
        suspend()
        outputSource = nil; appearanceKey = ""; replacingPaths = false
        fallbackMaxima = [:]; layerIDs = []; installedPlanes = []; roadCache = nil
        guard style.source(withIdentifier: MapTilerEnvironmentStyle.sourceID) != nil,
              style.source(withIdentifier: Self.sourceID) == nil,
              let planet = style.source(withIdentifier: MapTilerEnvironmentStyle.sourceID) else { return }
        let source = MLNShapeSource(identifier: Self.sourceID, shape: nil, options: [
            .maximumZoomLevel: 22, .buffer: 128, .simplificationTolerance: 0.05
        ])
        style.addSource(source)
        // The original paths keep native tiles requested even while replaced.
        for sourceLayer in ["pathway", "pedestrian"] {
            let probe = MLNLineStyleLayer(identifier: Self.prefix + "probe-" + sourceLayer,
                source: planet)
            probe.sourceLayerIdentifier = sourceLayer
            probe.minimumZoomLevel = 18
            probe.lineOpacity = NSExpression(forConstantValue: 0)
            style.addLayer(probe)
        }
        let crossing = MLNFillStyleLayer(identifier: Self.prefix + "crossing", source: source)
        crossing.minimumZoomLevel = 18
        crossing.predicate = NSPredicate(format: "_part == %@", "crossing")
        crossing.fillAntialiased = NSExpression(forConstantValue: true)
        if let symbol = style.layer(withIdentifier: Self.original + "point-crossing") {
            style.insertLayer(crossing, below: symbol)
        } else { style.addLayer(crossing) }
        layerIDs.append(crossing.identifier)
    }

    func refresh(on map: MLNMapView, settings: MapSettings, dark: Bool) {
        guard let style = map.style,
              let output = style.source(withIdentifier: Self.sourceID) as? MLNShapeSource else { return }
        if outputSource !== output {
            suspend(); outputSource = output; appearanceKey = ""; replacingPaths = false
        }
        latestAppearance = (settings, dark)
        applyAppearance(in: style, settings: settings, dark: dark)
        // Kamera samochodowa przekracza z18 przy każdym zatrzymaniu. Podmiana chodników w obie strony
        // wyglądała jak doładowywanie, więc w czasie jazdy zostaje jedna, stała postać.
        guard settings.baseMap != .satellite, map.zoomLevel >= 18,
              settings.context != .driving, settings.context != .approachingDestination,
              abs(map.centerCoordinate.latitude) < 80,
              let planet = style.source(withIdentifier: MapTilerEnvironmentStyle.sourceID) as? MLNVectorTileSource else {
            clear(output, in: style)
            return
        }
        let filter = NSPredicate(format: "(indoor == nil OR indoor != true) AND (construction == nil OR construction != true) AND (brunnel == %@ OR ((brunnel == nil OR NOT (brunnel IN %@)) AND (layer == nil OR layer >= 0))) AND (level == nil OR level >= 0)", "bridge", ["bridge", "tunnel"])
        let pathFeatures = planet.features(sourceLayerIdentifiers: ["pathway"], predicate: filter)
        let areaFeatures = planet.features(sourceLayerIdentifiers: ["pedestrian"], predicate: filter)
        var paths: [MapSurfaceNetworkGeometry.Surface] = [], areas: [MapSurfaceNetworkGeometry.Surface] = []
        var roads: [MapSurfaceNetworkGeometry.Surface] = []
        var roadIdentities: [Int] = []
        var count = 0
        func number(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? (value as? String).flatMap(Int.init) ?? 0 }
        func surface(_ feature: MLNFeature, rings: [[DetailedRoad.Point]], road: Bool = false) -> MapSurfaceNetworkGeometry.Surface {
            let attributes = feature.attributes
            let kind = attributes["class"] as? String ?? "footway"
            let width = MapSurfaceAppearance.pathWidths[kind] ?? MapSurfaceAppearance.defaultPathWidth
            return .init(rings: rings, plane: .init(layer: number(attributes[road ? "level" : "layer"]),
                level: road ? 0 : number(attributes["level"]),
                bridge: road ? ((attributes["bridge"] as? NSNumber)?.boolValue ?? false) : attributes["brunnel"] as? String == "bridge"),
                kind: kind, paved: (attributes["paved"] as? NSNumber)?.boolValue, width: width)
        }
        func points(_ line: MLNMultiPoint) -> [DetailedRoad.Point] {
            (0..<Int(line.pointCount)).compactMap {
                let c = line.coordinates[$0]
                guard CLLocationCoordinate2DIsValid(c) else { return nil }
                return DetailedRoad.Point(latitude: c.latitude, longitude: c.longitude)
            }
        }
        func rings(_ polygon: MLNPolygon) -> [[DetailedRoad.Point]] {
            [points(polygon)] + (polygon.interiorPolygons ?? []).map(points)
        }
        for feature in pathFeatures {
            let lines: [MLNPolyline]
            if let line = feature as? MLNPolyline { lines = [line] }
            else if let multi = feature as? MLNMultiPolyline { lines = multi.polylines }
            else { continue }
            for line in lines {
                let coordinates = points(line)
                guard coordinates.count >= 2 else { continue }
                count += coordinates.count
                paths.append(surface(feature, rings: [coordinates]))
            }
        }
        for feature in areaFeatures {
            let polygons: [MLNPolygon]
            if let polygon = feature as? MLNPolygon { polygons = [polygon] }
            else if let multi = feature as? MLNMultiPolygon { polygons = multi.polygons }
            else { continue }
            for polygon in polygons {
                let coordinates = rings(polygon)
                count += coordinates.reduce(0) { $0 + $1.count }
                areas.append(surface(feature, rings: coordinates))
            }
        }
        let bounds = map.visibleCoordinateBounds
        let latitudeMargin = 100.0 / 111_320
        let longitudeMargin = latitudeMargin / max(0.1, cos(map.centerCoordinate.latitude * .pi / 180))
        for road in roadSurfaces(in: style, surface: { surface($0, rings: $1, road: true) }, rings: rings) {
            if bounds.sw.longitude < bounds.ne.longitude {
                guard road.north >= bounds.sw.latitude - latitudeMargin, road.south <= bounds.ne.latitude + latitudeMargin,
                      road.east >= bounds.sw.longitude - longitudeMargin,
                      road.west <= bounds.ne.longitude + longitudeMargin else { continue }
            }
            count += road.count
            roads.append(road.surface)
            roadIdentities.append(road.identity)
        }
        let crossingSource = style.source(withIdentifier: MapCrosswalkRenderer.sourceID) as? MLNShapeSource
        let crossingPoints = (crossingSource?.shape as? MLNShapeCollectionFeature)?.shapes.compactMap { $0 as? MLNPointFeature } ?? []
        let crossings: [MapSurfaceNetworkGeometry.Crossing] = crossingPoints.compactMap {
            guard let rotation = ($0.attributes["_crosswalkRotation"] as? NSNumber)?.doubleValue,
                  rotation.isFinite, CLLocationCoordinate2DIsValid($0.coordinate),
                  ($0.attributes["_crosswalkGround"] as? NSNumber)?.boolValue != false else { return nil }
            return .init(point: .init(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude), rotation: rotation,
                         bump: $0.attributes["_crosswalkKind"] as? String == MapCrosswalkAppearance.kind(bump: true))
        }
        // An over-budget snapshot keeps all native geometry, rather than replacing just a subset.
        guard count <= 20_000, paths.count + areas.count + roads.count <= 1_500, crossings.count <= MapCrosswalkRenderer.crossingLimit,
              (paths + areas).allSatisfy({ (-3...5).contains($0.plane.layer) }) else {
            clear(output, in: style)
            return
        }
        let input = MapSurfaceNetworkGeometry.Input(latitude: map.centerCoordinate.latitude,
            longitude: map.centerCoordinate.longitude, paths: paths, areas: areas, roads: roads, crossings: crossings)
        var hasher = Hasher()
        hasher.combine(roadIdentities.sorted())
        for collection in [paths, areas] {
            let identities = collection.map(Self.identity).sorted()
            hasher.combine(identities)
        }
        for c in crossings { hasher.combine(c.point.latitude); hasher.combine(c.point.longitude); hasher.combine(c.rotation); hasher.combine(c.bump) }
        let key = hasher.finalize()
        guard requestedKey != key else { return }
        suspend(); requestedKey = key
        // Retain the published snapshot until its replacement is ready. Clearing
        // it here flashes native paths on every tile update and camera gesture.
        let token = revision
        task = Task { [weak self, weak map, weak output] in
            do {
                let worker = Task.detached(priority: .utility) { try MapSurfaceNetworkGeometry.build(input) }
                let result = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                try Task.checkCancellation()
                guard let self, let map, let output, self.revision == token,
                      map.style?.source(withIdentifier: Self.sourceID) === output else { return }
                var shapes: [MLNShape] = []
                for (index, graphic) in result.graphics.enumerated() {
                    if index.isMultiple(of: 128) {
                        await Task.yield(); try Task.checkCancellation()
                        guard self.revision == token, map.style?.source(withIdentifier: Self.sourceID) === output else { return }
                    }
                    let rings = graphic.rings.map { $0.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) } }
                    guard var outer = rings.first, outer.count >= 4 else { continue }
                    let holes = rings.dropFirst().map { ring -> MLNPolygon in
                        var coordinates = ring
                        return MLNPolygon(coordinates: &coordinates, count: UInt(coordinates.count))
                    }
                    let polygon = MLNPolygonFeature(coordinates: &outer, count: UInt(outer.count), interiorPolygons: holes)
                    var attributes: [String: Any] = ["_part": graphic.part, "_layer": graphic.plane.layer,
                        "_bridge": graphic.plane.bridge, "class": graphic.kind]
                    if let paved = graphic.paved { attributes["paved"] = paved }
                    polygon.attributes = attributes; shapes.append(polygon)
                }
                if let style = map.style {
                    self.installPlanes(Set(result.graphics.filter { $0.part != "crossing" }
                        .map { PlaneKey(layer: $0.plane.layer, bridge: $0.plane.bridge) }), in: style)
                    if let latest = self.latestAppearance { self.applyAppearance(in: style, settings: latest.settings, dark: latest.dark) }
                    output.shape = MLNShapeCollectionFeature(shapes: shapes)
                    MapDetailPolicy.contentChanged()
                    self.replacePaths(!paths.isEmpty || !areas.isEmpty, in: style)
                    let identities = result.resolvedCrossings.map { index in
                        MapCrosswalkRenderer.identity(latitude: crossings[index].point.latitude, longitude: crossings[index].point.longitude)
                    }
                    (style.layer(withIdentifier: Self.original + "point-crossing") as? MLNSymbolStyleLayer)?.predicate = identities.isEmpty ? nil
                        : NSPredicate(format: "NOT (_crosswalkIdentity IN %@)", identities)
                }
                self.task = nil
            } catch {
                guard !Task.isCancelled, let self, self.revision == token else { return }
                self.task = nil
                self.logger.debug("Surface network retained native geometry: \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    /// Czyści tylko raz. Ponowne wysłanie pustego źródła wymuszało nową klatkę,
    /// a ta kolejne odświeżenie, więc nieruchoma mapa nigdy nie odpoczywała.
    private func clear(_ output: MLNShapeSource, in style: MLNStyle) {
        suspend(); replacePaths(false, in: style)
        guard output.shape != nil else { return }
        output.shape = nil
        (style.layer(withIdentifier: Self.original + "point-crossing") as? MLNSymbolStyleLayer)?.predicate = nil
    }

    private func replacePaths(_ enabled: Bool, in style: MLNStyle) {
        guard replacingPaths != enabled else { return }
        replacingPaths = enabled
        for layer in style.layers {
            let id = layer.identifier
            let path = id.hasPrefix(Self.original + "path-") && !id.hasSuffix("steps")
            guard path || ["pedestrian", "pedestrian-bridge", "pedestrian-pattern"].contains(where: { id == Self.original + $0 }) else { continue }
            if enabled { fallbackMaxima[id] = layer.maximumZoomLevel; layer.maximumZoomLevel = 18 }
            else if let maximum = fallbackMaxima.removeValue(forKey: id) { layer.maximumZoomLevel = maximum }
        }
    }

    private static func identity(_ item: MapSurfaceNetworkGeometry.Surface) -> Int {
        var content = Hasher()
        content.combine(item.plane); content.combine(item.kind); content.combine(item.paved)
        for ring in item.rings {
            content.combine(ring.count)
            for p in ring { content.combine(p.latitude); content.combine(p.longitude) }
        }
        return content.finalize()
    }

    private func roadSurfaces(in style: MLNStyle, surface: (MLNFeature, [[DetailedRoad.Point]]) -> MapSurfaceNetworkGeometry.Surface,
                              rings: (MLNPolygon) -> [[DetailedRoad.Point]]) -> [Road] {
        let shapes = style.source(withIdentifier: DetailedRoadRenderer.surfaceSourceID) as? MLNShapeSource
        if shapes != nil, let roadCache, roadCache.publication == DetailedRoadRenderer.publication { return roadCache.roads }
        let features: [MLNFeature]
        if let shapes {
            features = (shapes.shape as? MLNShapeCollectionFeature)?.shapes.map { $0 as MLNFeature } ?? []
        } else if let tiles = style.source(withIdentifier: DetailedRoadRenderer.tileSourceID) as? MLNVectorTileSource,
                  let layer = style.layer(withIdentifier: DetailedRoadRenderer.prefix + "-0-ground-surface") as? MLNVectorStyleLayer,
                  let name = layer.sourceLayerIdentifier {
            features = tiles.features(sourceLayerIdentifiers: [name], predicate: NSPredicate(format: "kind == %@", "surface"))
        } else { return [] }
        var roads: [Road] = []
        for feature in features where feature.attributes["kind"] as? String == "surface"
            && feature.attributes["renderLevel"] as? String != "underground"
            && ["exact", "derived", "estimated"].contains(feature.attributes["confidence"] as? String ?? "") {
            let polygons: [MLNPolygon]
            if let polygon = feature as? MLNPolygon { polygons = [polygon] }
            else if let multi = feature as? MLNMultiPolygon { polygons = multi.polygons }
            else { continue }
            for polygon in polygons {
                let item = surface(feature, rings(polygon))
                guard let outer = item.rings.first, let first = outer.first else { continue }
                var (south, north, west, east) = (first.latitude, first.latitude, first.longitude, first.longitude)
                for point in outer {
                    south = min(south, point.latitude); north = max(north, point.latitude)
                    west = min(west, point.longitude); east = max(east, point.longitude)
                }
                roads.append(Road(surface: item, south: south, west: west, north: north, east: east,
                                  count: item.rings.reduce(0) { $0 + $1.count }, identity: Self.identity(item)))
            }
        }
        if shapes != nil { roadCache = (DetailedRoadRenderer.publication, roads) }
        return roads
    }

    /// Dodaje tylko poziomy obecne w gotowej sieci, zwykle sam grunt i ewentualnie kładkę.
    private func installPlanes(_ planes: Set<PlaneKey>, in style: MLNStyle) {
        guard let source = outputSource else { return }
        let missing = planes.subtracting(installedPlanes).filter { (-3...5).contains($0.layer) }
        guard !missing.isEmpty else { return }
        for plane in missing.sorted(by: { $0.layer < $1.layer }) {
            func id(_ layer: Int, _ part: String) -> String { Self.prefix + "\(layer)-\(plane.bridge)-" + part }
            let next = installedPlanes.filter { $0.bridge == plane.bridge && $0.layer > plane.layer }.map(\.layer).min()
            let anchor = next.flatMap { style.layer(withIdentifier: id($0, "surface")) }
                ?? style.layer(withIdentifier: Self.original + "path-" + (plane.bridge ? "bridge-" : "ground-") + "edge")
            installedPlanes.insert(plane)
            for part in ["surface", "paving", "edge"] {
                let layer = MLNFillStyleLayer(identifier: id(plane.layer, part), source: source)
                layer.minimumZoomLevel = 18
                layer.fillAntialiased = NSExpression(forConstantValue: true)
                let filter = NSPredicate(format: "_layer == %d AND _bridge == %@ AND _part == %@", plane.layer,
                    NSNumber(value: plane.bridge), part == "paving" ? "surface" : part)
                layer.predicate = part == "paving" ? NSCompoundPredicate(andPredicateWithSubpredicates: [
                    // Kostka pasuje do chodnika i placu; ścieżka rowerowa jest gładka.
                    filter, NSPredicate(format: "paved == true AND class != %@", "cycleway")]) : filter
                if let anchor { style.insertLayer(layer, below: anchor) } else { style.addLayer(layer) }
                layerIDs.append(layer.identifier)
            }
        }
        appearanceKey = ""
    }

    private func applyAppearance(in style: MLNStyle, settings: MapSettings, dark: Bool) {
        let key = "\(dark):\(settings.context)"
        guard appearanceKey != key else { return }
        appearanceKey = key
        let quiet = settings.context == .driving ? 0.72 : 1.0
        for id in layerIDs {
            guard let layer = style.layer(withIdentifier: id) as? MLNFillStyleLayer else { continue }
            if id.hasSuffix("crossing") {
                layer.fillColor = MapSurfaceAppearance.Tone.marking.expression(dark: dark)
                layer.fillOpacity = NSExpression(forConstantValue: 0.92)
            } else if id.hasSuffix("edge") {
                layer.fillColor = MapSurfaceAppearance.Tone.kerb.expression(dark: dark)
                // Keep coplanar surfaces out of the opaque depth-writing pass.
                layer.fillOpacity = NSExpression(forConstantValue: quiet * 0.995)
            } else if id.hasSuffix("paving") {
                layer.fillPattern = NSExpression(forConstantValue: MapSurfaceAppearance.pavingName(dark: dark))
                layer.fillOpacity = NSExpression(forConstantValue: settings.context == .driving ? 0.04 : 0.08)
            } else {
                layer.fillColor = NSExpression(mglJSONObject: MapSurfaceAppearance.pathColor(dark: dark, cycling: settings.context == .cycling))
                // Keep coplanar surfaces out of the opaque depth-writing pass.
                layer.fillOpacity = NSExpression(forConstantValue: quiet * 0.995)
            }
        }
    }
}
