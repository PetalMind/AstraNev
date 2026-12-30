import Foundation

nonisolated struct TrafficFlow: Sendable {
    let currentSpeedKph: Int
    let freeFlowSpeedKph: Int
    let confidence: Double?
    let roadClosure: Bool
    let coordinates: [Coordinate]
    let updatedAt: Date
    var roadClass: String? = nil
    var geometryDirection: TrafficGeometryDirection = .unknown

    var overlayColorHex: UInt32 {
        if roadClosure { return RouteColorPalette.closure }
        let ratio = Double(currentSpeedKph) / Double(max(1, freeFlowSpeedKph))
        if ratio >= 0.85 { return RouteColorPalette.trafficFree }
        if ratio >= 0.65 { return RouteColorPalette.trafficModerate }
        if ratio >= 0.4 { return RouteColorPalette.trafficSlow }
        if currentSpeedKph <= 5 || ratio <= 0.15 { return RouteColorPalette.trafficStationary }
        return RouteColorPalette.trafficHeavy
    }
}

nonisolated enum TrafficIncidentCategory: String, CaseIterable, Equatable, Sendable {
    case unknown, accident, fog, dangerousConditions, rain, ice, jam, laneClosed
    case roadClosed, roadWorks, wind, flooding, detour, cluster, brokenDownVehicle

    init(tomTomValue: Int?) {
        switch tomTomValue {
        case 1: self = .accident
        case 2: self = .fog
        case 3: self = .dangerousConditions
        case 4: self = .rain
        case 5: self = .ice
        case 6: self = .jam
        case 7: self = .laneClosed
        case 8: self = .roadClosed
        case 9: self = .roadWorks
        case 10: self = .wind
        case 11: self = .flooding
        case 12: self = .detour
        case 13: self = .cluster
        case 14: self = .brokenDownVehicle
        default: self = .unknown
        }
    }

    init(tomTomValue: String?) {
        guard let tomTomValue else { self = .unknown; return }
        if let numericValue = Int(tomTomValue) {
            self.init(tomTomValue: numericValue)
            return
        }
        let normalizedValue = tomTomValue.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
        self = Self.allCases.first {
            $0.rawValue.lowercased() == normalizedValue
        } ?? .unknown
    }
}

nonisolated enum TrafficIncidentSeverity: String, Equatable, Sendable {
    case unknown, minor, moderate, major, indefinite

    init(tomTomValue: Int?) {
        switch tomTomValue {
        case 1: self = .minor
        case 2: self = .moderate
        case 3: self = .major
        case 4: self = .indefinite
        default: self = .unknown
        }
    }

    init(tomTomValue: String?) {
        if let numericValue = tomTomValue.flatMap(Int.init) {
            self.init(tomTomValue: numericValue)
            return
        }
        switch tomTomValue?.lowercased() {
        case "minor": self = .minor
        case "moderate": self = .moderate
        case "major": self = .major
        case "indefinite", "undefined": self = .indefinite
        default: self = .unknown
        }
    }
}

extension TrafficIncidentCategory {
    nonisolated var mapLabel: String {
        switch self {
        case .unknown: "Zdarzenie drogowe"
        case .accident: "Wypadek"
        case .fog: "Mgła"
        case .dangerousConditions: "Niebezpieczne warunki"
        case .rain: "Intensywny deszcz"
        case .ice: "Oblodzenie"
        case .jam: "Korek"
        case .laneClosed: "Zamknięty pas ruchu"
        case .roadClosed: "Droga zamknięta"
        case .roadWorks: "Roboty drogowe"
        case .wind: "Silny wiatr"
        case .flooding: "Podtopienie"
        case .detour: "Objazd"
        case .cluster: "Zbiorcze utrudnienie"
        case .brokenDownVehicle: "Unieruchomiony pojazd"
        }
    }

    nonisolated var mapSymbolName: String {
        switch self {
        case .unknown: "exclamationmark.triangle.fill"
        case .accident: "car.side.front.open.fill"
        case .fog: "cloud.fog.fill"
        case .dangerousConditions: "exclamationmark.triangle.fill"
        case .rain: "cloud.rain.fill"
        case .ice: "snowflake"
        case .jam: "car.2.fill"
        case .laneClosed: "road.lanes.curved.left"
        case .roadClosed: "nosign"
        case .roadWorks: "cone.fill"
        case .wind: "wind"
        case .flooding: "water.waves"
        case .detour: "arrow.triangle.turn.up.right.diamond.fill"
        case .cluster: "car.2.fill"
        case .brokenDownVehicle: "car.side.fill"
        }
    }

