#if os(iOS)
import MapLibre
import UIKit

/// Visibility is separate from the native filter. Bare Boolean predicates are not filters.
enum MapPOIRouteFilter {
    case unrestricted, hidden, corridor(NSPredicate, MapPOICorridor)

    var predicate: NSPredicate? {
        if case .corridor(let predicate, _) = self { return predicate }
        return nil
    }

    var corridor: MapPOICorridor? {
        if case .corridor(_, let corridor) = self { return corridor }
        return nil
    }

    var allowsDisplay: Bool {
        if case .hidden = self { return false }
        return true
    }
}

/// Kwadraty wokół trasy. Punkty spoza nich nie mogą zabierać miejsca tym przy drodze.
struct MapPOICorridor {
    static let reach = 125.0
    let centers: [CLLocationCoordinate2D]

    static func margins(at center: CLLocationCoordinate2D) -> (latitude: Double, longitude: Double) {
        let latitude = reach / 111_320
        return (latitude, latitude / max(0.1, cos(center.latitude * .pi / 180)))
    }

    func contains(_ point: CLLocationCoordinate2D) -> Bool {
        guard let first = centers.first else { return false }
        let margin = Self.margins(at: first)
        return centers.contains {
            abs($0.latitude - point.latitude) <= margin.latitude && abs($0.longitude - point.longitude) <= margin.longitude
        }
    }
}

/// Cartographic importance, derived from provider rank or the documented category.
/// Planet's POI layers do not supply rank; no popularity is inferred from a brand/name.
enum POIVisualImportance: Int {
    case landmark, major, normal, minor

    /// Najwcześniejsze zbliżenie. W gęstej zabudowie punkt czeka dłużej, zob. `MapPOISpacing`.
    var minimumZoom: Double {
        switch self {
        case .landmark: 13
        case .major: 13.5
        case .normal: 14
        case .minor: 16
        }
    }

    static func resolve(category: String, rank: Int?) -> Self {
        if ["castle", "palace", "monument", "archaeological_site", "cathedral"].contains(category) {
            return .landmark
        }
        if ["attraction", "museum", "viewpoint"].contains(category), let rank, rank <= 3 { return .landmark }
        if ["mall", "hospital", "university", "stadium", "station", "bus_station", "airport", "aerodrome"].contains(category) {
            return .major
        }
        if ["supermarket", "hotel", "museum", "attraction", "restaurant", "theatre", "theater", "zoo", "theme_park", "aquarium", "fuel", "pharmacy"].contains(category) {
            return .normal
        }
        return .minor
    }
}

/// Jedna prezentacja punktów z kafli, z kolizjami. Punkty Planet zastępują pobliskie
/// duplikaty z OpenMapTiles, które są też zapasem przy braku Planet i bez internetu.
@MainActor
final class MapPOIVisualRenderer {
    static let pointsID = "naviastra-poi-visual-points"
    /// Klucz logotypu zapisany w punkcie, wspólny dla wyszukiwania sklepów i wyrażenia ikony.
    static let logoKey = "_logoKey"
    private static let sourceID = "naviastra-poi-visual-source"
    private static let selectionSourceID = "naviastra-poi-selection-source"
    private static let haloID = "naviastra-poi-selection-halo"
    private static let ringID = "naviastra-poi-selection-ring"
    private static let planetLayers = ["poi_shopping", "poi_food", "poi_tourism", "poi_culture",
        "poi_healthcare", "poi_accommodation", "poi_education", "poi_sport", "poi_public", "poi_station", "poi_transport"]
    private static let limit = 1_200
    private static let usedAttributes: Set = ["name", "name:pl", "brand", "operator", "class", "subclass", "osm_id"]
    private static let accessible = NSPredicate(format: "access == nil OR access != %@", "no")

