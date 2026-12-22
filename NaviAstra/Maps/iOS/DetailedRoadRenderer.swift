#if os(iOS)
import Foundation
import MapLibre
import OSLog
import UIKit

@MainActor
final class DetailedRoadRenderer {
    private enum Group: String, CaseIterable { case surface, lanes, arrows }
    private let prefix = "naviastra-detailed-roads"
    private let provider: any DetailedRoadDataProvider
    private var layerIDs: [String] = []
    private var query: DetailedRoadQuery?
    private var task: Task<Void, Never>?
    private var isFetching = false
    private var retryAfter = Date.distantPast
    private var refreshedAt = Date.distantPast
    private var nextFetchAt = Date.distantPast
    private var generation = 0
    private var dark: Bool?
    private var requestedDark = false
    private var renderingEnabled = false
    private var features: [Group: [MLNShape & MLNFeature]] = [:]
    private var spriteNames: Set<String> = []
    private let logger = Logger(subsystem: "NaviAstra", category: "DetailedRoads")

    init(provider: (any DetailedRoadDataProvider)? = nil) {
        self.provider = provider ?? DetailedRoadProviderFactory.make()
    }
    func stop() {
        generation &+= 1
        task?.cancel()
        task = nil
        isFetching = false
    }
    func didLoadStyle(on map: MLNMapView) {
        stop()
        layerIDs = []
        // Sprite identities belong to retained features, even after replacing the style.
        dark = nil
        configure(on: map)
        applyAppearance(dark: requestedDark, on: map)
        publish(on: map)
        updateVisibility(on: map)
    }
    func update(on map: MLNMapView, dark: Bool, enabled: Bool) {
        requestedDark = dark
        let visibilityChanged = renderingEnabled != enabled
        renderingEnabled = enabled
        guard enabled else {
            if visibilityChanged { stop(); updateVisibility(on: map) }
            return
        }
        configure(on: map)
        if visibilityChanged { updateVisibility(on: map) }
        applyAppearance(dark: dark, on: map)
        // Native MVT scheduling and caching belong to MapLibre, never to an Overpass viewport loop.
        if case .vectorTiles = provider.sourceConfiguration { return }
        let bounds = detailBounds(on: map)
        guard let requested = DetailedRoadQuery.visible(south: bounds.sw.latitude, west: bounds.sw.longitude,
            north: bounds.ne.latitude, east: bounds.ne.longitude, zoom: map.zoomLevel) else {
            if query != nil { stop(); query = nil; features = [:]; publish(on: map) }
            return
        }
        if let query, query.contains(south: bounds.sw.latitude, west: bounds.sw.longitude,
                                     north: bounds.ne.latitude, east: bounds.ne.longitude),
           task != nil || Date().timeIntervalSince(refreshedAt) < 24 * 60 * 60 || retryAfter > .now {
            if task == nil, retryAfter > .now { scheduleRetry(on: map) }
            return
        }
        let changed = query?.id != requested.id
        guard changed || (task == nil && retryAfter <= .now) else { return }
        // Finish the bounded request already in progress. A moving navigation
        // camera used to cancel it repeatedly before any roads reached L1.
        // The completion immediately schedules the newest visible area.
        guard !isFetching else { return }
        stop()
        query = requested
        refreshedAt = .distantPast
        let token = generation
        isFetching = true
        task = Task { [weak self, weak map] in
            do {
                guard let self, let map, self.generation == token else { return }
                if case .roads(let cached) = await self.provider.cachedData(in: requested) {
                    try await self.render(cached, query: requested, token: token, on: map)
                    if cached.isFresh {
                        self.refreshedAt = cached.fetchedAt; self.retryAfter = .distantPast
                        self.finishFetch(token: token, on: map); return
                    }
                }
                try await Task.sleep(for: .milliseconds(350))
                guard self.retryAfter <= .now else {
                    self.isFetching = false; self.scheduleRetry(on: map); return
                }
                let delay = max(0, self.nextFetchAt.timeIntervalSinceNow)
                if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
                try Task.checkCancellation()
                self.nextFetchAt = Date().addingTimeInterval(10)
                if case .roads(let snapshot) = try await self.provider.data(in: requested) {
                    try await self.render(snapshot, query: requested, token: token, on: map)
                    self.refreshedAt = snapshot.fetchedAt
                }
                guard self.generation == token else { return }
                self.retryAfter = .distantPast
                self.finishFetch(token: token, on: map)
            } catch {
                guard !Task.isCancelled, let self, self.generation == token else { return }
                self.retryAfter = Date().addingTimeInterval(60); self.refreshedAt = .distantPast
                self.task = nil; self.isFetching = false
                self.logger.debug("Detailed roads unavailable; retaining cached geometry: \(error.localizedDescription, privacy: .private)")
                self.scheduleRetry(on: map)
            }
        }
    }
    private func finishFetch(token: Int, on map: MLNMapView) {
        guard generation == token else { return }
        task = nil; isFetching = false
        if renderingEnabled { update(on: map, dark: requestedDark, enabled: true) }
    }