    var mapColorHex: UInt32 {
        switch self {
        case .roadClosed: NaviAstraColorPalette.closure
        case .jam: NaviAstraColorPalette.trafficSlow
        case .accident, .laneClosed: NaviAstraColorPalette.danger
        case .roadWorks, .dangerousConditions, .detour, .cluster,
             .brokenDownVehicle, .unknown, .fog, .rain, .ice, .wind, .flooding:
            NaviAstraColorPalette.warning
        }
    }

    nonisolated var isImportantDuringNavigation: Bool {
        switch self {
        case .accident, .fog, .dangerousConditions, .ice, .jam, .laneClosed,
             .roadClosed, .roadWorks, .wind, .flooding, .cluster, .brokenDownVehicle: true
        case .rain, .detour, .unknown: false
        }
    }

    var mapPriority: Int {
        switch self {
        case .roadClosed, .accident, .jam, .laneClosed: 3
        case .roadWorks, .dangerousConditions, .cluster, .flooding: 2
        default: 1
        }
    }
}

extension TrafficIncidentSeverity {
    nonisolated var mapLabel: String {
        switch self {
        case .unknown: "Nieokreślone utrudnienie"
        case .minor: "Niewielkie utrudnienie"
        case .moderate: "Umiarkowane utrudnienie"
        case .major: "Poważne utrudnienie"
        case .indefinite: "Nieokreślona skala utrudnienia"
        }
    }

    var mapPriority: Int {
        switch self {
        case .unknown, .minor: 1
        case .moderate, .indefinite: 2
        case .major: 3
        }
    }
}

struct TrafficMapPresentation {
    let symbolName: String
    let markerText: String?
    let roadSign: RoadSignSymbol?
    let isDirectionUncertain: Bool
    let colorHex: UInt32
    let markerSize: Double
    let priority: Int
    let clusterPriority: Int
    let isCritical: Bool

    init(_ incident: TrafficIncident, symbolName: String? = nil) {
        self.symbolName = symbolName ?? incident.alertSymbolName
        markerText = nil
        roadSign = nil
        isDirectionUncertain = false
        if incident.category == .unknown {
            switch incident.severity {
            case .major: colorHex = NaviAstraColorPalette.danger
            case .moderate, .indefinite: colorHex = NaviAstraColorPalette.warning
            case .minor, .unknown: colorHex = incident.category.mapColorHex
            }
        } else if incident.category == .jam && incident.severity == .major {
            colorHex = NaviAstraColorPalette.danger
        } else {
            colorHex = incident.category.mapColorHex
        }
        priority = max(incident.category.mapPriority, incident.severity.mapPriority)
        clusterPriority = priority * 10 + Self.colorPriority(colorHex)
        markerSize = priority >= 3 ? 36 : priority == 2 ? 30 : 24
        isCritical = priority >= 3
    }

    init(_ alert: RoadSafetyAlert) {
        symbolName = alert.type.symbolName
        markerText = alert.type == .speedLimitSign ? alert.speedLimitKph.map(String.init) : nil
        roadSign = alert.type.isTrafficSign || alert.type == .railwayCrossing
            ? RoadSignSymbol(alert) : nil
        isDirectionUncertain = alert.hasDirectionalSignTag == true
        colorHex = alert.type.mapColorHex
        priority = alert.type.mapPriority
        clusterPriority = priority * 10 + Self.colorPriority(colorHex)
        markerSize = roadSign.map { Double($0.displaySize) }
            ?? (markerText == nil ? (priority >= 3 ? 36 : priority == 2 ? 30 : 24) : 34)
        isCritical = priority >= 3
    }

    init(_ poi: MapRoadPOI) {
        symbolName = poi.category.symbolName
        markerText = nil
        roadSign = poi.category == .trafficSigns ? RoadSignSymbol(poi)
            : poi.category == .heightLimits ? .heightLimit(poi.heightValue)
            : poi.category == .weightLimits ? .weightLimit(poi.weightValue)
            : poi.category == .truckRestrictions ? .noTrucks(poi.weightValue)
            : poi.category == .trafficSignals ? .trafficSignal : nil
        isDirectionUncertain = false
        colorHex = poi.category.colorHex
        priority = 1
        clusterPriority = 10 + Self.colorPriority(colorHex)
        markerSize = 28
        isCritical = false
    }

    private static func colorPriority(_ colorHex: UInt32) -> Int {
        switch colorHex {
        case NaviAstraColorPalette.closure: 7
        case NaviAstraColorPalette.danger: 6
        case NaviAstraColorPalette.warning: 5
        case NaviAstraColorPalette.trafficModerate: 5
        case NaviAstraColorPalette.trafficSlow: 4
        default: 1
        }
    }
}

extension RoadAlertType {
    var isTrafficIncident: Bool {
        switch self {
        case .roadClosed, .congestion, .accident, .roadworks: true
        default: false
        }
    }