    /// Punkt przygotowany raz dla danego obiektu z kafla. Nie zależy od motywu ani zbliżenia.
    private struct Entry {
        let point: MLNPointFeature
        let category: MapPOICategory
        let planet: Bool
        let sort: Int
        let name: String
        let duplicateKey: String
        /// Bez nazwy łączymy tylko punkty w tym samym miejscu, na przykład z sąsiednich kafli.
        let duplicateRadius: Double
        let minimumZoom: Double
        let identity: String
        let contentHash: Int
    }
    private struct TileKey: Hashable { let layer: String; let id: UInt64; let latitude, longitude: Double }

    /// `nil` w środku oznacza obiekt, którego nie pokazujemy; jego też nie trzeba czytać ponownie.
    private var prepared: [TileKey: Entry?] = [:]
    /// Miejsca z własną pinezką, na przykład wyniki wyszukiwania. Nie potrzebują drugiej ikony pod spodem.
    var pinnedPlaces: [(name: String, coordinate: CLLocationCoordinate2D)] = []
    private let observations = MapDetailObservations<Entry>()
    private var contentKey: Int?
    /// Progi z poprzedniego doboru. Równie ważny punkt, który już widać, ma pierwszeństwo przed nowym.
    private var thresholds: [String: Double] = [:]
    private var thresholdsAlongRoute = false
    private var selectionKey = ""
    private var appearanceDark: Bool?
    private var logoNames: [String: String] = [:]
    private var logoImages: [String: UIImage] = [:]

    // MARK: Obrazy

    private static let markers: [String: MapMarkerAppearance.Marker] = {
        let kinds = PlacePOIMapMarkerKind.allCases.map {
            MapMarkerAppearance.Marker(name: $0.rawValue, symbol: $0.symbolName,
                                       day: $0.colorHex(dark: false), night: $0.colorHex(dark: true))
        }
        let sport = PlacePOIMapMarkerKind.sport
        let sports = MapSportKind.allCases.map {
            MapMarkerAppearance.Marker(name: spriteName(for: $0), symbol: $0.symbol,
                                       day: sport.colorHex(dark: false), night: sport.colorHex(dark: true))
        }
        return Dictionary(uniqueKeysWithValues: (kinds + sports).map { ($0.name, $0) })
    }()

    private static func spriteName(for sport: MapSportKind) -> String { "sport-\(sport.rawValue)" }
    private static func suffix(dark: Bool) -> String { dark ? "-dark" : "-light" }
    private static let imagePrefix = "naviastra-poi-"

    static func image(for kind: PlacePOIMapMarkerKind, dark: Bool) -> UIImage {
        MapMarkerAppearance.badge(symbol: kind.symbolName, hex: kind.colorHex(dark: dark), dark: dark)
    }

    /// MapLibre pyta o obraz dopiero dla widocznego punktu. Raz narysowany służy wszystkim stylom.
    static func image(for name: String) -> UIImage? {
        guard name.hasPrefix(imagePrefix) else { return nil }
        let dark = name.hasSuffix(suffix(dark: true))
        guard let marker = markers[String(name.dropFirst(imagePrefix.count).dropLast(suffix(dark: dark).count))] else { return nil }
        return MapMarkerAppearance.badge(symbol: marker.symbol, hex: marker.hex(dark: dark), dark: dark)
    }

    // MARK: Warstwy

