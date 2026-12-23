#if os(iOS)
import Foundation
import MapLibre
import QuartzCore
import UIKit

struct TransitStopLayerRenderContext: Equatable {
    let selectedStopID: String?
    let activeStopID: String?
    let alightingStopID: String?
    let transportMode: TransportMode
    let isPlanningCarRoute: Bool
    let isNavigating: Bool
    let isTransitRoutePreview: Bool
    let routeStopIDs: Set<String>
    var userCoordinate: Coordinate?
    var routeEndpointCoordinates: [Coordinate]
    let dark: Bool
}

@MainActor
final class TransitStopLayerRenderer {
    /// Widok zaokrąglony do kroków, w których wybór przystanków może się zmienić. Drobny ruch
    /// mapy lub pozycji daje ten sam klucz, więc nie przelicza przystanków ani źródła.
    private struct Snapshot: Equatable {
        let context: TransitStopLayerRenderContext
        let center: Coordinate
        let zoom: Double
        let radius: Double
        let voiceOver: Bool

        init(context: TransitStopLayerRenderContext, center: Coordinate, zoom: Double, radius: Double, voiceOver: Bool) {
            var context = context
            context.userCoordinate = context.userCoordinate.map { Self.snapped($0, meters: 25) }
            context.routeEndpointCoordinates = context.routeEndpointCoordinates.map { Self.snapped($0, meters: 25) }
            self.context = context
            // Progi widoczności (11, 13, 14,5, 16 i 17) są wielokrotnościami 0,25.
            self.zoom = (zoom * 4).rounded(.down) / 4
            let step = 1.3
            self.radius = pow(step, (log(max(100, radius)) / log(step)).rounded(.up))
            self.center = Self.snapped(center, meters: self.radius / 6)
            self.voiceOver = voiceOver
        }

        static func snapped(_ coordinate: Coordinate, meters: Double) -> Coordinate {
            let latitudeStep = meters / 111_320
            let latitude = (coordinate.latitude / latitudeStep).rounded() * latitudeStep
            let longitudeStep = latitudeStep / max(0.05, cos(latitude * .pi / 180))
            return Coordinate(latitude: latitude,
                              longitude: (coordinate.longitude / longitudeStep).rounded() * longitudeStep)
        }
    }

    private struct StopSymbol: Equatable {
        let id: String
        let coordinate: Coordinate
        let name: String
        let sprite: String
        let opacity: Double
        let rank: Int
    }

    private var pins: [String: MLNPointAnnotation] = [:]
    private var stopsByID: [String: TransitStop] = [:]
    private var markerPresentations: [String: TransitStopMapPresentation] = [:]
    private var lastSnapshot: Snapshot?
    private var lastStops: [TransitStop] = []
    private var shownSymbols: [StopSymbol] = []
    private var spriteNames: Set<String> = []
    private var dark: Bool { lastSnapshot?.context.dark ?? false }
    static let layerPrefix = "naviastra-transit-"
    private let sourceID = layerPrefix + "stops-source"
    private let stopsID = layerPrefix + "stops"
    private let clustersID = layerPrefix + "clusters"
    private let clusterCountID = layerPrefix + "cluster-count"

    var annotations: [MLNPointAnnotation] { Array(pins.values) }