    var mapColorHex: UInt32 {
        switch self {
        case .speedCamera, .averageSpeedStart, .averageSpeedEnd, .redLightCamera,
             .speedLimitChange, .variableSpeedLimit, .giveWaySign,
             .trafficZoneSign, .trafficSign, .railwayCrossing, .schoolZone, .dangerousCurve,
             .roadworks:
            NaviAstraColorPalette.warning
        case .speedLimitSign, .stopSign, .noEntrySign, .noOvertakingSign,
             .weightLimitSign, .heightLimitSign:
            NaviAstraColorPalette.roadSignRed
        case .roadClosed:
            NaviAstraColorPalette.closure
        case .congestion:
            NaviAstraColorPalette.trafficSlow
        case .accident:
            NaviAstraColorPalette.danger
        }
    }

    var mapPriority: Int {
        switch self {
        case .accident, .roadClosed, .congestion: 3
        case .roadworks, .railwayCrossing, .dangerousCurve, .stopSign, .giveWaySign,
             .noEntrySign, .speedLimitSign: 2
        default: 1
        }
    }

    var isImportantDuringNavigation: Bool {
        isEnforcement || mapPriority >= 2 || isTrafficSign
    }
}

extension TrafficIncident {
    nonisolated var trafficNoticeCategory: TrafficIncidentCategory? {
        if category == .roadClosed || events.contains(where: { $0.category == .roadClosed }) { return .roadClosed }
        if category == .jam || events.contains(where: { $0.category == .jam }) { return .jam }
        return nil
    }

    nonisolated var isImportantDuringNavigation: Bool {
        category.isImportantDuringNavigation || severity == .major ||
            cause == .policeCheckpoint || events.contains { $0.category.isImportantDuringNavigation }
            || cause.label != nil
    }
}

/// Semantic causes are separate from the provider's broad icon category.
/// REST event codes are retained verbatim; they are not SDK TPEG CauseCode values.
nonisolated enum RoadEventCause: String, Sendable {
    case accident, policeCheckpoint, brokenDownVehicle, objectsOnTheRoad, animalsOnRoadway
    case peopleOnRoadway, roadWorks, flooding, ice, fire, other

    init(category: TrafficIncidentCategory) {
        self = Self(rawValue: category.rawValue) ?? .other
    }

    var label: String? {
        switch self {
        case .policeCheckpoint: "Kontrola policyjna"
        case .objectsOnTheRoad: "Przedmioty na drodze"
        case .animalsOnRoadway: "Zwierzęta na drodze"
        case .peopleOnRoadway: "Ludzie na drodze"
        case .fire: "Pożar"
        default: nil
        }
    }
}

nonisolated struct RoadEventDetail: Sendable {
    let code: Int?
    let description: String?
    let category: TrafficIncidentCategory
}

nonisolated struct RoadEventCommunity: Sendable {
    let numberOfReports: Int?
    let lastReportAt: Date?
    let probabilityOfOccurrence: String?

    var labels: [String] {
        var result: [String] = []
        if let numberOfReports, numberOfReports > 0 { result.append("Zgłoszenia: \(numberOfReports)") }
        switch probabilityOfOccurrence {
        case "probable": result.append("Zdarzenie prawdopodobne")
        case "risk_of": result.append("Ryzyko wystąpienia zdarzenia")
        case "improbable": result.append("Zdarzenie mało prawdopodobne")
        default: break
        }
        if let lastReportAt {
            result.append("Ostatnie zgłoszenie: \(lastReportAt.formatted(.dateTime.locale(Locale(identifier: "pl_PL")).day().month().hour().minute()))")
        }
        return result
    }
}

/// Uses the same incident store as ETA, without treating informational causes as closures.
nonisolated enum SafetyAlertEngine {
    static func alerts(in incidents: [TrafficIncident], at date: Date = .now) -> [TrafficIncident] {
        incidents.filter { $0.isActive(at: date) && $0.isImportantDuringNavigation }
    }
}

