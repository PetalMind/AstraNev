import Foundation

actor ValhallaRequestGate {
    static let shared = ValhallaRequestGate()
    // The public OpenStreetMap.de service documents a one-request-per-second limit.
    private let publicServerHost = "valhalla1.openstreetmap.de"
    private let publicServerMinimumInterval: TimeInterval = 1.1
    private var nextRequestDateByHost: [String: Date] = [:]
    private var priorityWaitersByHost: [String: Int] = [:]

    func waitUntilAllowed(for endpoint: URL, priority: Bool = false) async throws {
        let host = endpoint.host?.lowercased() ?? endpoint.absoluteString
        let interval = host == publicServerHost ? publicServerMinimumInterval : 0
        guard interval > 0 else { return }
        if priority { priorityWaitersByHost[host, default: 0] += 1 }
        defer { if priority { priorityWaitersByHost[host, default: 0] -= 1 } }
        while true {
            try RoadRoutingContext.checkCancellation()
            if !priority && priorityWaitersByHost[host, default: 0] > 0 {
                try await Task.sleep(nanoseconds: 100_000_000)
                continue
            }
            let now = Date()
            let nextRequestDate = nextRequestDateByHost[host] ?? .distantPast
            guard nextRequestDate > now else {
                nextRequestDateByHost[host] = now.addingTimeInterval(interval)
                return
            }
            let delay = nextRequestDate.timeIntervalSince(now)
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
    }
}

enum RoutingError: LocalizedError {
    case invalidEndpoint, server(Int), invalidResponse, network
    var errorDescription: String? {
        switch self {
        case .invalidEndpoint: "Nieprawidłowy adres serwera tras."
        case .server(let code): "Serwer tras zwrócił błąd HTTP \(code)."
        case .invalidResponse: "Serwer tras zwrócił nieprawidłową trasę."
        case .network: "Nie można połączyć się z serwerem tras. Sprawdź dostęp do internetu i spróbuj ponownie."
        }
    }
}

struct ValhallaRouteProvider: AdvancedRouteProvider {
    let endpoint: URL
    private let routeTransport: (URLRequest) async throws -> (Data, URLResponse)

    init(endpoint: URL, routeTransport: @escaping (URLRequest) async throws -> (Data, URLResponse) = RoadRoutingContext.data(for:)) {
        self.endpoint = endpoint
        self.routeTransport = routeTransport
    }

    func calculateRoutes(from: Coordinate, to: Coordinate, mode: TransportMode) async throws -> [NavigationRoute] {
        try await calculateRoutes(from: from, to: to, through: [], mode: mode,
                                  preferences: RoutingPreferences(), avoiding: [])
    }

    /// One real route for a search row. Keep the normal access/profile/offline
    /// contract, without alternate routes or supplementary profile requests.
    func searchRouteEstimate(from: Coordinate, to: Coordinate, mode: TransportMode,
                             preferences: RoutingPreferences) async throws -> SearchRouteEstimate? {
        try RoadRoutingContext.checkCancellation()
        var request = try makeRouteRequest(from: from, to: to, through: [], mode: mode,
                                           preferences: preferences, avoiding: [])
        guard let body = request.httpBody,
              var payload = try JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            throw RoutingError.invalidResponse
        }
        payload["alternates"] = 0
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        request.timeoutInterval = 6
        let (data, _) = try await routeData(for: request, mode: mode)
        try RoadRoutingContext.checkCancellation()
        let response = try JSONDecoder().decode(SearchEstimateResponse.self, from: data)
        guard let metric = RoutedTravelMetrics(time: response.trip.summary.time,
            distance: response.trip.summary.length * 1_000) else { throw RoutingError.invalidResponse }
        return SearchRouteEstimate(travelTime: metric.time, distanceMeters: metric.distance)
    }

    func walkingCosts(from source: Coordinate, to targets: [Coordinate]) async throws -> [WalkingRouteCost?] {
        guard endpoint.scheme == "https", !targets.isEmpty else { throw RoutingError.invalidEndpoint }
        var request = URLRequest(url: endpoint.appendingPathComponent("sources_to_targets"))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("NaviAstra", forHTTPHeaderField: "X-Client-Id")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "sources": [["lat": source.latitude, "lon": source.longitude]],
            "targets": targets.map { ["lat": $0.latitude, "lon": $0.longitude] },
            "costing": "pedestrian",
            "units": "kilometers",
            "verbose": false,
            "shape_format": "polyline6"
        ])
        try await ValhallaRequestGate.shared.waitUntilAllowed(for: endpoint)
        let (data, response) = try await RoadRoutingContext.data(for: request)
        try ValhallaServices.validate(data: data, response: response)
        guard let result = try? JSONDecoder().decode(MatrixResponse.self, from: data) else { throw RoutingError.invalidResponse }
        let matrix = result.sourcesToTargets
        guard let durations = matrix.durations.first, durations.count == targets.count,
              let distances = matrix.distances.first, distances.count == targets.count else {
            throw RoutingError.invalidResponse
        }
        let shapes = matrix.shapes?.first
        return targets.indices.map { index in
            guard let duration = durations[index], let distanceKilometers = distances[index],
                  duration.isFinite, duration >= 0, distanceKilometers.isFinite, distanceKilometers >= 0 else { return nil }
            let encodedShape: String?
            if let shapes, shapes.indices.contains(index) { encodedShape = shapes[index] }
            else { encodedShape = nil }
            let coordinates = encodedShape.flatMap { shape in
                let points = Polyline6.decode(shape)
                return points.count > 1 ? points : nil
            }
            return WalkingRouteCost(duration: duration, distance: distanceKilometers * 1_000,
                                    coordinates: coordinates)
        }
    }

    func calculateRoutes(from: Coordinate, to: Coordinate, through: [Coordinate], mode: TransportMode,
                         preferences: RoutingPreferences, avoiding: [Coordinate]) async throws -> [NavigationRoute] {
        func primaryRoute(includeNearbyRoads: Bool) async throws -> (Data, Bool) {
            let request = try makeRouteRequest(from: from, to: to, through: through, mode: mode,
                preferences: preferences, avoiding: avoiding, personalHints: RoadRoutingContext.personalRoutingHints,
                includeNearbyRoads: includeNearbyRoads)
            return try await routeData(for: request, mode: mode)
        }
        let (data, offline): (Data, Bool)
        do {
            (data, offline) = try await primaryRoute(includeNearbyRoads: false)
        } catch let failure as ValhallaServerError where failure.canRetryWithNearbyRoads {
            try RoadRoutingContext.checkCancellation()
            (data, offline) = try await primaryRoute(includeNearbyRoads: true)
        }
        try RoadRoutingContext.checkCancellation()
        let costing = preferences.advanced.costing(for: mode)
        var routes = try await Self.routes(from: data, endpoint: endpoint, mode: mode, costing: costing, offline: offline)
        guard mode == .car else { return routes }
        let preference = preferences.advanced.effectiveRoutePreference
        if preference == .personalized && RoadRoutingContext.allowsPersonalization {
            await DrivingLearningEngine.shared.waitForInitialProfile()
            try RoadRoutingContext.checkCancellation()
        }
        var familiarCandidateIDs: Set<UUID> = []
        var optionalRequests: [(request: URLRequest, familiar: Bool)] = []
        if !preferences.evPlanningEnabled, !RoadRoutingContext.personalRoutingHints, !RoadRoutingContext.recoveringPolygonLimit,
           RoadRoutingContext.congestionAvoidancePolygons.isEmpty {
            if preference == .personalized, RoadRoutingContext.allowsPersonalization, through.isEmpty {
                let hints = DrivingLearningEngine.shared.candidateHints(from: from, to: to,
                    context: DrivingPreferenceContext(date: RoadRoutingContext.preferenceDate ?? Date()), baseline: routes.first)
                // Keep one request for a distinct comfort profile when available.
                for points in hints.prefix(1) {
                    let request = try makeRouteRequest(from: from, to: to, through: points, mode: mode,
                        preferences: preferences, avoiding: avoiding, personalHints: true)
                    optionalRequests.append((request, true))
                }
            }
            // Offline graph calculations can be expensive and may not support
            // interruption. The online budget must never start a local fallback.
            if !offline, ["auto", "bus", "truck", "taxi"].contains(costing) {
                for profile in ValhallaRouteCandidateCosting.profiles(for: preference) {
                    let request = try makeRouteRequest(from: from, to: to, through: through, mode: mode,
                        preferences: preferences, avoiding: avoiding, candidateCosting: profile)
                    optionalRequests.append((request, false))
                }
            }
        }
        // After leaving the route the driver needs a new instruction, not a wider choice.
        // The primary request already asks for alternatives; keep at most the learned path.
        let isRerouting = RoadRoutingContext.isRerouting
        let candidates = isRerouting ? Array(optionalRequests.filter(\.familiar).prefix(1))
            : Array(optionalRequests.prefix(Self.maximumSupplementaryRequests))
        let deadline = ProcessInfo.processInfo.systemUptime
            + (isRerouting ? Self.rerouteSupplementaryBudget : Self.supplementarySearchBudget)
        for candidate in candidates {
            try RoadRoutingContext.checkCancellation()
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining >= 0.25 else { break }
            do {
                let alternatives = try await supplementaryRoutes(for: candidate.request, mode: mode,
                    costing: costing, budget: remaining, offline: offline)
                routes.append(contentsOf: alternatives)
                if candidate.familiar { familiarCandidateIDs.formUnion(alternatives.map(\.id)) }
            } catch {
                try RoadRoutingContext.checkCancellation()
                // Optional searches cannot replace a valid ordinary plan with an error.
            }
        }
        routes = try RoadRoutingContext.routesAvoidingExclusions(routes)
        let ranked = RoadRoutingContext.allowsPersonalization
            ? DrivingLearningEngine.shared.ranked(routes, preference: preference,
                date: RoadRoutingContext.preferenceDate ?? Date())
            : RouteScoringEngine.ranked(routes, preference: preference)
        return RouteSimilarity.diverse(ranked, preserving: familiarCandidateIDs)
    }

    static let maximumSupplementaryRequests = 2
    static let supplementarySearchBudget: TimeInterval = 6
    static let rerouteSupplementaryBudget: TimeInterval = 2

    /// Building the request separately keeps every candidate on the same access,
    /// vehicle, waypoint, closure and planning-time contract. No recursive search.
    func makeRouteRequest(from: Coordinate, to: Coordinate, through: [Coordinate], mode: TransportMode,
                          preferences: RoutingPreferences, avoiding: [Coordinate], personalHints: Bool = false,
                          candidateCosting: ValhallaRouteCandidateCosting? = nil,
                          includeNearbyRoads: Bool = false) throws -> URLRequest {
        guard endpoint.scheme == "https" else { throw RoutingError.invalidEndpoint }
        guard mode != .transit else { throw RoutingError.invalidEndpoint }
        var request = URLRequest(url: endpoint.appendingPathComponent("route"))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("NaviAstra", forHTTPHeaderField: "X-Client-Id")
        var locations: [[String: Any]] = ([from] + through + [to]).map { ["lat": $0.latitude, "lon": $0.longitude] }
        if includeNearbyRoads {
            // Let Valhalla consider other eligible edges within 50 m of the same points.
            for index in locations.indices { locations[index]["radius"] = 50 }
        }
        if let heading = RoadRoutingContext.heading, (0..<360).contains(heading) {
            locations[0]["heading"] = Int(heading.rounded()) % 360
            locations[0]["heading_tolerance"] = 45
        }
        if personalHints, !through.isEmpty {
            for index in 1..<(locations.count - 1) { locations[index]["type"] = "via" }
        }
        var payload: [String: Any] = [
            "locations": locations,
            "costing": preferences.advanced.costing(for: mode),
            "units": "kilometers",
            "language": "pl-PL",
            "alternates": !includeNearbyRoads && through.isEmpty && RoadRoutingContext.congestionAvoidancePolygons.isEmpty ? 2 : 0,
            "turn_lanes": true,
            "roundabout_exits": true,
            "admin_crossings": true
        ]
        if !avoiding.isEmpty {
            payload["exclude_locations"] = avoiding.map { ["lat": $0.latitude, "lon": $0.longitude] }
        }
        try preferences.applyValhallaOptions(to: &payload, mode: mode)
        if mode == .car { candidateCosting?.apply(to: &payload, costing: preferences.advanced.costing(for: mode)) }
        if !includeNearbyRoads, through.isEmpty, (RoadRoutingContext.planningTime?.type ?? 0) == 0 {
            // Time-dependent A* returns only one path. For departure now, use
            // bidirectional A* to obtain alternatives while retaining date_time
            // for time-aware access checks and ETA calculation. Keep scheduled
            // departures/arrivals on their time-dependent algorithms.
            payload["prioritize_bidirectional"] = true
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return request
    }

    private func supplementaryRoutes(for request: URLRequest, mode: TransportMode, costing: String,
                                     budget: TimeInterval, offline: Bool) async throws -> [NavigationRoute] {
        var request = request
        request.timeoutInterval = min(request.timeoutInterval, budget)
        let operation = Task {
            let data: Data
            if offline {
                data = try await routeData(for: request, mode: mode).0
            } else {
                try await ValhallaRequestGate.shared.waitUntilAllowed(for: endpoint)
                let result = try await routeTransport(request)
                try ValhallaServices.validate(data: result.0, response: result.1)
                data = result.0
            }
            try RoadRoutingContext.checkCancellation()
            return try await Self.routes(from: data, endpoint: endpoint, mode: mode, costing: costing, offline: offline)
        }
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(budget)) }
            catch { return }
            operation.cancel()
        }
        defer { timeout.cancel() }
        return try await withTaskCancellationHandler {
            try await operation.value
        } onCancel: {
            operation.cancel()
        }
    }

    private func routeData(for request: URLRequest, mode: TransportMode) async throws -> (Data, Bool) {
        #if os(iOS)
        let store = OfflineRoutingStore.shared
        if store.preferOffline || (store.networkUnavailable && store.activePack != nil) {
            guard let body = request.httpBody else { throw RoutingError.invalidResponse }
            return (try await OfflineRoutingEngine.shared.route(request: body, pack: store.activePack, mode: mode), true)
        }
        #endif
        do {
            try await ValhallaRequestGate.shared.waitUntilAllowed(for: endpoint)
            let (data, response) = try await routeTransport(request)
            try ValhallaServices.validate(data: data, response: response)
            return (data, false)
        } catch {
            try RoadRoutingContext.checkCancellation()
            #if os(iOS)
            let connectionErrors: [URLError.Code] = [.notConnectedToInternet, .networkConnectionLost,
                .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .timedOut]
            if let failure = error as? URLError, connectionErrors.contains(failure.code), let pack = store.activePack {
                try RoadRoutingContext.checkCancellation()
                guard let body = request.httpBody else { throw RoutingError.invalidResponse }
                return (try await OfflineRoutingEngine.shared.route(request: body, pack: pack, mode: mode), true)
            }
            #endif
            if error is URLError { throw RoutingError.network }
            throw error
        }
    }

    func decodeRoutes(_ data: Data, mode: TransportMode, costing: String, offline: Bool = false) throws -> [NavigationRoute] {
        try Self.decodedRoutes(data, endpoint: endpoint, costing: costing, offline: offline)
    }

    /// A long route carries megabytes of JSON and tens of thousands of points. Decoding it
    /// on the main actor would freeze the map exactly when a reroute is being calculated.
    @concurrent private static func routes(from data: Data, endpoint: URL, mode: TransportMode,
                                           costing: String, offline: Bool) async throws -> [NavigationRoute] {
        let routes = try decodedRoutes(data, endpoint: endpoint, costing: costing, offline: offline)
        try RoadRoutingContext.checkCancellation()
        return routes
    }

    nonisolated private static func decodedRoutes(_ data: Data, endpoint: URL, costing: String,
                                                  offline: Bool) throws -> [NavigationRoute] {
        guard let result = try? JSONDecoder().decode(Response.self, from: data) else { throw RoutingError.invalidResponse }
        let trips = [result.trip] + (result.alternates ?? []).map(\.trip)
        let routes = trips.compactMap { trip -> NavigationRoute? in
            let legs = trip.legs
            var coordinates: [Coordinate] = []
            var maneuvers: [Maneuver] = []
            var travelSegments: [RouteTravelSegment] = []
            var legStart = 0.0
            for leg in legs {
                let legCoordinates = Polyline6.decode(leg.shape)
                guard legCoordinates.count > 1,
                      leg.maneuvers.allSatisfy({ turn in
                          legCoordinates.indices.contains(turn.beginShapeIndex) &&
                          (turn.endShapeIndex.map { $0 >= turn.beginShapeIndex && legCoordinates.indices.contains($0) } ?? true)
                      }) else { return nil }
                // Adjacent legs share their boundary point. Dropping an unrelated first
                // point silently draws a fictitious connection and shifts all maneuvers.
                if let previous = coordinates.last,
                   previous.distance(to: legCoordinates[0]) > 2 { return nil }
                let offset = max(0, coordinates.count - (coordinates.isEmpty ? 0 : 1))
                coordinates.append(contentsOf: coordinates.isEmpty ? legCoordinates : Array(legCoordinates.dropFirst()))
                var cumulative = [0.0]
                for pair in zip(legCoordinates, legCoordinates.dropFirst()) {
                    cumulative.append(cumulative.last! + pair.0.distance(to: pair.1))
                }
                for turn in leg.maneuvers {
                    guard let endIndex = turn.endShapeIndex, let time = turn.time,
                          turn.beginShapeIndex >= 0, endIndex < cumulative.count,
                          endIndex > turn.beginShapeIndex, time.isFinite, time >= 0 else { continue }
                    travelSegments.append(RouteTravelSegment(
                        startDistance: legStart + cumulative[turn.beginShapeIndex],
                        endDistance: legStart + cumulative[endIndex], duration: time))
                }
                legStart += cumulative.last ?? 0
                var roundabouts: [Int: RoundaboutGuidance] = [:]
                for index in leg.maneuvers.indices where leg.maneuvers[index].type == 26 {
                    let next = index + 1
                    guard leg.maneuvers.indices.contains(next), leg.maneuvers[next].type == 27 else { continue }
                    let entry = leg.maneuvers[index]
                    let exit = leg.maneuvers[next]
                    let guidance = RoundaboutGeometry.guidance(
                        coordinates: legCoordinates, entry: entry.beginShapeIndex,
                        exit: exit.beginShapeIndex, exitEnd: exit.endShapeIndex ?? exit.beginShapeIndex,
                        incomingBearing: entry.bearingBefore, outgoingBearing: exit.bearingAfter,
                        exitCount: entry.roundaboutExitCount ?? exit.roundaboutExitCount)
                    roundabouts[index] = guidance
                    roundabouts[next] = guidance
                }
                maneuvers += leg.maneuvers.enumerated().map { index, turn in
                    Maneuver(shapeIndex: min(coordinates.count - 1, offset + turn.beginShapeIndex),
                             instruction: turn.instruction, type: turn.type,
                             streetNames: turn.streetNames,
                             lanes: turn.lanes.enumerated().map { index, lane in
                                 lane.guidance(id: index)
                             },
                             exitNumber: turn.sign?.exitNumber,
                             exitRoad: turn.sign?.exitRoad,
                             exitToward: turn.sign?.exitToward,
                             roundabout: roundabouts[index] ?? (turn.type == 26 || turn.type == 27
                                ? RoundaboutGuidance(exitCount: turn.roundaboutExitCount.flatMap { $0 > 0 ? $0 : nil }) : nil),
                             information: turn.information)
                }
            }
            guard coordinates.count > 1, trip.summary.length.isFinite, trip.summary.length > 0,
                  trip.summary.time.isFinite, trip.summary.time >= 0 else { return nil }
            return NavigationRoute(coordinates: coordinates, distance: trip.summary.length * 1000,
                                   expectedTravelTime: trip.summary.time, maneuvers: maneuvers, journey: nil,
                                   travelSegments: travelSegments,
                                   information: RouteInformation(toll: trip.summary.hasToll,
                                       highway: trip.summary.hasHighway, ferry: trip.summary.hasFerry,
                                       timeRestrictions: trip.summary.hasTimeRestrictions,
                                       warnings: trip.warnings?.compactMap(\.description) ?? [],
                                       countries: Array(Set(legs.flatMap { $0.admins?.compactMap(\.countryText) ?? [] })).sorted(),
                                       destinationSide: trip.locations?.last?.sideOfStreet,
                                       departureLocalTime: trip.locations?.first?.dateTime,
                                       arrivalLocalTime: trip.locations?.last?.dateTime,
                                       source: offline ? nil : RouteInformationSource(endpoint: endpoint, shapes: legs.map(\.shape),
                                                                      costing: costing, planningTime: RoadRoutingContext.planningTime)))
        }
        guard !routes.isEmpty else { throw RoutingError.invalidResponse }
        // Ranking belongs to the request path, which knows the driver preferences.
        return routes
    }

    func optimizedWaypointOrder(from: Coordinate, to: Coordinate, waypoints: [Destination], mode: TransportMode,
                                preferences: RoutingPreferences) async throws -> [Int] {
        guard endpoint.scheme == "https", mode == .car || mode == .walking || mode == .bicycle,
              waypoints.count >= 2 else { throw RoutingError.invalidEndpoint }
        var request = URLRequest(url: endpoint.appendingPathComponent("optimized_route"))
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("NaviAstra", forHTTPHeaderField: "X-Client-Id")
        var payload: [String: Any] = [
            "locations": ([from] + waypoints.map(\.coordinate) + [to]).map {
                ["lat": $0.latitude, "lon": $0.longitude]
            },
            "costing": preferences.advanced.costing(for: mode),
            "units": "kilometers",
            "language": "pl-PL"
        ]
        if mode == .car {
            var carOptions: [String: Any] = ["shortest": false, "maneuver_penalty": 12.0,
                                              "use_highways": preferences.avoidHighways ? 0.0 : 1.0,
                                              "use_living_streets": 0.0, "service_penalty": 30.0]
            if preferences.avoidTolls { carOptions["use_tolls"] = 0.0 }
            if preferences.avoidHighways { carOptions["use_highways"] = 0.0 }
            if preferences.avoidFerries { carOptions["use_ferry"] = 0.0 }
            if preferences.avoidUnpaved { carOptions["exclude_unpaved"] = true }
            if !carOptions.isEmpty { payload["costing_options"] = ["auto": carOptions] }
        }
        try preferences.applyValhallaOptions(to: &payload, mode: mode)
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        try await ValhallaRequestGate.shared.waitUntilAllowed(for: endpoint)
        let (data, response) = try await RoadRoutingContext.data(for: request)
        try ValhallaServices.validate(data: data, response: response)
        return try Self.decodeWaypointOrder(data, waypointCount: waypoints.count)
    }

    static func decodeWaypointOrder(_ data: Data, waypointCount: Int) throws -> [Int] {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw RoutingError.invalidResponse
        }
        let optimized = object["optimized_route"] as? [String: Any] ?? object
        guard let locations = ((object["trip"] as? [String: Any])?["locations"] as? [[String: Any]]) ??
                (optimized["locations"] as? [[String: Any]]) ??
                (object["locations"] as? [[String: Any]]) else { throw RoutingError.invalidResponse }
        let indexes = locations.compactMap { $0["original_index"] as? Int }
        guard indexes.count == waypointCount + 2, indexes.first == 0,
              indexes.last == waypointCount + 1,
              Set(indexes) == Set(0..<(waypointCount + 2)) else { throw RoutingError.invalidResponse }
        return indexes.dropFirst().dropLast().map { $0 - 1 }
    }

    private nonisolated struct Response: Decodable {
        let trip: Trip
        let alternates: [Alternate]?
    }
    private nonisolated struct SearchEstimateResponse: Decodable {
        let trip: SearchEstimateTrip
    }
    private nonisolated struct SearchEstimateTrip: Decodable {
        let summary: SearchEstimateSummary
    }
    private nonisolated struct SearchEstimateSummary: Decodable {
        let time: Double
        let length: Double
    }
    private nonisolated struct MatrixResponse: Decodable {
        let sourcesToTargets: WalkingMatrix

        private nonisolated enum CodingKeys: String, CodingKey { case sourcesToTargets = "sources_to_targets" }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let concise = try? container.decode(WalkingMatrix.self, forKey: .sourcesToTargets) {
                sourcesToTargets = concise
            } else {
                let rows = try container.decode([[WalkingMatrixCell]].self, forKey: .sourcesToTargets)
                sourcesToTargets = WalkingMatrix(
                    durations: rows.map { $0.map(\.time) },
                    distances: rows.map { $0.map(\.distance) },
                    shapes: rows.map { $0.map(\.shape) })
            }
        }
    }
    private nonisolated struct WalkingMatrix: Decodable {
        let durations: [[Double?]]
        let distances: [[Double?]]
        let shapes: [[String?]]?
    }
    private nonisolated struct WalkingMatrixCell: Decodable {
        let time: Double?
        let distance: Double?
        let shape: String?
    }
    private nonisolated struct Alternate: Decodable { let trip: Trip }
    private nonisolated struct Trip: Decodable {
        let summary: Summary
        let legs: [Leg]
        let warnings: [RouteWarning]?
        let locations: [RouteLocation]?
    }
    private nonisolated struct RouteWarning: Decodable { let description: String? }
    private nonisolated struct RouteLocation: Decodable {
        let sideOfStreet: String?
        let dateTime: String?
        nonisolated enum CodingKeys: String, CodingKey { case sideOfStreet = "side_of_street", dateTime = "date_time" }
    }
    private nonisolated struct Admin: Decodable {
        let countryText: String?
        nonisolated enum CodingKeys: String, CodingKey { case countryText = "country_text" }
    }
    private nonisolated struct Summary: Decodable {
        let length: Double
        let time: Double
        let hasToll: Bool?
        let hasHighway: Bool?
        let hasFerry: Bool?
        let hasTimeRestrictions: Bool?
        nonisolated enum CodingKeys: String, CodingKey {
            case length, time
            case hasToll = "has_toll", hasHighway = "has_highway", hasFerry = "has_ferry"
            case hasTimeRestrictions = "has_time_restrictions"
        }
    }
    private nonisolated struct Leg: Decodable { let shape: String; let maneuvers: [Turn]; let admins: [Admin]? }
    private nonisolated struct Turn: Decodable {
        let type: Int
        let instruction: String
        let streetNames: [String]
        let endShapeIndex: Int?
        let time: Double?
        let beginShapeIndex: Int
        let lanes: [Lane]
        let sign: Sign?
        let roundaboutExitCount: Int?
        let bearingBefore: Double?
        let bearingAfter: Double?
        let information: ManeuverInformation

        nonisolated enum CodingKeys: String, CodingKey {
            case type, instruction, lanes, streetNames = "street_names", turnLanes = "turn_lanes", sign
            case length, toll, highway, rough, gate, ferry
            case hasTimeRestrictions = "has_time_restrictions", beginStreetNames = "begin_street_names"
            case verbalAlert = "verbal_transition_alert_instruction", verbalBefore = "verbal_pre_transition_instruction"
            case verbalAfter = "verbal_post_transition_instruction", verbalSuccinct = "verbal_succinct_transition_instruction"
            case roundaboutExitCount = "roundabout_exit_count"
            case bearingBefore = "bearing_before", bearingAfter = "bearing_after"
            case beginShapeIndex = "begin_shape_index", endShapeIndex = "end_shape_index", time
        }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            type = try container.decode(Int.self, forKey: .type)
            instruction = try container.decode(String.self, forKey: .instruction)
            streetNames = (try? container.decode([String].self, forKey: .streetNames)) ?? []
            beginShapeIndex = try container.decode(Int.self, forKey: .beginShapeIndex)
            endShapeIndex = try container.decodeIfPresent(Int.self, forKey: .endShapeIndex)
            time = try container.decodeIfPresent(Double.self, forKey: .time)
            lanes = (try? container.decode([Lane].self, forKey: .lanes))
                ?? (try? container.decode([Lane].self, forKey: .turnLanes)) ?? []
            sign = try? container.decode(Sign.self, forKey: .sign)
            roundaboutExitCount = try? container.decode(Int.self, forKey: .roundaboutExitCount)
            bearingBefore = try? container.decode(Double.self, forKey: .bearingBefore)
            bearingAfter = try? container.decode(Double.self, forKey: .bearingAfter)
            let length = try? container.decode(Double.self, forKey: .length)
            information = ManeuverInformation(
                distanceMeters: length.flatMap { $0.isFinite && $0 >= 0 ? $0 * 1000 : nil },
                duration: time.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil },
                beginStreetNames: (try? container.decode([String].self, forKey: .beginStreetNames)) ?? [],
                exitNumbers: sign?.exitNumbers ?? [], exitRoads: sign?.exitRoads ?? [],
                exitDirections: sign?.exitDirections ?? [], exitNames: sign?.exitNames ?? [],
                toll: try? container.decode(Bool.self, forKey: .toll),
                highway: try? container.decode(Bool.self, forKey: .highway),
                rough: try? container.decode(Bool.self, forKey: .rough),
                gate: try? container.decode(Bool.self, forKey: .gate),
                ferry: try? container.decode(Bool.self, forKey: .ferry),
                timeRestrictions: try? container.decode(Bool.self, forKey: .hasTimeRestrictions),
                verbalAlert: try? container.decode(String.self, forKey: .verbalAlert),
                verbalBefore: try? container.decode(String.self, forKey: .verbalBefore),
                verbalAfter: try? container.decode(String.self, forKey: .verbalAfter),
                verbalSuccinct: try? container.decode(String.self, forKey: .verbalSuccinct))
        }
    }
    private nonisolated struct Lane: Decodable {
        let indications: [String]
        let valid: Bool?
        let active: Bool?
        let validIndications: [String]
        let activeIndications: [String]

        nonisolated enum CodingKeys: String, CodingKey { case indications, directions, valid, active }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let mask = try? container.decode(Int.self, forKey: .directions) {
                indications = Self.directionNames(for: mask)
            } else if let values = try? container.decode([String].self, forKey: .directions) {
                indications = values
            } else if let mask = try? container.decode(Int.self, forKey: .indications) {
                indications = Self.directionNames(for: mask)
            } else {
                indications = (try? container.decode([String].self, forKey: .indications)) ?? []
            }

            let validSelection = Self.decodeSelection(from: container, forKey: .valid,
                                                      indications: indications)
            let activeSelection = Self.decodeSelection(from: container, forKey: .active,
                                                       indications: indications)
            valid = validSelection.flag
            active = activeSelection.flag
            validIndications = validSelection.indications
            activeIndications = activeSelection.indications
        }

        func guidance(id: Int) -> TurnLaneGuidance {
            let isActive = active ?? false
            let isValid = valid ?? isActive
            let resolvedValidIndications: [String]
            if !validIndications.isEmpty {
                resolvedValidIndications = validIndications
            } else if valid == true {
                resolvedValidIndications = indications
            } else if valid == nil, isActive {
                resolvedValidIndications = activeIndications.isEmpty ? indications : activeIndications
            } else {
                resolvedValidIndications = []
            }
            return TurnLaneGuidance(
                id: id,
                indications: indications,
                valid: isValid,
                active: isActive,
                validIndications: resolvedValidIndications,
                activeIndications: activeIndications.isEmpty && isActive ? indications : activeIndications)
        }

        private static let directionBits: [(mask: Int, name: String)] = [
            (4, "sharp_left"),
            (8, "left"),
            (16, "slight_left"),
            (2, "through"),
            (32, "slight_right"),
            (64, "right"),
            (128, "sharp_right"),
            (256, "reverse"),
            (512, "merge_left"),
            (1024, "merge_right")
        ]

        private static func directionNames(for mask: Int) -> [String] {
            if mask == 1 { return ["none"] }
            return directionBits.compactMap { mask & $0.mask != 0 ? $0.name : nil }
        }

        private static func decodeSelection(
            from container: KeyedDecodingContainer<CodingKeys>,
            forKey key: CodingKeys,
            indications: [String]
        ) -> (flag: Bool?, indications: [String]) {
            if let mask = try? container.decode(Int.self, forKey: key) {
                return (mask != 0, directionNames(for: mask))
            }
            if let flag = try? container.decode(Bool.self, forKey: key) {
                return (flag, flag ? indications : [])
            }
            if let values = try? container.decode([String].self, forKey: key) {
                return (!values.isEmpty, values)
            }
            return (nil, [])
        }
    }
    private nonisolated struct Sign: Decodable {
        let exitNumber: String?
        let exitRoad: String?
        let exitToward: String?
        let exitNumbers: [String]
        let exitRoads: [String]
        let exitDirections: [String]
        let exitNames: [String]
        nonisolated enum CodingKeys: String, CodingKey {
            case exitNameElements = "exit_name_elements"
            case exitNumberElements = "exit_number_elements"
            case exitBranchElements = "exit_branch_elements"
            case exitTowardElements = "exit_toward_elements"
        }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            exitNumbers = (try? container.decode([SignElement].self, forKey: .exitNumberElements).map(\.text)) ?? []
            exitRoads = (try? container.decode([SignElement].self, forKey: .exitBranchElements).map(\.text)) ?? []
            exitDirections = (try? container.decode([SignElement].self, forKey: .exitTowardElements).map(\.text)) ?? []
            exitNames = (try? container.decode([SignElement].self, forKey: .exitNameElements).map(\.text)) ?? []
            exitNumber = exitNumbers.first
            exitRoad = exitRoads.first
            exitToward = exitDirections.first
        }
    }
    private nonisolated struct SignElement: Decodable { let text: String }
}

nonisolated enum Polyline6 {
    static func decode(_ encoded: String) -> [Coordinate] {
        let bytes = Array(encoded.utf8)
        var index = 0, latitude = 0, longitude = 0
        var points: [Coordinate] = []
        func value() -> Int? {
            var result = 0, shift = 0
            while index < bytes.count && shift < 35 {
                let byte = Int(bytes[index]) - 63
                index += 1
                guard (0...63).contains(byte) else { return nil }
                result |= (byte & 31) << shift
                if byte < 32 { return result & 1 == 1 ? ~(result >> 1) : result >> 1 }
                shift += 5
            }
            return nil
        }
        while index < bytes.count {
            guard let lat = value(), let lon = value() else { return [] }
            latitude += lat; longitude += lon
            guard (-90_000_000...90_000_000).contains(latitude),
                  (-180_000_000...180_000_000).contains(longitude) else { return [] }
            points.append(Coordinate(latitude: Double(latitude) / 1_000_000, longitude: Double(longitude) / 1_000_000))
        }
        return points
    }
}
