#if os(iOS)
import MapLibre
import UIKit
import simd

/// Dopasowuje jeden punkt sportowy do jednego prostokątnego boiska. Bez jednoznacznej
/// dyscypliny boisko dostaje tylko nawierzchnię i linię obwodową.
@MainActor
final class MapSportSurfaceRenderer {
    private static let prefix = MapEnvironmentStyle.prefix + "sport-"
    private static let sourceID = prefix + "source"
    private var refreshedAt = Date.distantPast
    private var contentKey = ""
    private var refreshTask: Task<Void, Never>?
    private var active = false
    private var frames: [String: PitchFrame] = [:]
    private var appliedDark: Bool?
    private struct Model {
        let ground: [MLNShape]
        let equipment: [MLNShape]
        let coordinate: CLLocationCoordinate2D
        let width: Double
        var seen: Date
    }
    private var models: [String: Model] = [:]

    func suspend() { refreshTask?.cancel(); refreshTask = nil }

    func configure(in style: MLNStyle) {
        refreshTask?.cancel()
        refreshTask = nil
        refreshedAt = .distantPast
        contentKey = ""
        appliedDark = nil
        frames.removeAll()
        models.removeAll()
        active = false
        guard style.source(withIdentifier: Self.sourceID) == nil,
              let leisure = style.layers.first(where: {
                  ($0 as? MLNVectorStyleLayer)?.sourceIdentifier == MapTilerEnvironmentStyle.sourceID
                      && ($0 as? MLNVectorStyleLayer)?.sourceLayerIdentifier == "leisure"
              }) else { return }
        let source = MLNShapeSource(identifier: Self.sourceID, shape: nil,
            options: [.maximumZoomLevel: 22, .buffer: 64, .simplificationTolerance: 0])
        style.addSource(source)
        let surface = MLNFillStyleLayer(identifier: Self.prefix + "surface", source: source)
        surface.minimumZoomLevel = 17.2
        surface.predicate = NSPredicate(format: "_part == %@", "surface")
        surface.fillAntialiased = NSExpression(forConstantValue: true)
        style.insertLayer(surface, above: leisure)
        let equipment = MLNFillExtrusionStyleLayer(identifier: Self.prefix + "equipment", source: source)
        equipment.minimumZoomLevel = 18
        equipment.predicate = NSPredicate(format: "_part == %@", "equipment")
        equipment.fillExtrusionBase = NSExpression(forKeyPath: "_base")
        equipment.fillExtrusionHeight = NSExpression(forKeyPath: "_top")
        equipment.fillExtrusionOpacity = NSExpression(forConstantValue: 1)
        // Bramki i kosze są bryłami, więc nie mogą leżeć pod jezdniami ani elewacjami.
        if let facade = style.layer(withIdentifier: MapBuildingFacadeLayer.layerID) {
            style.insertLayer(equipment, above: facade)
        } else {
            style.insertLayer(equipment, above: surface)
        }
        let lines = MLNLineStyleLayer(identifier: Self.prefix + "markings", source: source)
        lines.minimumZoomLevel = 17.4
        lines.predicate = NSPredicate(format: "_part == %@", "markings")
        lines.lineJoin = NSExpression(forConstantValue: "round")
        // Od z20 szerokość odpowiada malowanej linii 10–12 cm; dalej zostaje czytelny włos.
        lines.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["exponential", 2], ["zoom"], 17.4, 0.6, 20, 2, 22, 8])
        style.insertLayer(lines, above: surface)
    }

    func refresh(on map: MLNMapView, settings: MapSettings, dark: Bool, enabled: Bool) {
        guard let style = map.style,
              let output = style.source(withIdentifier: Self.sourceID) as? MLNShapeSource else { return }
        let visible = enabled && settings.baseMap != .satellite && map.zoomLevel >= (active ? 17.2 : 17.5)
        active = visible
        let surface = style.layer(withIdentifier: Self.prefix + "surface") as? MLNFillStyleLayer
        let lines = style.layer(withIdentifier: Self.prefix + "markings") as? MLNLineStyleLayer
        surface?.isVisible = visible
        lines?.isVisible = visible
        style.layer(withIdentifier: Self.prefix + "equipment")?.isVisible = visible && settings.overlays.poi && settings.visiblePOICategories.contains(.attractions)
            && settings.cameraMode == .threeD
        guard visible else {
            refreshTask?.cancel()
            refreshTask = nil
            return
        }
        let quiet = settings.context.isNavigating ? 0.55 : 1.0
        surface?.fillOpacity = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"],
            17.2, 0, 17.8, 0.92 * quiet])
        applyPalette(surface: surface, lines: lines, equipment: style.layer(withIdentifier: Self.prefix + "equipment"), dark: dark)
        lines?.lineOpacity = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 17.4, 0, 18, ["*", quiet * 0.9, ["get", "_detail"]]])
        let elapsed = Date().timeIntervalSince(refreshedAt)
        guard elapsed >= MapDetailPolicy.refreshInterval else { return }
        refreshedAt = .now
        guard let planet = style.source(withIdentifier: MapTilerEnvironmentStyle.sourceID) as? MLNVectorTileSource else { return }
        // Read the original sport points, including unnamed facilities, not collision-filtered symbols.
        let points = planet.features(sourceLayerIdentifiers: ["poi_sport"], predicate: nil)
            .compactMap { $0 as? MLNPointFeature }
        var pitches: [(polygon: MLNPolygon, frame: PitchFrame, key: String)] = []
        var seen = Set<String>()
        for feature in planet.features(sourceLayerIdentifiers: ["leisure"], predicate: NSPredicate(format: "class == %@", "pitch")) {
            let polygons: [MLNPolygon]
            if let polygon = feature as? MLNPolygon { polygons = [polygon] }
            else if let multi = feature as? MLNMultiPolygon { polygons = multi.polygons }
            else { continue }
            for polygon in polygons {
                guard polygon.pointCount >= 4, polygon.pointCount <= 32 else { continue }
                let geometryKey = (0..<Int(polygon.pointCount)).map {
                    "\(polygon.coordinates[$0].latitude):\(polygon.coordinates[$0].longitude)"
                }.sorted().joined(separator: ";")
                guard let frame = frames[geometryKey] ?? PitchFrame(polygon: polygon) else { continue }
                frames[geometryKey] = frame
                let screen = (0..<Int(polygon.pointCount)).map { map.convert(polygon.coordinates[$0], toPointTo: map) }
                guard screen.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { continue }
                let bounds = screen.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: CGSize(width: 1, height: 1))) }
                guard bounds.intersects(map.bounds.insetBy(dx: -80, dy: -80)) else { continue }
                let key = frame.identity
                guard seen.insert(key).inserted else { continue }
                pitches.append((polygon, frame, key))
                if pitches.count >= 250 { break }
            }
            if pitches.count >= 250 { break }
        }
        for pitch in pitches {
            let contained = points.filter { pitch.frame.contains($0.coordinate) }
            // Tile buffers may repeat the same POI. Different points, including different
            // disciplines at the same location, must not classify the whole polygon.
            var unique: [String: MLNPointFeature] = [:]
            for point in contained {
                let sport = point.attributes["class"] as? String ?? ""
                let id = "\(point.identifier.map { String(describing: $0) } ?? ""):\(sport):\(point.coordinate.latitude):\(point.coordinate.longitude)"
                unique[id] = point
            }
            var sport = MapSportKind.other
            if unique.count == 1, let point = unique.values.first,
               pitches.filter({ $0.frame.contains(point.coordinate) }).count == 1 {
                sport = MapSportKind.resolve(layer: "poi_sport", attributes: point.attributes) ?? .other
            }
            // Chwilowy brak kafla z punktem nie odbiera boisku znanej dyscypliny.
            if unique.isEmpty, let known = models.keys.first(where: { $0.hasPrefix(pitch.key + ":") }) {
                models[known]?.seen = .now
                continue
            }
            let modelKey = pitch.key + ":" + sport.rawValue
            models = models.filter { !$0.key.hasPrefix(pitch.key + ":") || $0.key == modelKey }
            if models[modelKey] != nil { models[modelKey]?.seen = .now; continue }
            let frame = pitch.frame, size = frame.high - frame.low
            // Gdy linie dyscypliny wychodzą poza skośny obrys, zostaje sama linia obwodowa.
            guard let court = [sport, .other].lazy.map({ MapSportCourt(sport: $0, length: size.x, width: size.y) })
                .first(where: { $0.markings.allSatisfy { $0.allSatisfy { frame.contains(frame.coordinate($0)) } } }) else { continue }
            var ground: [MLNShape] = []
            func area(_ polygon: MLNPolygonFeature, _ tone: MapSportCourt.Tone) {
                polygon.attributes = ["_part": "surface", "_fill": Self.fillKey(sport, tone)]
                ground.append(polygon)
            }
            area(MLNPolygonFeature(coordinates: pitch.polygon.coordinates, count: pitch.polygon.pointCount), court.outlineTone)
            for (ring, tone) in court.areas {
                var coordinates = ring.map(frame.coordinate)
                area(MLNPolygonFeature(coordinates: &coordinates, count: UInt(coordinates.count)), tone)
            }
            for marking in court.markings {
                var coordinates = marking.map(frame.coordinate)
                let line = MLNPolylineFeature(coordinates: &coordinates, count: UInt(coordinates.count))
                line.attributes = ["_part": "markings"]
                ground.append(line)
            }
            let equipment = MapStreetFurnitureGeometry.merged(court.equipment, attributes: ["_part": "equipment"], coordinate: frame.coordinate)
            models[modelKey] = Model(ground: ground, equipment: equipment, coordinate: frame.coordinate(.zero),
                width: min(size.x, size.y), seen: .now)
        }
        models = models.filter { Date().timeIntervalSince($0.value.seen) < MapDetailPolicy.retention
            && MapDetailPolicy.contains($0.value.coordinate, on: map, margin: 512) }
        if models.count > 250 { models = Dictionary(uniqueKeysWithValues: models.sorted { $0.value.seen > $1.value.seen }.prefix(250).map { ($0.key, $0.value) }) }
        if frames.count > 512 { frames.removeAll() }
        var shapes: [MLNShape] = []
        var keys: [String] = []
        var equipmentCount = 0
        for (id, model) in models.sorted(by: { $0.key < $1.key }) {
            let pixels = MapDetailPolicy.projectedSpan(at: model.coordinate, meters: model.width, on: map)
            let detail = (MapDetailPolicy.smooth(pixels, from: 24, to: 72) * 10).rounded() / 10
            for case let line as MLNPolylineFeature in model.ground { line.attributes["_detail"] = detail }
            let showEquipment = settings.cameraMode == .threeD && settings.overlays.poi && settings.visiblePOICategories.contains(.attractions) && pixels >= 45
                && equipmentCount < (MapDetailPolicy.constrained ? 12 : 32)
            if showEquipment { equipmentCount += 1 }
            shapes += model.ground + (showEquipment ? model.equipment : [])
            keys.append("\(id):\(detail):\(showEquipment)")
        }
        let key = keys.joined(separator: "|")
        guard key != contentKey else { return }
        contentKey = key
        output.shape = MLNShapeCollectionFeature(shapes: shapes)
    }

    private static func fillKey(_ sport: MapSportKind, _ tone: MapSportCourt.Tone) -> String { "\(sport.rawValue)-\(tone.rawValue)" }

    private func applyPalette(surface: MLNFillStyleLayer?, lines: MLNLineStyleLayer?, equipment: MLNStyleLayer?, dark: Bool) {
        guard appliedDark != dark else { return }
        appliedDark = dark
        func css(_ hex: UInt32) -> String { String(format: "#%06X", hex) }
        var fills: [Any] = ["match", ["get", "_fill"]]
        for sport in MapSportKind.allCases {
            for tone in MapSportCourt.Tone.allCases {
                fills += [Self.fillKey(sport, tone), css(sport.surfaceHex(tone, dark: dark))]
            }
        }
        fills.append(css(MapSportKind.other.surfaceHex(.field, dark: dark)))
        surface?.fillColor = NSExpression(mglJSONObject: fills)
        lines?.lineColor = NSExpression(forConstantValue: UIColor(naviHex: dark ? 0xC3CEC6 : 0xFFFFFF))
        (equipment as? MLNFillExtrusionStyleLayer)?.fillExtrusionColor = NSExpression(mglJSONObject: ["match", ["get", "_material"],
            "steel", css(dark ? 0x59646B : 0x7B868C), "net", css(dark ? 0x7F8A8E : 0xC9D0D1),
            "hoop", css(dark ? 0xA85B36 : 0xDB6B35), "flag", css(dark ? 0xA8923F : 0xE8C33C),
            css(dark ? 0xAEB8BA : 0xF6F8F6)])
    }

    private struct PitchFrame {
        let origin: CLLocationCoordinate2D
        let scale: Double
        let ring: [SIMD2<Double>]
        let axis: SIMD2<Double>
        let normal: SIMD2<Double>
        let low: SIMD2<Double>
        let high: SIMD2<Double>
        let identity: String

        init?(polygon: MLNPolygon) {
            guard polygon.interiorPolygons?.isEmpty != false,
                  polygon.pointCount >= 4, polygon.pointCount <= 32 else { return nil }
            let coordinates = (0..<Int(polygon.pointCount)).map { polygon.coordinates[$0] }
            guard coordinates.allSatisfy({ CLLocationCoordinate2DIsValid($0) }) else { return nil }
            let origin = coordinates[0]
            let scale = cos(origin.latitude * .pi / 180)
            guard scale > 0.1 else { return nil }
            let ring = coordinates.map {
                SIMD2(($0.longitude - origin.longitude) * 111_320 * scale, ($0.latitude - origin.latitude) * 111_320)
            }
            // Clipped tile fragments cannot establish the full dimensions of a court.
            for coordinate in coordinates {
                let x = (coordinate.longitude + 180) / 360 * 32_768
                let latitude = coordinate.latitude * .pi / 180
                let y = (1 - log(tan(latitude) + 1 / cos(latitude)) / .pi) / 2 * 32_768
                if abs(x - x.rounded()) < 0.0005 || abs(y - y.rounded()) < 0.0005 { return nil }
            }
            var best: (area: Double, axis: SIMD2<Double>, low: SIMD2<Double>, high: SIMD2<Double>)?
            for index in 1..<ring.count {
                let delta = ring[index] - ring[index - 1]
                guard simd_length(delta) > 1 else { continue }
                let axis = simd_normalize(delta)
                let normal = SIMD2(-axis.y, axis.x)
                let projected = ring.map { SIMD2(simd_dot($0, axis), simd_dot($0, normal)) }
                let low = projected.reduce(SIMD2(repeating: Double.infinity), simd_min)
                let high = projected.reduce(SIMD2(repeating: -Double.infinity), simd_max)
                let size = high - low
                let area = size.x * size.y
                if best == nil || area < best!.area { best = (area, axis, low, high) }
            }
            guard var best else { return nil }
            if best.high.x - best.low.x < best.high.y - best.low.y {
                let old = best
                best.axis = SIMD2(-old.axis.y, old.axis.x)
                best.low = SIMD2(old.low.y, -old.high.x)
                best.high = SIMD2(old.high.y, -old.low.x)
            }
            let size = best.high - best.low
            let area = abs(zip(ring, ring.dropFirst() + [ring[0]]).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
            guard size.x >= 10, size.x <= 130, size.y >= 5, size.y <= 90,
                  size.x / size.y <= 3, area / best.area >= 0.94 else { return nil }
            self.origin = origin
            self.scale = scale
            self.ring = ring
            self.axis = best.axis
            self.normal = SIMD2(-best.axis.y, best.axis.x)
            self.low = best.low
            self.high = best.high
            self.identity = coordinates.map { "\($0.latitude):\($0.longitude)" }.sorted().joined(separator: ";")
        }

        func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
            let point = SIMD2((coordinate.longitude - origin.longitude) * 111_320 * scale,
                              (coordinate.latitude - origin.latitude) * 111_320)
            var inside = false
            for index in ring.indices {
                let a = ring[index], b = ring[(index + 1) % ring.count]
                if (a.y > point.y) != (b.y > point.y),
                   point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            }
            return inside
        }

        /// Metry od środka prostokąta: x wzdłuż dłuższego boku.
        func coordinate(_ point: SIMD2<Double>) -> CLLocationCoordinate2D {
            let local = (low + high) / 2 + point
            let meters = axis * local.x + normal * local.y
            return CLLocationCoordinate2D(latitude: origin.latitude + meters.y / 111_320,
                                          longitude: origin.longitude + meters.x / (111_320 * scale))
        }
    }
}
#endif