nonisolated struct TrafficIncident: Identifiable, Sendable {
    let id: String
    let description: String
    let coordinate: Coordinate
    let delaySeconds: Int?
    let category: TrafficIncidentCategory
    let severity: TrafficIncidentSeverity
    let geometry: [Coordinate]
    let distanceAlongRoute: Double?
    let roadNumbers: [String]
    let geometryDirection: TrafficGeometryDirection
    let observedAt: Date?
    let cause: RoadEventCause
    let events: [RoadEventDetail]
    let startsAt: Date?
    let expiresAt: Date?
    let community: RoadEventCommunity?
    var sources: [RoadIncidentSource]
    let sourceUpdatedAt: Date?

    init(id: String, description: String, coordinate: Coordinate, delaySeconds: Int?,
         category: TrafficIncidentCategory, severity: TrafficIncidentSeverity,
         geometry: [Coordinate] = [], distanceAlongRoute: Double? = nil,
         roadNumbers: [String] = [], geometryDirection: TrafficGeometryDirection = .unknown,
         observedAt: Date? = nil, cause: RoadEventCause? = nil,
         events: [RoadEventDetail] = [], startsAt: Date? = nil, expiresAt: Date? = nil,
         community: RoadEventCommunity? = nil, sources: [RoadIncidentSource] = [.tomTom], sourceUpdatedAt: Date? = nil) {
        self.id = id
        self.description = description
        self.coordinate = coordinate
        self.delaySeconds = delaySeconds
        self.category = category
        self.severity = severity
        self.geometry = geometry
        self.distanceAlongRoute = distanceAlongRoute
        self.roadNumbers = roadNumbers
        self.geometryDirection = geometryDirection
        self.observedAt = observedAt
        self.cause = cause ?? RoadEventCause(category: category)
        self.events = events
        self.startsAt = startsAt
        self.expiresAt = expiresAt
        self.community = community
        self.sources = sources
        self.sourceUpdatedAt = sourceUpdatedAt
    }

    func isActive(at date: Date = .now) -> Bool {
        (startsAt.map { $0 <= date } ?? true) && (expiresAt.map { $0 > date } ?? true)
    }

    var affectsRouting: Bool { cause != .policeCheckpoint && sources.contains(.tomTom) }
    var routingDelaySeconds: Int? { affectsRouting ? delaySeconds : nil }
    var isRoadClosure: Bool { affectsRouting && category == .roadClosed }
    var isAccident: Bool {
        cause != .policeCheckpoint
            && (category == .accident || cause == .accident || events.contains { $0.category == .accident })
    }
    var alertTitle: String { cause.label ?? category.mapLabel }
    var alertSymbolName: String { cause == .policeCheckpoint ? "shield.fill" : category.mapSymbolName }

    var visualAlert: (title: String, symbolName: String)? {
        // A provider can group a jam with a separate hazard at the same location.
        if category == .jam || ((category == .cluster || category == .unknown) && events.contains { $0.category == .jam }) {
            if let title = cause.label {
                return (title, cause == .policeCheckpoint ? "shield.fill" : "exclamationmark.triangle.fill")
            }
            guard let hazard = TrafficIncidentCategory(rawValue: cause.rawValue) ?? events.first(where: {
                $0.category != .unknown && $0.category != .jam && $0.category != .cluster
            })?.category else { return nil }
            return (hazard.mapLabel, hazard.mapSymbolName)
        }
        return (alertTitle, alertSymbolName)
    }

    func mapAlert(showsCongestion: Bool) -> (title: String, symbolName: String)? {
        if let visualAlert { return visualAlert }
        guard showsCongestion, category == .jam || events.contains(where: { $0.category == .jam }) else { return nil }
        return (TrafficIncidentCategory.jam.mapLabel, TrafficIncidentCategory.jam.mapSymbolName)
    }

    var detailDescriptions: [String] {
        var seen = Set<String>()
        return ([description] + events.compactMap(\.description))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != alertTitle && seen.insert($0).inserted }
    }

    var mapSubtitle: String {
        var details = [severity.mapLabel] + detailDescriptions
        if let delaySeconds = routingDelaySeconds, delaySeconds > 0 {
            details.append("Opóźnienie około \(max(1, Int((Double(delaySeconds) / 60).rounded()))) min")
        }
        details += community?.labels ?? []
        details.append("Źródło: " + sources.map(\.title).joined(separator: ", "))
        return details.joined(separator: " · ")
    }
}

nonisolated struct TrafficSnapshot: Sendable {
    let flow: TrafficFlow?
    let incidents: [TrafficIncident]
    let routeFlowSegments: [RouteTrafficSegment]
    let routeColorSegments: [RouteTrafficSegment]
    let updatedAt: Date
    let partialError: String?
    let incidentDataAvailable: Bool

    init(flow: TrafficFlow?, incidents: [TrafficIncident],
         routeFlowSegments: [RouteTrafficSegment] = [], updatedAt: Date,
         partialError: String?, incidentDataAvailable: Bool,
         routeColorSegments: [RouteTrafficSegment] = []) {
        self.flow = flow
        self.incidents = incidents
        self.routeFlowSegments = routeFlowSegments
        self.routeColorSegments = routeColorSegments
        self.updatedAt = updatedAt
        self.partialError = partialError
        self.incidentDataAvailable = incidentDataAvailable
    }
}