    func update(on map: MLNMapView, stops: [TransitStop], context: TransitStopLayerRenderContext) {
        let mapCenter = Coordinate(latitude: map.centerCoordinate.latitude, longitude: map.centerCoordinate.longitude)
        let snapshot = Snapshot(context: context, center: mapCenter, zoom: map.zoomLevel,
                                radius: visibleRadius(on: map, center: mapCenter),
                                voiceOver: UIAccessibility.isVoiceOverRunning)
        guard lastSnapshot != snapshot || lastStops != stops
                || map.style?.source(withIdentifier: sourceID) == nil else { return }
        let themeChanged = lastSnapshot?.context.dark != snapshot.context.dark
        lastSnapshot = snapshot
        lastStops = stops

        let context = snapshot.context, center = snapshot.center, zoom = snapshot.zoom
        // Zapas pokrywa przesunięcie środka w granicach jednego kroku.
        let reach = snapshot.radius * 1.15, countedRadius = snapshot.radius / 1.15
        let visibleStopCount = stops.reduce(into: 0) { count, stop in
            if center.distance(to: stop.coordinate) <= countedRadius { count += 1 }
        }
        let visibility = TransitStopMapVisibilityPolicy(zoom: zoom,
                                                        transportMode: context.transportMode,
                                                        isPlanningCarRoute: context.isPlanningCarRoute,
                                                        isNavigating: context.isNavigating,
                                                        isTransitRoutePreview: context.isTransitRoutePreview,
                                                        visibleStopCount: visibleStopCount,
                                                        visibleRadius: reach,
                                                        mapCenter: center,
                                                        userCoordinate: context.userCoordinate,
                                                        routeEndpointCoordinates: context.routeEndpointCoordinates,
                                                        routeStopIDs: context.routeStopIDs)
        var decisions: [String: TransitStopMapVisibilityDecision] = [:]
        let candidates = stops.filter { stop in
            guard decisions[stop.id] == nil,
                  let decision = visibility.decision(for: stop, selectedStopID: context.selectedStopID,
                                                     activeStopID: context.activeStopID,
                                                     alightingStopID: context.alightingStopID) else { return false }
            decisions[stop.id] = decision
            return true
        }
        let visibleStops = TransitStop.mapGroups(from: candidates).compactMap { group -> VisibleStop? in
            let highlighted = [context.alightingStopID, context.activeStopID, context.selectedStopID].lazy
                .compactMap { id in id.flatMap { id in group.first { $0.id == id } } }.first
            guard let representative = highlighted
                    ?? group.min(by: { center.distance(to: $0.coordinate) < center.distance(to: $1.coordinate) }) else {
                return nil
            }
            let stop = representative.mapGroup(members: group)
            let memberDecisions = group.compactMap { decisions[$0.id] }
            return VisibleStop(stop: stop, distance: center.distance(to: stop.coordinate),
                               presentation: presentation(of: stop, zoom: zoom, context: context,
                                                          onRoute: memberDecisions.contains(where: \.isOnRoute),
                                                          opacity: memberDecisions.map(\.opacity).max() ?? 1))
        }.sorted { ($0.distance, $0.stop.id) < ($1.distance, $1.stop.id) }.prefix(500)
        stopsByID = Dictionary(visibleStops.map { ($0.stop.id, $0.stop) }, uniquingKeysWith: { first, _ in first })

        // Ważne przystanki trasy i wszystkie przy VoiceOver są osobnymi, dostępnymi widokami.
        let pinned = visibleStops.filter { snapshot.voiceOver || $0.presentation.isHighlighted }
        let pinnedIDs = Set(pinned.map(\.stop.id))
        let removedIDs = pins.keys.filter { !pinnedIDs.contains($0) }
        let removedPins = removedIDs.compactMap { pins.removeValue(forKey: $0) }
        removedIDs.forEach { markerPresentations.removeValue(forKey: $0) }
        if !removedPins.isEmpty { map.removeAnnotations(removedPins) }
        var addedPins: [MLNPointAnnotation] = []
        for item in pinned {
            let stop = item.stop
            let pin = pins[stop.id] ?? {
                let pin = MLNPointAnnotation()
                pins[stop.id] = pin
                addedPins.append(pin)
                return pin
            }()
            if pin.coordinate.latitude != stop.coordinate.latitude || pin.coordinate.longitude != stop.coordinate.longitude {
                pin.coordinate = stop.coordinate.cl
            }
            if pin.title != stop.name { pin.title = stop.name }
            let subtitle = stop.lines.prefix(5).joined(separator: " · ")
            if pin.subtitle != subtitle { pin.subtitle = subtitle }
            let changed = markerPresentations.updateValue(item.presentation, forKey: stop.id) != item.presentation
            if changed || themeChanged, let marker = map.view(for: pin) as? TransitStopAnnotationView {
                marker.show(item.presentation, stop: stop, dark: dark)
            }
        }
        if !addedPins.isEmpty { map.addAnnotations(addedPins) }

        guard let style = map.style else { return }
        updateLayers(in: style, symbols: visibleStops.filter { !pinnedIDs.contains($0.stop.id) }.map { item in
            StopSymbol(id: item.stop.id, coordinate: item.stop.coordinate, name: item.presentation.name ?? "",
                       sprite: spriteName(for: item.presentation, in: style), opacity: item.presentation.opacity,
                       rank: -Int(item.presentation.markerSize))
        }, themeChanged: themeChanged)
    }

    private struct VisibleStop {
        let stop: TransitStop
        let distance: Double
        let presentation: TransitStopMapPresentation
    }

    private func presentation(of stop: TransitStop, zoom: Double, context: TransitStopLayerRenderContext,
                              onRoute: Bool, opacity: Double) -> TransitStopMapPresentation {
        let members = Set(stop.detailStopIDs)
        func isMember(_ id: String?) -> Bool { id.map(members.contains) ?? false }
        return stop.mapPresentation(zoom: zoom, selected: isMember(context.selectedStopID),
                                    active: isMember(context.activeStopID),
                                    alighting: isMember(context.alightingStopID), onRoute: onRoute, opacity: opacity)
    }

