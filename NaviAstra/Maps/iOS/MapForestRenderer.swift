import Foundation
import MapLibre
import simd
import UIKit

/// Sadzi modele drzew w pobliskich lasach i rysuje pod nimi miękkie cienie.
/// Granice lasu pochodzą z kafli; położenie pojedynczych drzew jest umowne.
@MainActor
final class MapForestRenderer {
    private static let sourceID = MapEnvironmentStyle.prefix + "tree-shadow-source"
    private static let shadowID = MapEnvironmentStyle.prefix + "tree-shadows"
    /// Zmienia się tylko razem z zestawem drzew, więc warstwa nie porównuje setek kluczy.
    private(set) var revision = 0
    private(set) var instances: [MapEnvironmentModelInstance] = []
    private struct Scene {
        var center: CLLocationCoordinate2D
        var radius: Double
        var loaded: Date
        var woods: [MapForestPlanting.Area] = []
        var blocked: [MapForestPlanting.Area] = []
        var lines: [MapForestPlanting.Line] = []
    }
    private struct Request: Equatable {
        let latitude: Int
        let longitude: Int
        let radius: Double
        let limit: Int
        let loaded: Date
    }
    private var scene: Scene?
    private var request: Request?
    private var shadowKey = ""
    private weak var shadowLayer: MLNCircleStyleLayer?

    func reset() {
        scene = nil
        request = nil
        shadowKey = ""
        setInstances([])
    }

    func configure(in style: MLNStyle) {
        guard style.source(withIdentifier: Self.sourceID) == nil else {
            shadowLayer = style.layer(withIdentifier: Self.shadowID) as? MLNCircleStyleLayer
            return
        }
        let source = MLNShapeSource(identifier: Self.sourceID, shape: nil, options: nil)
        style.addSource(source)
        let shadows = MLNCircleStyleLayer(identifier: Self.shadowID, source: source)
        shadows.minimumZoomLevel = Float(MapEnvironmentModelPolicy.minimumZoom)
        // Promień w metrach: przy z15 jeden punkt to 2,39 m razy cosinus szerokości.
        let scale: Double = 32_768 / 78_271.517
        shadows.circleRadius = NSExpression(mglJSONObject: ["interpolate", ["exponential", 2], ["zoom"],
            15, ["*", ["get", "_radius"], scale], 22, ["*", ["get", "_radius"], scale * 128]])
        shadows.circleBlur = NSExpression(forConstantValue: 0.7)
        shadows.circlePitchAlignment = NSExpression(forConstantValue: "map")
        shadows.circleScaleAlignment = NSExpression(forConstantValue: "map")
        shadows.isVisible = false
        shadowLayer = shadows
        // Cień leży na ziemi: nad drogami, pod budynkami, trasą i etykietami.
        if let building = style.layers.first(where: { ($0 as? MLNVectorStyleLayer)?.sourceLayerIdentifier == "building" }) {
            style.insertLayer(shadows, below: building)
        } else if let label = style.layers.first(where: { $0 is MLNSymbolStyleLayer }) {
            style.insertLayer(shadows, below: label)
        } else {
            style.addLayer(shadows)
        }
    }

    func apply(to style: MLNStyle, dark: Bool, visible: Bool) {
        guard let shadows = style.layer(withIdentifier: Self.shadowID) as? MLNCircleStyleLayer else { return }
        shadows.circleColor = NSExpression(forConstantValue: UIColor(naviHex: dark ? 0x04090A : 0x1D3A24))
        shadows.circleOpacity = NSExpression(forConstantValue: dark ? 0.50 : 0.34)
        if !visible { hideShadows() }
    }

    func hideShadows() {
        shadowLayer?.isVisible = false
    }

    // MARK: - Sadzenie