    private func detailBounds(on map: MLNMapView) -> MLNCoordinateBounds {
        let bounds = map.visibleCoordinateBounds
        let cosine = max(0.17, cos(map.centerCoordinate.latitude * .pi / 180))
        let height = (bounds.ne.latitude - bounds.sw.latitude) * 111_320
        let width = (bounds.ne.longitude - bounds.sw.longitude) * 111_320 * cosine
        guard height > 5_000 || width > 5_000 else { return bounds }
        // The far edge of a pitched camera can span many kilometres even when
        // nearby asphalt is large on screen. Keep the bounded, useful foreground
        // instead of turning off all detail because the horizon exceeds its limit.
        let latitudeRadius = 1_500.0 / 111_320
        let longitudeRadius = latitudeRadius / cosine
        let center = map.centerCoordinate
        return MLNCoordinateBounds(sw: CLLocationCoordinate2D(
            latitude: max(bounds.sw.latitude, center.latitude - latitudeRadius),
            longitude: max(bounds.sw.longitude, center.longitude - longitudeRadius)),
            ne: CLLocationCoordinate2D(
                latitude: min(bounds.ne.latitude, center.latitude + latitudeRadius),
                longitude: min(bounds.ne.longitude, center.longitude + longitudeRadius)))
    }
    private func scheduleRetry(on map: MLNMapView?) {
        guard let map else { return }
        let delay = max(1, retryAfter.timeIntervalSinceNow)
        task = Task { [weak self, weak map] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled, let self, let map else { return }
            self.task = nil
            self.update(on: map, dark: self.requestedDark, enabled: true)
        }
    }
    private func shapeID(_ group: Group) -> String { prefix + "-" + group.rawValue + "-source" }
    private func updateVisibility(on map: MLNMapView) {
        for id in layerIDs {
            if let layer = map.style?.layer(withIdentifier: id), layer.isVisible != renderingEnabled {
                layer.isVisible = renderingEnabled
            }
        }
    }
    private func collection(_ group: Group) -> MLNShapeCollectionFeature? {
        guard let shapes = features[group], !shapes.isEmpty else { return nil }
        return MLNShapeCollectionFeature(shapes: shapes)
    }
    private func publish(on map: MLNMapView) {
        guard case .shapes = provider.sourceConfiguration else { return }
        for group in Group.allCases {
            (map.style?.source(withIdentifier: shapeID(group)) as? MLNShapeSource)?.shape = collection(group)
        }
    }
    private func render(_ snapshot: DetailedRoadSnapshot, query: DetailedRoadQuery, token: Int, on map: MLNMapView) async throws {
        let graphics = try await DetailedRoadGeometryCache.shared.graphics(for: snapshot, in: query)
        try Task.checkCancellation()
        guard generation == token else { return }
        var nextFeatures: [Group: [MLNShape & MLNFeature]] = [:]
        var usedSprites: Set<String> = []
        for (index, graphic) in graphics.enumerated() {
            if index.isMultiple(of: 128) {
                await Task.yield(); try Task.checkCancellation()
                guard generation == token else { return }
            }
            var points = graphic.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            let turnType = graphic.turnTypes.joined(separator: ";")
            let attributes: [String: Any] = [
                "kind": graphic.kind.rawValue, "level": graphic.level, "roadClass": graphic.roadClass,
                "renderLevel": graphic.renderLevel.rawValue, "bridge": graphic.bridge, "covered": graphic.covered,
                "confidence": graphic.confidence.rawValue, "directionality": graphic.directionality.rawValue,
                "laneType": graphic.laneType, "direction": graphic.direction.rawValue,
                "turnType": turnType, "bearing": graphic.bearing, "arrowScale": graphic.arrowScale,
                "paintOpacity": graphic.opacity
            ]
            if graphic.kind == .arrow {
                let point = MLNPointFeature(); point.coordinate = points[0]; point.attributes = attributes
                nextFeatures[.arrows, default: []].append(point)
                usedSprites.insert(prefix + "-arrow-" + turnType)
            } else if graphic.polygon {
                let holes = graphic.interiorRings.map { ring -> MLNPolygon in
                    var coordinates = ring.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                    return MLNPolygon(coordinates: &coordinates, count: UInt(coordinates.count))
                }
                let polygon = MLNPolygonFeature(coordinates: &points, count: UInt(points.count), interiorPolygons: holes)
                polygon.attributes = attributes; nextFeatures[.surface, default: []].append(polygon)
            } else {
                let line = MLNPolylineFeature(coordinates: &points, count: UInt(points.count))
                line.attributes = attributes; nextFeatures[.lanes, default: []].append(line)
            }
        }
        features = nextFeatures
        configure(on: map)
        if let style = map.style {
            for name in usedSprites where style.image(forName: name) == nil {
                if let image = image(for: name) { style.setImage(image, forName: name) }
            }
            for name in spriteNames.subtracting(usedSprites) { style.removeImage(forName: name) }
            spriteNames = usedSprites
        }
        applyAppearance(dark: requestedDark, on: map)
        publish(on: map)
    }