nonisolated struct TrafficBoundingBox: Equatable, Sendable {
    let minLongitude: Double
    let minLatitude: Double
    let maxLongitude: Double
    let maxLatitude: Double

    var queryValue: String {
        "\(minLongitude),\(minLatitude),\(maxLongitude),\(maxLatitude)"
    }

    func contains(_ point: Coordinate) -> Bool {
        (minLatitude...maxLatitude).contains(point.latitude) && (minLongitude...maxLongitude).contains(point.longitude)
    }

    static func around(_ point: Coordinate, radiusMeters: Double) -> Self {
        let latitudeDelta = radiusMeters / 111_320
        let longitudeDelta = radiusMeters / max(1_000, 111_320 * abs(cos(point.latitude * .pi / 180)))
        return Self(minLongitude: point.longitude - longitudeDelta,
                    minLatitude: point.latitude - latitudeDelta,
                    maxLongitude: point.longitude + longitudeDelta,
                    maxLatitude: point.latitude + latitudeDelta)
    }
}

/// Incidents from the areas that answered. A failed area says nothing about the others.
nonisolated struct TrafficIncidentCoverage: Sendable {
    let incidents: [TrafficIncident]
    var failedBoxes: [TrafficBoundingBox] = []
}

enum TrafficTileStyle: String {
    case light, dark
}

protocol TrafficProvider {
    func snapshot(near: Coordinate, incidentRadiusMeters: Double) async throws -> TrafficSnapshot
    /// Complete data or an error; comparing routes needs the same coverage for each of them.
    func incidents(in boxes: [TrafficBoundingBox]) async throws -> [TrafficIncident]
    /// Everything that could be downloaded; throws only when no area answered.
    func availableIncidents(in boxes: [TrafficBoundingBox]) async throws -> TrafficIncidentCoverage
    func routeFlowSamples(at queries: [RouteTrafficFlowQuery]) async -> [RouteTrafficFlowSample]
    func rasterFlowTileURLTemplate(style: TrafficTileStyle) -> String?
    func rasterIncidentTileURLTemplate(style: TrafficTileStyle) -> String?
}

extension TrafficProvider {
    func availableIncidents(in boxes: [TrafficBoundingBox]) async throws -> TrafficIncidentCoverage {
        TrafficIncidentCoverage(incidents: try await incidents(in: boxes))
    }
}

enum TrafficError: LocalizedError {
    case invalidResponse, http(Int), sourceUnavailable(String), rateLimited
    var errorDescription: String? {
        switch self {
        case .invalidResponse: "Nieprawidłowa odpowiedź serwera ruchu."
        case .http(let code):
            if code == 429 { "Osiągnięto limit usługi ruchu. Odświeżanie zostało wstrzymane." }
            else if code == 401 || code == 403 { "Usługa ruchu jest niedostępna w tej konfiguracji aplikacji." }
            else { "Usługa ruchu jest chwilowo niedostępna. Spróbuj ponownie później." }
        case .rateLimited: "Usługa ruchu poprosiła o odczekanie. Odświeżanie zostało wstrzymane."
        case .sourceUnavailable(let source): "Dane \(source) są chwilowo niedostępne."
        }
    }
}

struct TomTomTrafficProvider: TrafficProvider {
    let apiKey: String

    func snapshot(near point: Coordinate, incidentRadiusMeters: Double) async throws -> TrafficSnapshot {
        async let flowRequest = fetchFlow(near: point)
        async let incidentRequest = incidents(in: [.around(point, radiusMeters: incidentRadiusMeters)])
        let flow: Result<TrafficFlow?, Error>
        do { flow = .success(try await flowRequest) }
        catch { flow = .failure(error) }
        let incidents: Result<[TrafficIncident], Error>
        do { incidents = .success(try await incidentRequest) }
        catch { incidents = .failure(error) }
        if case .failure(let error) = flow, case .failure = incidents { throw error }
        let flowValue = try? flow.get()
        let incidentValue = (try? incidents.get()) ?? []
        let partialError: String? = {
            if case .failure = flow { return "Brak pomiaru przepływu." }
            if case .failure = incidents { return "Nie udało się pobrać zgłoszeń drogowych." }
            return nil
        }()
        return TrafficSnapshot(flow: flowValue ?? nil, incidents: incidentValue, updatedAt: Date(),
                               partialError: partialError,
                               incidentDataAvailable: { if case .success = incidents { true } else { false } }())
    }

    func incidents(in boxes: [TrafficBoundingBox]) async throws -> [TrafficIncident] {
        let (coverage, error) = await downloadIncidents(in: boxes)
        if let error { throw error }
        return coverage.incidents
    }