    func refresh(on map: MLNMapView, policy: MapEnvironmentModelPolicy,
                 focus: CLLocationCoordinate2D?) {
        guard let style = map.style, map.zoomLevel >= MapEnvironmentModelPolicy.minimumForestZoom else {
            request = nil
            setInstances([])
            return
        }
        var center = map.centerCoordinate
        let latitudeScale = 111_319.4908
        // Ten sam pas 0,25° co w siatce drzew: skala nie zmienia się przy każdym kroku.
        let band: Double = (floor(center.latitude * 4) + 0.5) / 4
        let longitudeScale: Double = latitudeScale * max(0.1, cos(band * .pi / 180))
        var radius = policy.forestRadius
        if policy.navigating {
            // W czasie jazdy widać głównie teren przed pojazdem.
            if let focus, CLLocationCoordinate2DIsValid(focus) { center = focus }
            let heading = map.direction * .pi / 180
            center.latitude += cos(heading) * radius * 0.45 / latitudeScale
            center.longitude += sin(heading) * radius * 0.45 / longitudeScale
        } else {
            let metersPerPoint = 78_271.517 * cos(center.latitude * .pi / 180) / pow(2, map.zoomLevel)
            let visible = 0.62 * Double(max(map.bounds.width, map.bounds.height)) * metersPerPoint
            radius = (max(180, min(radius, visible)) / 20).rounded() * 20
        }
        // Skok środka co 25 m utrzymuje ten sam zestaw przy drobnym ruchu mapy.
        let row = Int((center.latitude * latitudeScale / 25).rounded())
        let column = Int((center.longitude * longitudeScale / 25).rounded())
        center.latitude = Double(row) * 25 / latitudeScale
        center.longitude = Double(column) * 25 / longitudeScale

        loadScene(in: style, center: center, radius: radius, scale: SIMD2(longitudeScale, latitudeScale),
                  constrained: policy.constrained)
        guard let scene else { return }
        let next = Request(latitude: row, longitude: column, radius: radius, limit: policy.maximumForestTrees,
                           loaded: scene.loaded)
        guard next != request else { return }
        request = next
        let trees = MapForestPlanting.trees(woods: scene.woods, blocked: scene.blocked, lines: scene.lines,
            center: .init(longitude: center.longitude, latitude: center.latitude),
            radius: radius, limit: policy.maximumForestTrees)
        setInstances(trees.compactMap(Self.instance))
    }

    private func setInstances(_ next: [MapEnvironmentModelInstance]) {
        guard next.count != instances.count
                || !zip(next, instances).allSatisfy({ $0.key == $1.key && $0.presence == $1.presence }) else { return }
        instances = next
        revision += 1
    }

    private static func instance(_ tree: MapForestPlanting.Tree) -> MapEnvironmentModelInstance? {
        guard let mesh = MapEnvironmentMeshCatalog.forestTree(variant: tree.variant, conifer: tree.conifer) else { return nil }
        let growth = 0.8 + tree.size * 0.55
        let width = (tree.conifer ? 5.2 : 7.4) * growth, height = (tree.conifer ? 13 : 10.5) * growth
        return MapEnvironmentModelInstance(key: tree.key, mesh: mesh,
            pose: MapObjectPose(coordinate: .init(latitude: tree.point.latitude, longitude: tree.point.longitude),
                                bearing: (tree.turn * 360).rounded(), scale: SIMD3(width, width, height)),
            crown: MapEnvironmentMeshCatalog.crownColor(tone: tree.tone, conifer: tree.conifer),
            presence: Float(tree.presence))
    }

    // MARK: - Dane kafli