    private func configure(on map: MLNMapView) {
        // All detailed road layers and data start at zoom 16. The initial
        // browsing map can render without creating 162 invisible layers.
        guard map.zoomLevel >= 16, let style = map.style else { return }
        let sourceIdentifier: String
        var sources: [Group: MLNSource] = [:]
        var sourceLayers: [Group: String] = [:]
        switch provider.sourceConfiguration {
        case .shapes:
            sourceIdentifier = shapeID(.surface)
            if style.source(withIdentifier: sourceIdentifier) == nil {
                for group in Group.allCases {
                    let source = MLNShapeSource(identifier: shapeID(group), shape: collection(group), options: [
                        .maximumZoomLevel: 19, .buffer: 64, .simplificationTolerance: 0.1
                    ])
                    style.addSource(source); sources[group] = source
                }
            }
        case .vectorTiles(let configuration):
            sourceIdentifier = prefix + "-tiles-source"
            if style.source(withIdentifier: sourceIdentifier) == nil {
                let source = MLNVectorTileSource(identifier: sourceIdentifier, configurationURL: configuration.tileJSONURL)
                style.addSource(source)
                for group in Group.allCases { sources[group] = source }
                sourceLayers = [.surface: configuration.surfaceLayer, .lanes: configuration.laneLayer, .arrows: configuration.arrowLayer]
            }
        }
        guard !sources.isEmpty else {
            if layerIDs.isEmpty { layerIDs = style.layers.map(\.identifier).filter { $0.hasPrefix(prefix) } }
            keepBelowOverlays(in: style)
            return
        }
        let existingLayers = style.layers
        let anchorIndex = existingLayers.lastIndex {
            ($0 is MLNLineStyleLayer || $0 is MLNFillStyleLayer)
                && ($0 as? MLNVectorStyleLayer)?.sourceLayerIdentifier == "transportation"
        }
        let firstBridge = existingLayers.firstIndex {
            $0 is MLNLineStyleLayer && $0.identifier.lowercased().contains("bridge")
                && ($0 as? MLNVectorStyleLayer)?.sourceLayerIdentifier == "transportation"
        }
        // Insertions below the same existing layer maintain insertion order.
        // Compute both ceilings before the batch, avoiding 162 native layer-list copies.
        let firstOverlay = existingLayers.firstIndex(where: isOverlay) ?? existingLayers.count
        let upperIndex = min(anchorIndex.map { $0 + 1 } ?? existingLayers.count, firstOverlay)
        let lowerIndex = firstBridge.map { min($0, firstOverlay) } ?? upperIndex
        let lowerCeiling = existingLayers.indices.contains(lowerIndex) ? existingLayers[lowerIndex] : nil
        let upperCeiling = existingLayers.indices.contains(upperIndex) ? existingLayers[upperIndex] : nil
        layerIDs = []
        for level in -3...5 {
          for bridge in [false, true] {
            for kind in [DetailedRoadGraphic.Kind.casing, .surface, .junction, .gore, .edge, .separator, .center, .sharedBoundary, .arrow] {
                let id = "\(prefix)-\(level)-\(bridge ? "bridge" : "ground")-\(kind.rawValue)"
                let group: Group = kind == .arrow ? .arrows : ([.casing, .surface, .junction, .gore].contains(kind) ? .surface : .lanes)
                guard let source = sources[group] else { continue }
                let layer: MLNVectorStyleLayer
                if group == .surface {
                    let fill = MLNFillStyleLayer(identifier: id, source: source)
                    fill.fillAntialiased = NSExpression(forConstantValue: true)
                    // Keep coplanar asphalt out of the opaque/depth-writing pass.
                    // At high pitch its triangles must never cut into route lines
                    // or label glyphs, even where their geometry shares the ground.
                    fill.fillOpacity = fade(start: 16, finish: 17,
                        maximum: kind == .junction ? 0.035 : (kind == .gore ? 0.32 : 0.995)); layer = fill
                } else if group == .arrows {
                    let symbol = MLNSymbolStyleLayer(identifier: id, source: source)
                    symbol.iconImageName = NSExpression(mglJSONObject: ["concat", prefix + "-arrow-", ["get", "turnType"]])
                    symbol.iconRotation = NSExpression(forKeyPath: "bearing")
                    symbol.iconRotationAlignment = NSExpression(forConstantValue: "map")
                    symbol.iconPitchAlignment = NSExpression(forConstantValue: "map")
                    symbol.iconScale = NSExpression(mglJSONObject: ["interpolate", ["exponential", 2], ["zoom"],
                        17.3, ["*", 0.4125, ["get", "arrowScale"]], 18.2, ["*", 0.75, ["get", "arrowScale"]],
                        20, ["*", 2.55, ["get", "arrowScale"]]])
                    symbol.iconOpacity = fade(start: 17.3, finish: 18.2, maximum: 0.9)
                    symbol.iconAllowsOverlap = NSExpression(forConstantValue: false)
                    layer = symbol
                } else {
                    let line = MLNLineStyleLayer(identifier: id, source: source)
                    line.lineCap = NSExpression(forConstantValue: "round"); line.lineJoin = NSExpression(forConstantValue: "round")
                    line.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 16, 0.35, 18, 0.95, 20, 1.5])
                    // coalesce preserves the existing contract for prepared vector tiles.
                    line.lineOpacity = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"],
                        16.8, 0, 18, ["*", kind == .edge ? 0.65 : 0.88,
                            ["coalesce", ["get", "paintOpacity"], 1]]])
                    if kind != .edge { line.lineDashPattern = NSExpression(forConstantValue: kind == .separator ? [5, 7] : [7, 5]) }
                    layer = line
                }
                layer.sourceLayerIdentifier = sourceLayers[group]
                layer.minimumZoomLevel = 16
                layer.isVisible = renderingEnabled
                let confidences = kind == .arrow ? ["exact"] : (group == .surface ? ["exact", "derived", "estimated"] : ["exact", "derived"])
                let attributes = NSPredicate(format: "kind == %@ AND level == %d AND confidence IN %@ AND renderLevel != %@",
                                             kind.rawValue, level, confidences, "underground")
                let elevation = NSPredicate(format: bridge ? "bridge == YES" : "bridge != YES")
                layer.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [attributes, elevation])
                if let ceiling = level <= 0 ? lowerCeiling : upperCeiling {
                    style.insertLayer(layer, below: ceiling)
                } else {
                    style.addLayer(layer)
                }
                layerIDs.append(id)
            }
          }
        }
        dark = nil
    }

    /// Road levels order the pavement, never the navigation or names above it.
    /// A style without a transportation anchor must also keep this upper bound.
    private func isOverlay(_ layer: MLNStyleLayer) -> Bool {
        guard !layer.identifier.hasPrefix(prefix) else { return false }
        return layer is MLNSymbolStyleLayer || layer is MLNFillExtrusionStyleLayer || layer is MLNCustomStyleLayer
            || ["naviastra-active-route-", "naviastra-completed-route-", "naviastra-alternative-route-",
                "naviastra-route-traffic-", "naviastra-incident-", "com.mapbox.annotations", "org.maplibre.annotations"]
                .contains { layer.identifier.hasPrefix($0) }
    }

    private func keepBelowOverlays(in style: MLNStyle) {
        let layers = style.layers
        guard let boundaryIndex = layers.firstIndex(where: isOverlay) else { return }
        let boundary = layers[boundaryIndex]
        // Repair only layers that crossed the boundary after another renderer
        // inserted an overlay. Retain ground/bridge ordering for everything else.
        for layer in layers.dropFirst(boundaryIndex + 1) where layer.identifier.hasPrefix(prefix) {
            style.removeLayer(layer)
            style.insertLayer(layer, below: boundary)
        }
    }
    private func fade(start: Double, finish: Double, maximum: Double) -> NSExpression {
        NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], start, 0, finish, maximum])
    }
    private func applyAppearance(dark: Bool, on map: MLNMapView) {
        guard self.dark != dark, let style = map.style else { return }
        self.dark = dark
        for id in layerIDs {
            if let fill = style.layer(withIdentifier: id) as? MLNFillStyleLayer {
                let casing = id.hasSuffix("-casing")
                let marking = id.hasSuffix("-junction") || id.hasSuffix("-gore")
                fill.fillColor = NSExpression(forConstantValue: UIColor(naviHex:
                    marking ? (dark ? 0xB8C6CB : 0xFFFFFF)
                        : (casing ? (dark ? NaviAstraColorPalette.mapAsphaltOutlineNight : NaviAstraColorPalette.mapAsphaltOutlineDay)
                                  : (dark ? NaviAstraColorPalette.mapAsphaltNight : NaviAstraColorPalette.mapAsphaltDay))))
            } else if let line = style.layer(withIdentifier: id) as? MLNLineStyleLayer {
                line.lineColor = NSExpression(forConstantValue: UIColor(naviHex: dark ? 0xB8C6CB : 0xFFFFFF))
            }
        }
        for name in spriteNames { if let image = image(for: name) { style.setImage(image, forName: name) } }
    }

    /// Also supplies native MVT sprites through the map's missing-image delegate.
    func image(for name: String) -> UIImage? {
        let imagePrefix = prefix + "-arrow-"
        guard name.hasPrefix(imagePrefix) else { return nil }
        let turns = String(name.dropFirst(imagePrefix.count)).components(separatedBy: ";")
        guard let paths = DetailedRoadArrowGeometry.paths(for: turns) else { return nil }
        spriteNames.insert(name)
        return UIGraphicsImageRenderer(size: CGSize(width: DetailedRoadArrowGeometry.width, height: DetailedRoadArrowGeometry.height)).image { context in
            let cg = context.cgContext
            cg.setStrokeColor(UIColor(naviHex: requestedDark ? 0xB8C6CB : 0xFFFFFF).cgColor)
            cg.setLineWidth(1.6); cg.setLineCap(.round); cg.setLineJoin(.round)
            for path in paths {
                guard let first = path.first else { continue }
                cg.move(to: CGPoint(x: first.x, y: first.y))
                for point in path.dropFirst() { cg.addLine(to: CGPoint(x: point.x, y: point.y)) }
            }
            cg.strokePath()
        }
    }
}
#endif