    func availableIncidents(in boxes: [TrafficBoundingBox]) async throws -> TrafficIncidentCoverage {
        let (coverage, error) = await downloadIncidents(in: boxes)
        try Task.checkCancellation()
        if let error, coverage.failedBoxes.count == boxes.count { throw error }
        return coverage
    }

    private func downloadIncidents(in boxes: [TrafficBoundingBox]) async -> (TrafficIncidentCoverage, (any Error)?) {
        await withTaskGroup(of: (TrafficBoundingBox, Result<[TrafficIncident], any Error>).self) { group in
            var waiting = boxes[...]
            func startNext() {
                guard let box = waiting.popFirst() else { return }
                group.addTask {
                    do { return (box, .success(try await fetchIncidents(in: box))) }
                    catch { return (box, .failure(error)) }
                }
            }
            for _ in 0..<4 { startNext() }
            var unique: [String: TrafficIncident] = [:]
            var failedBoxes: [TrafficBoundingBox] = []
            var firstError: (any Error)?
            for await (box, result) in group {
                switch result {
                case .success(let incidents):
                    for incident in incidents where unique[incident.id] == nil { unique[incident.id] = incident }
                case .failure(let error):
                    failedBoxes.append(box)
                    firstError = firstError ?? error
                }
                startNext()
            }
            return (TrafficIncidentCoverage(incidents: Array(unique.values), failedBoxes: failedBoxes), firstError)
        }
    }

    func routeFlowSamples(at queries: [RouteTrafficFlowQuery]) async -> [RouteTrafficFlowSample] {
        guard !queries.isEmpty else { return [] }
        return await withTaskGroup(of: (Int, TrafficFlow?).self) { group in
            var nextQuery = 0
            for _ in 0..<min(4, queries.count) {
                let queryIndex = nextQuery
                let query = queries[queryIndex]
                nextQuery += 1
                group.addTask {
                    guard let flow = try? await fetchFlow(near: query.coordinate),
                          flow.coordinates.count > 1 else { return (queryIndex, nil) }
                    return (queryIndex, flow)
                }
            }

            var samples: [RouteTrafficFlowSample] = []
            for await (queryIndex, flow) in group {
                if let flow {
                    samples.append(RouteTrafficFlowSample(distanceAlongRoute: queries[queryIndex].distanceAlongRoute,
                                                          flow: flow))
                }
                if nextQuery < queries.count {
                    let queryIndex = nextQuery
                    let query = queries[queryIndex]
                    nextQuery += 1
                    group.addTask {
                        guard let flow = try? await fetchFlow(near: query.coordinate),
                              flow.coordinates.count > 1 else { return (queryIndex, nil) }
                        return (queryIndex, flow)
                    }
                }
            }
            return samples.sorted { $0.distanceAlongRoute < $1.distanceAlongRoute }
        }
    }

    func rasterFlowTileURLTemplate(style: TrafficTileStyle) -> String? {
        "https://api.tomtom.com/maps/orbis/traffic/flow/raster/tile/{z}/{x}/{y}?apiVersion=2&key=\(apiKey)&style=\(style.rawValue)&tileSize=256"
    }

    func rasterIncidentTileURLTemplate(style: TrafficTileStyle) -> String? {
        "https://api.tomtom.com/maps/orbis/traffic/incidents/raster/tile/{z}/{x}/{y}?apiVersion=2&key=\(apiKey)&style=\(style.rawValue)&tileSize=256"
    }

    private func fetchFlow(near point: Coordinate) async throws -> TrafficFlow? {
        var url = URLComponents(string: "https://api.tomtom.com/traffic/services/4/flowSegmentData/absolute/16/json")!
        url.queryItems = [URLQueryItem(name: "key", value: apiKey),
                          URLQueryItem(name: "point", value: "\(point.latitude),\(point.longitude)"),
                          URLQueryItem(name: "unit", value: "kmph")]
        let data = try await load(url.url!)
        let response = try await Self.flowData(from: data)
        guard response.currentSpeed >= 0, response.freeFlowSpeed > 0 else { return nil }
        let coordinates = response.coordinates?.coordinate.map {
            Coordinate(latitude: $0.latitude, longitude: $0.longitude)
        } ?? []
        if coordinates.count > 1,
           MapMatcher.project(point, onto: coordinates)?.distanceFromRoute ?? .infinity > 80 {
            return nil
        }
        return TrafficFlow(currentSpeedKph: response.currentSpeed, freeFlowSpeedKph: response.freeFlowSpeed,
                           confidence: response.confidence, roadClosure: response.roadClosure ?? false,
                           coordinates: coordinates, updatedAt: Date(), roadClass: response.frc)
    }