    /// Returns true when a layer handled the tap, including expansion of a cluster.
    func handleTap(at point: CGPoint, on map: MLNMapView,
                   onExpandCluster: () -> Void, onSelect: (TransitStop) -> Void) -> Bool {
        let rect = CGRect(origin: point, size: .zero).insetBy(dx: -18, dy: -18)
        let features = map.visibleFeatures(in: rect, styleLayerIdentifiers: [stopsID, clustersID])
        // Prefer an actual stop over a cluster whose icon merely overlaps the touch area.
        if let stop = features.compactMap({ feature -> TransitStop? in
            guard let id = feature.attributes["stopID"] as? String else { return nil }
            return stopsByID[id]
        }).min(by: { lhs, rhs in
            let a = map.convert(lhs.coordinate.cl, toPointTo: map)
            let b = map.convert(rhs.coordinate.cl, toPointTo: map)
            return hypot(a.x - point.x, a.y - point.y) < hypot(b.x - point.x, b.y - point.y)
        }) {
            onSelect(stop)
            return true
        }
        if let cluster = features.compactMap({ $0 as? MLNPointFeatureCluster }).first,
           let source = map.style?.source(withIdentifier: sourceID) as? MLNShapeSource {
            onExpandCluster()
            map.setCenter(cluster.coordinate, zoomLevel: min(18, source.zoomLevel(forExpanding: cluster) + 0.1), animated: true)
            return true
        }
        return false
    }

    private func spriteName(for presentation: TransitStopMapPresentation, in style: MLNStyle) -> String {
        let modes = presentation.modes.map(\.rawValue).joined(separator: "-")
        let name = "\(Self.layerPrefix)icon-\(modes)-\(Int(presentation.markerSize))-\(dark)"
        // Nowo wczytany styl nie ma obrazów, nawet gdy SDK zachowuje ten sam obiekt stylu.
        if style.image(forName: name) == nil {
            style.setImage(MapMarkerAppearance.stop(modes: presentation.modes, size: CGFloat(presentation.markerSize),
                                                    hex: PlacePOIMapMarkerKind.transit.colorHex(dark: dark), dark: dark),
                           forName: name)
        }
        return name
    }

    private func updateLayers(in style: MLNStyle, symbols: [StopSymbol], themeChanged: Bool) {
        let existing = style.source(withIdentifier: sourceID) as? MLNShapeSource
        let source = existing ?? MLNShapeSource(identifier: sourceID, shape: nil,
            options: [.clustered: true, .clusterRadius: 44, .maximumZoomLevelForClustering: 14])
        if existing == nil { style.addSource(source) }
        if existing == nil || shownSymbols != symbols {
            shownSymbols = symbols
            source.shape = MLNShapeCollectionFeature(shapes: symbols.map { symbol in
                let feature = MLNPointFeature()
                feature.coordinate = symbol.coordinate.cl
                feature.attributes = ["stopID": symbol.id, "name": symbol.name, "sprite": symbol.sprite,
                                      "opacity": symbol.opacity, "rank": symbol.rank]
                return feature
            })
        }
        let created = style.layer(withIdentifier: stopsID) == nil
        if created { addLayers(to: style, source: source) }
        if created || themeChanged { colorLayers(in: style) }
        // Obrazy żyją tylko tak długo, jak ich warianty występują w źródle.
        let used = Set(symbols.map(\.sprite))
        for name in spriteNames.subtracting(used) { style.removeImage(forName: name) }
        spriteNames = used
    }