    /// Odczyt obejmuje zapas 200 m, dlatego zwykle wystarcza na kilka sekund jazdy.
    private func loadScene(in style: MLNStyle, center: CLLocationCoordinate2D, radius: Double,
                           scale: SIMD2<Double>, constrained: Bool) {
        let reserve = 200.0
        if let scene {
            let moved = hypot((scene.center.longitude - center.longitude) * scale.x,
                              (scene.center.latitude - center.latitude) * scale.y)
            let lifetime = (scene.woods.isEmpty ? 2.0 : 5.0) * (constrained ? 2 : 1)
            if moved < reserve - 30, scene.radius >= radius, Date().timeIntervalSince(scene.loaded) < lifetime { return }
        }
        var next = Scene(center: center, radius: radius, loaded: .now)
        let reach = radius + reserve
        let west = center.longitude - reach / scale.x, east = center.longitude + reach / scale.x
        let south = center.latitude - reach / scale.y, north = center.latitude + reach / scale.y

        /// Zwraca pierścień tylko wtedy, gdy zahacza o obsługiwany obszar.
        func points(_ shape: MLNMultiPoint) -> [MapForestPlanting.Point]? {
            let count = Int(shape.pointCount)
            guard count >= 2 else { return nil }
            var result: [MapForestPlanting.Point] = []
            result.reserveCapacity(count)
            var minimum = SIMD2(Double.infinity, .infinity), maximum = SIMD2(-Double.infinity, -.infinity)
            for index in 0..<count {
                let coordinate = shape.coordinates[index]
                guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
                let value = SIMD2(coordinate.longitude, coordinate.latitude)
                minimum = simd_min(minimum, value); maximum = simd_max(maximum, value)
                result.append(.init(longitude: value.x, latitude: value.y))
            }
            guard maximum.x >= west, minimum.x <= east, maximum.y >= south, minimum.y <= north else { return nil }
            return result
        }
        func areas(_ features: [MLNFeature], clearance: Double = 0) -> [MapForestPlanting.Area] {
            features.flatMap { feature -> [MapForestPlanting.Area] in
                let polygons = (feature as? MLNPolygon).map { [$0] } ?? (feature as? MLNMultiPolygon)?.polygons ?? []
                let leaf = (feature.attributes["leaf_type"] as? String).flatMap(MapNaturePattern.Leaf.init) ?? .neutral
                return polygons.compactMap { polygon in
                    guard let outer = points(polygon) else { return nil }
                    return .init(rings: [outer] + (polygon.interiorPolygons ?? []).compactMap(points),
                                 leaf: leaf, clearance: clearance)
                }
            }
        }
        let base = style.source(withIdentifier: "openmaptiles") as? MLNVectorTileSource
        // Te same obszary, które mapa pokazuje jako las.
        if let planet = style.source(withIdentifier: MapTilerEnvironmentStyle.sourceID) as? MLNVectorTileSource {
            next.woods = areas(planet.features(sourceLayerIdentifiers: ["wood"], predicate: nil))
        } else if let base {
            next.woods = areas(base.features(sourceLayerIdentifiers: ["landcover"],
                predicate: NSPredicate(format: "class == %@ OR subclass IN %@", "wood", ["forest", "wood"])))
        }
        if !next.woods.isEmpty, let base {
            next.blocked = areas(base.features(sourceLayerIdentifiers: ["water"], predicate: nil), clearance: 2.5)
                + areas(base.features(sourceLayerIdentifiers: ["building"], predicate: nil), clearance: 4)
                + areas(base.features(sourceLayerIdentifiers: ["landuse"],
                    predicate: NSPredicate(format: "class IN %@", ["pitch", "playground", "stadium", "track", "parking"])))
            // Drogi w tunelu nie zajmują powierzchni lasu.
            for feature in base.features(sourceLayerIdentifiers: ["transportation"],
                                         predicate: NSPredicate(format: "brunnel == nil OR brunnel != %@", "tunnel")) {
                let shapes = (feature as? MLNPolyline).map { [$0] } ?? (feature as? MLNMultiPolyline)?.polylines ?? []
                let clearance = Self.clearance(feature.attributes["class"] as? String)
                next.lines += shapes.compactMap(points).map { .init(points: $0, clearance: clearance) }
            }
            for feature in base.features(sourceLayerIdentifiers: ["waterway"],
                                         predicate: NSPredicate(format: "brunnel == nil OR brunnel != %@", "tunnel")) {
                let shapes = (feature as? MLNPolyline).map { [$0] } ?? (feature as? MLNMultiPolyline)?.polylines ?? []
                next.lines += shapes.compactMap(points).map { .init(points: $0, clearance: 4) }
            }
        }
        scene = next
    }

    /// Odstęp pnia od osi: połowa jezdni, pobocze i promień korony.
    private static func clearance(_ roadClass: String?) -> Double {
        switch roadClass {
        case "motorway", "trunk": 15
        case "primary": 11
        case "secondary", "tertiary": 9.5
        case "minor", "rail", "transit": 8
        case "service", "track": 6
        case "path", "pedestrian": 4.5
        default: 8
        }
    }

    // MARK: - Cienie

    func updateShadows(in style: MLNStyle, trees: [MapEnvironmentModelInstance], visible: Bool) {
        guard let source = style.source(withIdentifier: Self.sourceID) as? MLNShapeSource else { return }
        let layer = style.layer(withIdentifier: Self.shadowID)
        if layer?.isVisible != visible { layer?.isVisible = visible }
        guard visible else { return }
        // Drzewa z danych mają własne klucze; posadzone opisuje numer rewizji.
        let key = "\(revision):" + trees.map { "\($0.key):\(Int($0.pose.scale.x * 10)):\(Int($0.presence * 5))" }.joined(separator: "|")
        guard key != shadowKey else { return }
        shadowKey = key
        source.shape = MLNShapeCollectionFeature(shapes: (trees + instances).map { tree in
            let radius = max(tree.pose.scale.x, tree.pose.scale.y) * 0.5 * Double(tree.presence.squareRoot())
            let latitude = tree.pose.coordinate.latitude, cosine = max(0.1, cos(latitude * .pi / 180))
            let point = MLNPointFeature()
            // Światło modeli pada z północnego zachodu.
            point.coordinate = .init(latitude: latitude - radius * 0.55 / 111_319.4908,
                                     longitude: tree.pose.coordinate.longitude + radius * 0.5 / (111_319.4908 * cosine))
            point.attributes = ["_radius": radius * 1.15 / cosine]
            return point
        })
    }
}