    private func fetchIncidents(in box: TrafficBoundingBox) async throws -> [TrafficIncident] {
        var url = URLComponents(string: "https://api.tomtom.com/maps/orbis/traffic/incidents/details")!
        url.queryItems = [
            URLQueryItem(name: "apiVersion", value: "2"),
            URLQueryItem(name: "bbox", value: box.queryValue),
            URLQueryItem(name: "timeValidity", value: "present")
        ]
        var request = URLRequest(url: url.url!)
        request.timeoutInterval = 12
        request.setValue(apiKey, forHTTPHeaderField: "TomTom-Api-Key")
        request.setValue("2", forHTTPHeaderField: "TomTom-Api-Version")
        request.setValue("incidents(type,geometry(type,coordinates),properties(id,events(description,code,iconCategory),delayInSeconds,iconCategory,magnitudeOfDelay,roadNumbers,startTime,endTime,numberOfReports,lastReportTime,probabilityOfOccurrence))",
                         forHTTPHeaderField: "Attributes")
        request.setValue("pl-PL", forHTTPHeaderField: "Accept-Language")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await Self.incidentsOffScreenThread(from: try await load(request))
    }

    @concurrent private static func flowData(from data: Data) async throws -> FlowData {
        try JSONDecoder().decode(FlowResponse.self, from: data).flowSegmentData
    }

    @concurrent private static func incidentsOffScreenThread(from data: Data) async throws -> [TrafficIncident] {
        try decodeIncidents(data)
    }

    nonisolated static func decodeIncidents(_ data: Data, observedAt: Date = .now) throws -> [TrafficIncident] {
        guard !data.isEmpty else { return [] }
        let features = try JSONDecoder().decode(IncidentResponse.self, from: data).incidents
        return features.compactMap { feature in
            let points = feature.geometry.points
            guard !points.isEmpty else { return nil }
            let category = TrafficIncidentCategory(tomTomValue: feature.properties.iconCategory)
            let events = (feature.properties.events ?? []).map {
                RoadEventDetail(code: $0.code, description: $0.description,
                                category: TrafficIncidentCategory(tomTomValue: $0.iconCategory))
            }
            let description = events.compactMap(\.description)
                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? category.mapLabel
            // Accept explicit symbolic causes only; do not infer police from descriptions
            // or interpret REST alert codes as SDK CauseCode values.
            let cause = ([feature.properties.iconCategory] + (feature.properties.events ?? []).map(\.iconCategory))
                .compactMap { $0.flatMap(RoadEventCause.init(rawValue:)) }.first { $0 != .other }
            let startsAt = Self.parseTimestamp(feature.properties.startTime)
            let expiresAt = Self.parseTimestamp(feature.properties.endTime)
            guard startsAt.map({ $0 <= observedAt }) ?? true,
                  expiresAt.map({ $0 > observedAt }) ?? true else { return nil }
            let providerID = feature.properties.id?.trimmingCharacters(in: .whitespacesAndNewlines)
            let incidentID = (providerID?.isEmpty == false ? providerID : nil)
                ?? Self.fallbackIncidentID(category: category, points: points)
            return TrafficIncident(id: incidentID,
                                   description: description, coordinate: points[0],
                                   delaySeconds: feature.properties.delayInSeconds,
                                   category: category,
                                   severity: TrafficIncidentSeverity(tomTomValue: feature.properties.magnitudeOfDelay),
                                   geometry: points, roadNumbers: feature.properties.roadNumbers ?? [], observedAt: observedAt,
                                   cause: cause, events: events, startsAt: startsAt, expiresAt: expiresAt,
                                   community: RoadEventCommunity(numberOfReports: feature.properties.numberOfReports,
                                       lastReportAt: Self.parseTimestamp(feature.properties.lastReportTime),
                                       probabilityOfOccurrence: feature.properties.probabilityOfOccurrence))
        }
    }

    /// Creating a formatter costs far more than parsing a date, and one response has
    /// hundreds of dates. A formatter may be read from several threads once configured.
    nonisolated(unsafe) private static let timestampFormatter = ISO8601DateFormatter()
    nonisolated(unsafe) private static let fractionalTimestampFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated private static func parseTimestamp(_ value: String?) -> Date? {
        guard let value else { return nil }
        return (value.contains(".") ? fractionalTimestampFormatter : timestampFormatter).date(from: value)
    }

    nonisolated private static func fallbackIncidentID(category: TrafficIncidentCategory,
                                            points: [Coordinate]) -> String {
        let endpoints = [points.first!, points.last!].sorted {
            if $0.latitude != $1.latitude { return $0.latitude < $1.latitude }
            return $0.longitude < $1.longitude
        }
        let first = endpoints[0]
        let last = endpoints[1]
        let firstLatitude = Int((first.latitude * 10_000).rounded())
        let firstLongitude = Int((first.longitude * 10_000).rounded())
        let lastLatitude = Int((last.latitude * 10_000).rounded())
        let lastLongitude = Int((last.longitude * 10_000).rounded())
        return "tomtom-anonymous-\(category.rawValue)-\(firstLatitude)-\(firstLongitude)-\(lastLatitude)-\(lastLongitude)"
    }