    private func addLayers(to style: MLNStyle, source: MLNShapeSource) {
        let stops = MLNSymbolStyleLayer(identifier: stopsID, source: source)
        stops.predicate = NSPredicate(format: "cluster != YES")
        stops.iconImageName = NSExpression(forKeyPath: "sprite")
        stops.iconOpacity = NSExpression(forKeyPath: "opacity")
        stops.iconScale = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 13, 0.8, 16.5, 1])
        // Z daleka większy węzeł zastępuje zachodzące na niego słupki, z bliska widać każdy.
        stops.symbolSortKey = NSExpression(forKeyPath: "rank")
        stops.iconAllowsOverlap = NSExpression(mglJSONObject: ["step", ["zoom"], false, 16.5, true])
        stops.text = NSExpression(forKeyPath: "name")
        stops.textOpacity = NSExpression(forKeyPath: "opacity")
        // Ta sama czcionka co reszta mapy, zamiast domyślnej, której styl OpenFreeMap nie używa.
        stops.textFontNames = NSExpression(forConstantValue: ["Noto Sans Regular"])
        stops.textFontSize = NSExpression(forConstantValue: 12)
        stops.maximumTextWidth = NSExpression(forConstantValue: 9)
        stops.textOptional = NSExpression(forConstantValue: true)
        stops.textHaloWidth = NSExpression(forConstantValue: 1.5)
        stops.textOffset = NSExpression(forConstantValue: NSValue(cgVector: CGVector(dx: 0, dy: 1.6)))
        stops.textAnchor = NSExpression(forConstantValue: "top")
        style.addLayer(stops)
        let clusters = MLNCircleStyleLayer(identifier: clustersID, source: source)
        clusters.predicate = NSPredicate(format: "cluster == YES")
        clusters.circleRadius = NSExpression(mglJSONObject: ["step", ["get", "point_count"], 15, 10, 17, 50, 20])
        clusters.circleStrokeWidth = NSExpression(forConstantValue: MapMarkerAppearance.rim)
        style.addLayer(clusters)
        let count = MLNSymbolStyleLayer(identifier: clusterCountID, source: source)
        count.predicate = NSPredicate(format: "cluster == YES")
        count.text = NSExpression(mglJSONObject: ["to-string", ["get", "point_count"]])
        count.textFontNames = NSExpression(forConstantValue: ["Noto Sans Regular"])
        count.textFontSize = NSExpression(forConstantValue: 13)
        count.textAllowsOverlap = NSExpression(forConstantValue: true)
        style.addLayer(count)
    }

    /// Kolory wynikają z motywu mapy, który może różnić się od motywu telefonu.
    private func colorLayers(in style: MLNStyle) {
        let rim = UIColor(naviHex: PlacePOIMapPalette.backgroundHex(dark: dark))
        let transit = PlacePOIMapMarkerKind.transit.colorHex(dark: dark)
        if let stops = style.layer(withIdentifier: stopsID) as? MLNSymbolStyleLayer {
            stops.textColor = NSExpression(forConstantValue: UIColor(naviHex: dark
                ? NaviAstraColorPalette.mapLabelNight : NaviAstraColorPalette.mapLabelDay))
            stops.textHaloColor = NSExpression(forConstantValue: rim)
        }
        if let clusters = style.layer(withIdentifier: clustersID) as? MLNCircleStyleLayer {
            clusters.circleColor = NSExpression(forConstantValue: UIColor(naviHex: transit))
            clusters.circleStrokeColor = NSExpression(forConstantValue: rim)
        }
        (style.layer(withIdentifier: clusterCountID) as? MLNSymbolStyleLayer)?.textColor =
            NSExpression(forConstantValue: MapMarkerAppearance.contentColor(on: transit))
    }

    func stop(for annotation: MLNAnnotation) -> TransitStop? {
        guard let (stopID, _) = pins.first(where: { $0.value === annotation }) else { return nil }
        return stopsByID[stopID]
    }

    func annotationView(for annotation: MLNAnnotation, on map: MLNMapView) -> MLNAnnotationView? {
        guard let (stopID, _) = pins.first(where: { $0.value === annotation }) else { return nil }
        let marker = map.dequeueReusableAnnotationView(withIdentifier: TransitStopAnnotationView.reuseID)
            as? TransitStopAnnotationView ?? TransitStopAnnotationView(reuseIdentifier: TransitStopAnnotationView.reuseID)
        guard let stop = stopsByID[stopID] else { return marker }
        marker.show(markerPresentations[stopID] ?? stop.mapPresentation(
            zoom: map.zoomLevel, selected: false, active: false, alighting: false), stop: stop, dark: dark)
        return marker
    }

    func contains(_ annotation: MLNAnnotation) -> Bool {
        pins.values.contains { $0 === annotation }
    }

    private func visibleRadius(on map: MLNMapView, center: Coordinate) -> Double {
        let bounds = map.bounds
        let corners = [
            CGPoint(x: bounds.minX, y: bounds.minY),
            CGPoint(x: bounds.maxX, y: bounds.minY),
            CGPoint(x: bounds.minX, y: bounds.maxY),
            CGPoint(x: bounds.maxX, y: bounds.maxY)
        ]
        let radius = corners.map { point -> Double in
            let coordinate = map.convert(point, toCoordinateFrom: map)
            return center.distance(to: Coordinate(latitude: coordinate.latitude, longitude: coordinate.longitude))
        }.max() ?? 0
        return max(100, radius)
    }
}
#endif