    func configure(in style: MLNStyle) {
        guard style.source(withIdentifier: Self.sourceID) == nil else { return }
        contentKey = nil
        thresholds = [:]
        selectionKey = ""
        appearanceDark = nil
        logoNames = [:]
        logoImages = [:]
        prepared.removeAll()
        observations.reset()
        if let planet = style.source(withIdentifier: MapTilerEnvironmentStyle.sourceID) {
            for name in Self.planetLayers {
                // Keep source tiles loaded for normalization, without visible probe markers.
                let probe = MLNCircleStyleLayer(identifier: "naviastra-poi-load-" + name, source: planet)
                probe.sourceLayerIdentifier = name
                probe.minimumZoomLevel = 13
                probe.circleRadius = NSExpression(forConstantValue: 1)
                // Constant false predicates are not valid standalone MapLibre filters.
                probe.circleOpacity = NSExpression(forConstantValue: 0)
                probe.circleStrokeOpacity = NSExpression(forConstantValue: 0)
                style.addLayer(probe)
            }
        }
        let source = MLNShapeSource(identifier: Self.sourceID, shape: nil, options: nil)
        style.addSource(source)
        let symbols = MLNSymbolStyleLayer(identifier: Self.pointsID, source: source)
        symbols.minimumZoomLevel = 12
        // Ważniejsze miejsca są większe, więc hierarchię widać bez czytania nazw.
        symbols.iconScale = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"],
            12, Self.byImportance(0.76, 0.70, 0.62, 0.58),
            17, Self.byImportance(0.98, 0.90, 0.82, 0.76),
            20, Self.byImportance(1.06, 0.98, 0.92, 0.88)])
        symbols.iconAllowsOverlap = NSExpression(forConstantValue: false)
        symbols.iconIgnoresPlacement = NSExpression(forConstantValue: false)
        symbols.text = NSExpression(forKeyPath: "_label")
        symbols.textFontNames = NSExpression(forConstantValue: ["Noto Sans Regular"])
        symbols.textFontSize = NSExpression(mglJSONObject: Self.byImportance(14, 13, 12, 12))
        symbols.maximumTextWidth = NSExpression(forConstantValue: 9)
        // Zajęte miejsce pod ikoną przenosi nazwę obok, zamiast od razu ją ukrywać.
        symbols.textVariableAnchor = NSExpression(forConstantValue: ["top", "left", "right"])
        symbols.textRadialOffset = NSExpression(forConstantValue: 1.4)
        symbols.textJustification = NSExpression(forConstantValue: "auto")
        symbols.textOptional = NSExpression(forConstantValue: true)
        symbols.textAllowsOverlap = NSExpression(forConstantValue: false)
        symbols.textHaloWidth = NSExpression(forConstantValue: 1.5)
        symbols.symbolSortKey = NSExpression(forKeyPath: "_sort")
        style.addLayer(symbols)
        let selection = MLNShapeSource(identifier: Self.selectionSourceID, shape: nil, options: nil)
        style.addSource(selection)
        for id in [Self.haloID, Self.ringID] {
            let circle = MLNCircleStyleLayer(identifier: id, source: selection)
            let halo = id == Self.haloID
            let extra = halo ? 7.0 : 0
            circle.circleRadius = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"],
                12, 14 + extra, 17, 18 + extra, 20, 20 + extra])
            circle.circleOpacity = NSExpression(forConstantValue: halo ? 0.22 : 0)
            circle.circleStrokeWidth = NSExpression(forConstantValue: halo ? 0 : 2.5)
            circle.circleBlur = NSExpression(forConstantValue: halo ? 0.5 : 0)
            style.insertLayer(circle, below: symbols)
        }
    }

    private static func byImportance(_ landmark: Double, _ major: Double, _ normal: Double, _ minor: Double) -> [Any] {
        ["match", ["get", "_importance"], POIVisualImportance.landmark.rawValue, landmark,
         POIVisualImportance.major.rawValue, major, POIVisualImportance.normal.rawValue, normal, minor]
    }

    /// `zoom` jest progiem gęstości, a nie bieżącym położeniem kamery.
    func apply(to style: MLNStyle, settings: MapSettings, zoom: Double, dark: Bool, routeFilter: MapPOIRouteFilter) {
        guard let points = style.layer(withIdentifier: Self.pointsID) as? MLNSymbolStyleLayer else { return }
        let categories = settings.visiblePOICategories.map(\.rawValue)
        points.isVisible = !categories.isEmpty && routeFilter.allowsDisplay
        if points.isVisible {
            points.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "_minimumZoom <= %f AND _category IN %@", zoom, categories), routeFilter.predicate
            ].compactMap { $0 })
        }
        guard appearanceDark != dark else { return }
        appearanceDark = dark
        points.iconImageName = iconExpression(dark: dark)
        points.textColor = NSExpression(mglJSONObject: ["to-color", ["get", dark ? "_night" : "_day"]])
        points.textHaloColor = NSExpression(forConstantValue: UIColor(naviHex: dark ? 0x222B35 : 0xFFFFFF))
        let accent = NSExpression(forConstantValue: UIColor(naviHex: dark
            ? NaviAstraColorPalette.brandPrimaryNight : NaviAstraColorPalette.brandPrimaryDay))
        for id in [Self.haloID, Self.ringID] {
            let circle = style.layer(withIdentifier: id) as? MLNCircleStyleLayer
            circle?.circleColor = accent
            circle?.circleStrokeColor = accent
        }
    }

    /// Zmiana motywu wymienia wyłącznie końcówkę nazwy obrazu, bez przebudowy punktów.
    private func iconExpression(dark: Bool) -> NSExpression {
        let icon: [Any] = ["concat", Self.imagePrefix, ["get", "_icon"], Self.suffix(dark: dark)]
        guard !logoNames.isEmpty else { return NSExpression(mglJSONObject: icon) }
        var logos: [Any] = ["match", ["get", Self.logoKey]]
        for key in logoNames.keys.sorted() { logos += [key, logoNames[key]!] }
        logos.append(icon)
        return NSExpression(mglJSONObject: logos)
    }

    /// Logotypy zachowują nazwy, dopóki obraz się nie zmieni, a zwolnione nazwy wracają do puli.
    func setShopLogos(_ images: [String: UIImage], on style: MLNStyle) {
        guard images.count != logoImages.count
                || images.contains(where: { logoImages[$0.key] !== $0.value }) else { return }
        let previous = Set(logoNames.values)
        logoNames = logoNames.filter { images[$0.key] != nil && images[$0.key] === logoImages[$0.key] }
        logoImages = images
        var used = Set(logoNames.values)
        var index = 0
        for key in images.keys.sorted() where logoNames[key] == nil {
            while used.contains("naviastra-shop-logo-\(index)") { index += 1 }
            let name = "naviastra-shop-logo-\(index)"
            used.insert(name)
            logoNames[key] = name
            style.setImage(MapMarkerAppearance.badge(logo: images[key]!), forName: name)
        }
        if let dark = appearanceDark {
            (style.layer(withIdentifier: Self.pointsID) as? MLNSymbolStyleLayer)?.iconImageName = iconExpression(dark: dark)
        }
        for name in previous.subtracting(used) { style.removeImage(forName: name) }
    }

    // MARK: Dane

    /// Tempo wyznacza wspólna kolejka szczegółów w `NaviAstraMapStyle`.
    func refresh(on map: MLNMapView, settings: MapSettings, selected: SearchResult?, routeFilter: MapPOIRouteFilter) {
        guard let style = map.style else { return }
        updateSelection(in: style, selected: selected)
        let visible = settings.visiblePOICategories
        guard !visible.isEmpty, map.zoomLevel >= 12,
              let output = style.source(withIdentifier: Self.sourceID) as? MLNShapeSource else { return }
        if prepared.count > 6_000 { prepared.removeAll(keepingCapacity: true) }

        // Sąsiedzi tuż za krawędzią też zajmują miejsce, więc ikony przy brzegu nie migają.
        let viewport = map.bounds.insetBy(dx: -128, dy: -128)
        let bounds = map.visibleCoordinateBounds
        let latitudeMargin = (bounds.ne.latitude - bounds.sw.latitude) * 0.35
        let longitudeMargin = (bounds.ne.longitude - bounds.sw.longitude) * 0.35
        var found: [Entry] = []
        func collect(_ source: MLNVectorTileSource, layer: String, planet: Bool) {
            for feature in source.features(sourceLayerIdentifiers: [layer], predicate: Self.accessible) {
                guard let point = feature as? MLNPointFeature else { continue }
                // Tani zakres współrzędnych odrzuca większość kafla przed projekcją na ekran.
                let coordinate = point.coordinate
                guard coordinate.latitude >= bounds.sw.latitude - latitudeMargin,
                      coordinate.latitude <= bounds.ne.latitude + latitudeMargin,
                      coordinate.longitude >= bounds.sw.longitude - longitudeMargin,
                      coordinate.longitude <= bounds.ne.longitude + longitudeMargin else { continue }
                let screen = map.convert(coordinate, toPointTo: map)
                guard screen.x.isFinite, screen.y.isFinite, viewport.contains(screen),
                      let entry = entry(for: point, layer: layer, planet: planet),
                      visible.contains(entry.category) else { continue }
                found.append(entry)
            }
        }
        if let planet = style.source(withIdentifier: MapTilerEnvironmentStyle.sourceID) as? MLNVectorTileSource {
            for layer in Self.planetLayers { collect(planet, layer: layer, planet: true) }
        }
        if let base = style.source(withIdentifier: "openmaptiles") as? MLNVectorTileSource {
            collect(base, layer: "poi", planet: false)
        }
        // Stały wybór najważniejszych punktów, zanim zapamiętane obserwacje osiągną swój limit.
        if found.count > Self.limit { found = Self.withoutDuplicates(found) }
        // Chwilowy brak kafla nie usuwa punktu. Duplikaty rozstrzygamy po połączeniu z zapamiętanymi.
        let retained = observations.merge(found.map { ($0.identity, $0, $0.point.coordinate) }, on: map, limit: Self.limit * 2)
        let corridor = routeFilter.corridor
        var entries = Self.withoutDuplicates(retained.values.filter {
            visible.contains($0.category) && !isPinned($0) && corridor?.contains($0.point.coordinate) != false
        })

        // Stable content avoids a render -> source update -> render feedback loop.
        let alongRoute = settings.context == .routePreview || settings.context == .driving
            || settings.context == .approachingDestination
        var hasher = Hasher()
        hasher.combine(alongRoute)
        for entry in entries { hasher.combine(entry.contentHash) }
        let nextKey = hasher.finalize()
        guard nextKey != contentKey else { return }
        contentKey = nextKey
        if thresholdsAlongRoute != alongRoute { thresholdsAlongRoute = alongRoute; thresholds = [:] }
        let previous = entries.map { thresholds[$0.identity] ?? .infinity }
        entries = entries.indices.sorted {
            let left = entries[$0].sort / 1_000, right = entries[$1].sort / 1_000
            if left != right { return left < right }
            return previous[$0] != previous[$1] ? previous[$0] < previous[$1] : $0 < $1
        }.map { entries[$0] }
        let levels = MapPOISpacing.thresholds(for: entries.map { entry in
            MapPOISpacing.Candidate(latitude: entry.point.coordinate.latitude, longitude: entry.point.coordinate.longitude,
                                    floor: alongRoute ? Double(MapDisplayPriorityEngine.minimumZoom(for: entry.category))
                                        : entry.minimumZoom,
                                    kind: entry.category.rawValue)
        })
        thresholds = Dictionary(zip(entries.map(\.identity), levels), uniquingKeysWith: min)
        for (entry, threshold) in zip(entries, levels) where entry.point.attributes["_minimumZoom"] as? Double != threshold {
            entry.point.attributes["_minimumZoom"] = threshold
        }
        output.shape = MLNShapeCollectionFeature(shapes: entries.map(\.point))
    }

    private func isPinned(_ entry: Entry) -> Bool {
        pinnedPlaces.contains { place in
            let coordinate = entry.point.coordinate
            let east = 111_320 * cos(coordinate.latitude * .pi / 180)
            let distance = hypot((place.coordinate.latitude - coordinate.latitude) * 111_320,
                                 (place.coordinate.longitude - coordinate.longitude) * east)
            return distance < 6 || (distance < 40 && !entry.name.isEmpty
                && entry.name.compare(place.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame)
        }
    }

    private static func withoutDuplicates(_ entries: [Entry]) -> [Entry] {
        func position(_ left: Entry, _ right: Entry) -> Bool {
            let a = left.point.coordinate, b = right.point.coordinate
            return (a.latitude, a.longitude, left.identity) < (b.latitude, b.longitude, right.identity)
        }
        let ordered = entries.sorted {
            if $0.planet != $1.planet { return $0.planet }
            if $0.sort != $1.sort { return $0.sort < $1.sort }
            if $0.name != $1.name { return $0.name < $1.name }
            return position($0, $1)
        }
        var kept: [String: [CLLocationCoordinate2D]] = [:]
        return Array(ordered.filter { entry in
            let coordinate = entry.point.coordinate
            let east = 111_320 * cos(coordinate.latitude * .pi / 180)
            guard !(kept[entry.duplicateKey] ?? []).contains(where: {
                hypot(($0.latitude - coordinate.latitude) * 111_320, ($0.longitude - coordinate.longitude) * east)
                    < entry.duplicateRadius
            }) else { return false }
            kept[entry.duplicateKey, default: []].append(coordinate)
            return true
        }.sorted { $0.sort != $1.sort ? $0.sort < $1.sort : position($0, $1) }.prefix(limit))
    }

    private func entry(for point: MLNPointFeature, layer: String, planet: Bool) -> Entry? {
        guard let id = (point.identifier as? NSNumber)?.uint64Value, id != 0 else {
            return Self.makeEntry(point, layer: layer, planet: planet)
        }
        let key = TileKey(layer: layer, id: id, latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
        if let known = prepared[key] { return known }
        let entry = Self.makeEntry(point, layer: layer, planet: planet)
        prepared[key] = .some(entry)
        return entry
    }

    private static func makeEntry(_ point: MLNPointFeature, layer: String, planet: Bool) -> Entry? {
        let source = point.attributes
        guard let resolved = resolve(layer: layer, attributes: source) else { return nil }
        let sport = MapSportKind.resolve(layer: layer, attributes: source)
        let name = (source["name:pl"] as? String ?? source["name"] as? String
            ?? source["brand"] as? String ?? source["operator"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let tileClass = source["class"] as? String ?? ""
        let category = source["subclass"] as? String ?? tileClass
        let rank = (source["rank"] as? NSNumber)?.intValue
        let importance = [category, tileClass].map { POIVisualImportance.resolve(category: $0, rank: rank) }
            .min { $0.rawValue < $1.rawValue } ?? .minor
        // Bezimienny drobiazg, na przykład parking przed blokiem, czeka na bliskie zbliżenie i ustępuje nazwanym.
        let unnamed = name.isEmpty && importance == .minor
        let minimumZoom = importance.minimumZoom + (unnamed ? 1 : 0)
        let sort = importance.rawValue * 1_000 + min(999, rank ?? 999) + (unnamed ? 1_000 : 0)
        let label = sport.map { name.isEmpty ? $0.title : "\(name) · \($0.title)" } ?? name
        let icon = sport.map(spriteName(for:)) ?? resolved.kind.rawValue
        // Without a name, keep a useful icon and Polish category in the place sheet.
        let specific = ["unknown", "yes", ""].contains(category) ? tileClass : category
        let selection = resolved.category == .shopping && layer != "poi_public" ? "shop=\(specific)" : specific

        // Kafel Planet ma nazwy w kilkudziesięciu językach. Do warstwy trafia tylko to, co ktoś odczytuje.
        var attributes = source.filter { usedAttributes.contains($0.key) }
        attributes["_label"] = label
        attributes["_icon"] = icon
        attributes["_kind"] = resolved.kind.rawValue
        attributes["_day"] = String(format: "#%06X", resolved.kind.colorHex(dark: false))
        attributes["_night"] = String(format: "#%06X", resolved.kind.colorHex(dark: true))
        attributes["_fallbackName"] = sport?.title ?? resolved.kind.accessibilityName
        attributes["_category"] = resolved.category.rawValue
        attributes["_planet"] = planet
        attributes["_importance"] = importance.rawValue
        attributes["_sort"] = sort
        attributes["_selectionCategory"] = selection
        let coordinate = point.coordinate
        let identity = "\(planet):\(icon):\(coordinate.latitude):\(coordinate.longitude)"
        if resolved.kind == .shopping, !name.isEmpty { attributes[logoKey] = "\(identity):\(name)" }

        let copy = MLNPointFeature()
        copy.coordinate = coordinate
        copy.identifier = point.identifier
        copy.attributes = attributes
        let family = sport.map(spriteName(for:)) ?? (name.isEmpty ? resolved.kind.rawValue : "category-\(resolved.category.rawValue)")
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pl_PL"))
        var hasher = Hasher()
        for value in [identity, label, selection, "\(minimumZoom):\(sort)", point.identifier.map { "\($0)" } ?? ""] { hasher.combine(value) }
        return Entry(point: copy, category: resolved.category, planet: planet, sort: sort, name: name,
                     duplicateKey: "\(family):\(folded)", duplicateRadius: label.isEmpty ? 2 : 25,
                     minimumZoom: minimumZoom,
                     identity: identity, contentHash: hasher.finalize())
    }

    private func updateSelection(in style: MLNStyle, selected: SearchResult?) {
        let nextKey = selected.map { $0.isPOI ? $0.placeIdentity.cacheKey : "" } ?? ""
        guard nextKey != selectionKey else { return }
        selectionKey = nextKey
        let source = style.source(withIdentifier: Self.selectionSourceID) as? MLNShapeSource
        guard let selected, selected.isPOI else { source?.shape = nil; return }
        let point = MLNPointFeature()
        point.coordinate = selected.destination.coordinate.cl
        source?.shape = point
    }

    private static func resolve(layer: String, attributes: [String: Any]) -> (category: MapPOICategory, kind: PlacePOIMapMarkerKind)? {
        switch layer {
        case "poi_shopping": return (.shopping, .shopping)
        case "poi_food": return (.food, attributes["class"] as? String == "cafe" ? .cafe : .food)
        case "poi_tourism": return (.attractions, .attraction)
        case "poi_culture": return (.attractions, .culture)
        case "poi_healthcare": return (.health, .health)
        case "poi_accommodation": return (.lodging, .lodging)
        case "poi_education": return (.attractions, .education)
        case "poi_sport": return (.attractions, .sport)
        case "poi_public":
            if attributes["subclass"] as? String == "parcel_locker" { return (.shopping, .parcels) }
            guard attributes["class"] as? String == "service" else { return nil }
            return (.shopping, .generic)
        case "poi_transport":
            guard attributes["subclass"] as? String == "charging_station" else { return nil }
            return (.charging, .charging)
        case "poi_station":
            // TransitStopRenderer owns stops and stations, including their selection.
            guard attributes["class"] as? String == "aerodrome" else { return nil }
            return (.transit, .airport)
        default:
            if MapSportKind.resolve(layer: layer, attributes: attributes) != nil { return (.attractions, .sport) }
            let specific = attributes["subclass"] as? String
            let broad = attributes["class"] as? String
            guard let category = MapPOICategory.allCases.first(where: { $0.tileValues.contains(specific ?? "") })
                ?? MapPOICategory.allCases.first(where: { $0.tileValues.contains(broad ?? "") }) else { return nil }
            if category == .transit, specific != "airport", broad != "airport" { return nil }
            let kind = PlacePOIMapMarkerKind(category: specific) ?? PlacePOIMapMarkerKind(category: broad) ?? .generic
            return (category, kind)
        }
    }
}
#endif