    private func load(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        return try await load(request)
    }

    private func load(_ request: URLRequest) async throws -> Data {
        try await TrafficHTTPTransport.shared.data(for: request)
    }

    nonisolated private struct FlowResponse: Decodable { let flowSegmentData: FlowData }
    nonisolated private struct FlowData: Decodable {
        let frc: String?
        let currentSpeed: Int
        let freeFlowSpeed: Int
        let confidence: Double?
        let roadClosure: Bool?
        let coordinates: FlowCoordinates?
    }
    nonisolated private struct FlowCoordinates: Decodable { let coordinate: [FlowPoint] }
    nonisolated private struct FlowPoint: Decodable { let latitude: Double; let longitude: Double }
    nonisolated private struct IncidentResponse: Decodable { let incidents: [IncidentFeature] }
    nonisolated private struct IncidentFeature: Decodable { let geometry: IncidentGeometry; let properties: IncidentProperties }
    nonisolated private struct IncidentGeometry: Decodable {
        let points: [Coordinate]

        private enum CodingKeys: String, CodingKey { case type, coordinates }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            // One incident with an unexpected shape must not discard the whole response.
            let positions: [[Double]]?
            switch try container.decode(String.self, forKey: .type) {
            case "Point": positions = (try? container.decode([Double].self, forKey: .coordinates)).map { [$0] }
            case "LineString", "MultiPoint": positions = try? container.decode([[Double]].self, forKey: .coordinates)
            case "MultiLineString", "Polygon":
                positions = (try? container.decode([[[Double]]].self, forKey: .coordinates))?.flatMap { $0 }
            default: positions = nil
            }
            points = (positions ?? []).compactMap {
                $0.count >= 2 ? Coordinate(latitude: $0[1], longitude: $0[0]) : nil
            }
        }
    }
    nonisolated private struct IncidentProperties: Decodable {
        let id: String?
        let events: [IncidentEvent]?
        let delayInSeconds: Int?
        let iconCategory: String?
        let magnitudeOfDelay: String?
        let roadNumbers: [String]?
        let startTime: String?
        let endTime: String?
        let numberOfReports: Int?
        let lastReportTime: String?
        let probabilityOfOccurrence: String?

        private enum CodingKeys: String, CodingKey {
            case id, events, delayInSeconds, iconCategory, magnitudeOfDelay, roadNumbers
            case startTime, endTime, numberOfReports, lastReportTime, probabilityOfOccurrence
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            startTime = try container.decodeIfPresent(String.self, forKey: .startTime)
            endTime = try container.decodeIfPresent(String.self, forKey: .endTime)
            numberOfReports = try container.decodeIfPresent(Int.self, forKey: .numberOfReports)
            lastReportTime = try container.decodeIfPresent(String.self, forKey: .lastReportTime)
            probabilityOfOccurrence = try container.decodeIfPresent(String.self, forKey: .probabilityOfOccurrence)
            roadNumbers = try container.decodeIfPresent([String].self, forKey: .roadNumbers)
            id = try container.decodeIfPresent(String.self, forKey: .id)
            events = try container.decodeIfPresent([IncidentEvent].self, forKey: .events)
            delayInSeconds = try container.decodeIfPresent(Int.self, forKey: .delayInSeconds)
            iconCategory = (try? container.decode(String.self, forKey: .iconCategory))
                ?? (try? container.decode(Int.self, forKey: .iconCategory)).map(String.init)
            magnitudeOfDelay = (try? container.decode(String.self, forKey: .magnitudeOfDelay))
                ?? (try? container.decode(Int.self, forKey: .magnitudeOfDelay)).map(String.init)
        }
    }
    nonisolated private struct IncidentEvent: Decodable {
        let description: String?
        let code: Int?
        let iconCategory: String?

        private enum CodingKeys: String, CodingKey { case description, code, iconCategory }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            description = try container.decodeIfPresent(String.self, forKey: .description)
            code = try container.decodeIfPresent(Int.self, forKey: .code)
            iconCategory = (try? container.decode(String.self, forKey: .iconCategory))
                ?? (try? container.decode(Int.self, forKey: .iconCategory)).map(String.init)
        }
    }
}

/// Injected at build time from the ignored local configuration file.
/// Client-side credentials are included in the app bundle, not in tracked sources.
enum TrafficCredential {
    static func read() -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "TomTomAPIKey") as? String else {
            return nil
        }
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.contains("$(") else { return nil }
        return key
    }
}
