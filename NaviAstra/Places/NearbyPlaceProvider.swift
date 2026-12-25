import Foundation
import MapKit

enum NearbyPlaceCategory: String, CaseIterable, Identifiable {
    case fuel, food, parking, charging, restArea, parcels

    var id: Self { self }
    var title: String {
        switch self {
        case .fuel: "Stacje paliw"
        case .food: "Jedzenie"
        case .parking: "Parkingi"
        case .charging: "Ładowarki EV"
        case .restArea: "MOP"
        case .parcels: "Paczkomaty i punkty odbioru"
        }
    }
    var markerKind: PlacePOIMapMarkerKind {
        switch self {
        case .fuel: .fuel
        case .food: .food
        case .parking: .parking
        case .charging: .charging
        case .restArea: .parking
        case .parcels: .parcels
        }
    }
    var symbol: String { self == .restArea ? "cup.and.saucer.fill" : markerKind.symbolName }
    var fallbackName: String {
        switch self {
        case .fuel: "Stacja paliw"
        case .food: "Miejsce gastronomiczne"
        case .parking: "Parking"
        case .charging: "Stacja ładowania"
        case .restArea: "Miejsce obsługi podróżnych"
        case .parcels: "Punkt odbioru przesyłek"
        }
    }

    fileprivate var overpassFilter: String {
        switch self {
        case .fuel: "[amenity=fuel]"
        case .food: "[amenity~\"restaurant|fast_food|cafe\"]"
        case .parking: "[amenity=parking]"
        case .charging: "[amenity=charging_station]"
        case .restArea: "[highway~\"^(services|rest_area)$\"]"
        case .parcels: "[amenity=parcel_locker]"
        }
    }
}

struct NearbyPlaceCandidate: Identifiable {
    var id: String
    var destination: Destination
    var category: NearbyPlaceCategory
    var distanceFromRoute: Double
    var osmCategory: String? = nil
    var distanceToRoute: Double = 0
    var brand: String? = nil
    var operatorName: String? = nil
    var openingHours: String? = nil
    var countryCode: String? = nil
    var timeZoneIdentifier: String? = nil
    var fuelTypes: [String] = []
    var chargingStation: ChargingStationCapabilities? = nil
    var providerID: String? = nil
    /// Opłata i dojście, gdy miejsce pochodzi z wyszukiwania parkingów przy celu.
    var parking: DestinationParkingOption? = nil

    var operatorOrBrand: String? {
        if category == .parcels { return operatorName ?? brand }
        return [operatorName, brand].compactMap { $0 }.first { $0 != destination.name }
    }

    @MainActor func openingHoursPresentation() async -> OpeningHoursPresentation? {
        guard let openingHours else { return nil }
        let resolvedTimeZoneIdentifier = self.timeZoneIdentifier
            ?? PlaceTimeZoneResolver.cachedIdentifier(for: destination.coordinate)
        guard let resolvedTimeZoneIdentifier else {
            return .unavailable(.timeZoneUnavailable)
        }
        return await PlaceOpeningHours(rawValue: openingHours,
                                       coordinate: destination.coordinate,
                                       countryCode: countryCode ?? PlaceTimeZoneResolver.cachedCountryCode(for: destination.coordinate),
                                       timeZoneIdentifier: resolvedTimeZoneIdentifier).presentation()
    }

    var isOpen24Hours: Bool {
        openingHours?.trimmingCharacters(in: .whitespacesAndNewlines) == "24/7"
    }
}

enum ChargingStationAvailability: String {
    case available, unavailable, unknown
}

struct ChargingStationCapabilities {
    let connectorTypes: [String]
    let maximumPowerKW: Double?
    let chargingPointCount: Int?
    let publicAccess: Bool?
    let availability: ChargingStationAvailability
    var connectorPowerKW: [String: Double] = [:]

    nonisolated static func normalizedConnector(_ value: String) -> String {
        let value = value.lowercased()
        return value == "type2_combo" ? "ccs" : value
    }

    /// A station-wide maximum cannot be assigned to a slower, different socket.
    func powerKW(for selectedConnectors: Set<String>) -> Double? {
        let supported = Set(connectorTypes.map(Self.normalizedConnector))
        let selected = Set(selectedConnectors.map(Self.normalizedConnector))
        let compatible = selected.isEmpty ? supported : supported.intersection(selected)
        guard !compatible.isEmpty else { return nil }
        let measured = connectorPowerKW.compactMap { connector, power -> Double? in
            compatible.contains(Self.normalizedConnector(connector)) && power.isFinite && power > 0 ? power : nil
        }.max()
        if let measured { return measured }
        // Legacy records and a single connector can safely share the station rating.
        guard compatible == supported else { return nil }
        return maximumPowerKW.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }
}

extension NearbyPlaceCandidate {
    init(parking option: DestinationParkingOption) {
        self.init(id: option.id, destination: option.destination, category: .parking,
                  distanceFromRoute: option.directDistance, osmCategory: "parking",
                  operatorName: option.destination.poi?.operatorName, openingHours: option.openingHours)
        parking = option
    }
}

struct RouteStopSuggestion: Identifiable {
    var candidate: NearbyPlaceCandidate
    var detourSeconds: TimeInterval?
    var travelTime: TimeInterval? = nil
    var travelDistance: Double? = nil
    var estimateStatus: TravelEstimateStatus = .calculating
    var id: String { candidate.id }
}

enum NearbyPlaceError: LocalizedError {
    case unavailable, invalidResponse
    var errorDescription: String? {
        switch self {
        case .unavailable: "Wyszukiwanie miejsc jest chwilowo niedostępne."
        case .invalidResponse: "Usługa miejsc zwróciła nieprawidłowe dane."
        }
    }
}

struct RoutePlaceSearchResult {
    var candidates: [NearbyPlaceCandidate]
    /// Parts of the route that could not be checked.
    var missing: [[Coordinate]] = []
}

struct OpenStreetMapNearbyPlaceProvider {
    private let endpoint = MapRoadPOIEndpoint.url

    func search(_ category: NearbyPlaceCategory, along route: [Coordinate], radius: Double = 900,
                resultLimit: Int = 25, maximumDuration: TimeInterval = 45,
                onPartial: ([NearbyPlaceCandidate]) -> Void = { _ in }) async throws -> RoutePlaceSearchResult {
        guard route.count > 1 else { throw NearbyPlaceError.invalidResponse }
        let result = try await RouteSearchCorridor.load(route, maximumDuration: maximumDuration) { part, duration in
            try await elements(category, in: RouteSearchCorridor.around(part, radius: radius), maximumDuration: duration)
        } onPartial: { found in
            onPartial(candidates(category, from: found, around: route[0], radius: radius,
                                 referenceRoute: route, resultLimit: resultLimit))
        }
        let places = candidates(category, from: result.values, around: route[0], radius: radius,
                                referenceRoute: route, resultLimit: resultLimit)
        await cacheDetails(of: places, from: result.values)
        return RoutePlaceSearchResult(candidates: places, missing: result.missing)
    }

    func search(_ category: NearbyPlaceCategory, around coordinate: Coordinate, radius: Double = 2_000,
                resultLimit: Int = 25) async throws -> [NearbyPlaceCandidate] {
        let found = try await elements(
            category, in: "around:\(Int(radius)),\(coordinate.latitude),\(coordinate.longitude)", maximumDuration: 6)
        let places = candidates(category, from: found, around: coordinate, radius: radius,
                                referenceRoute: nil, resultLimit: resultLimit)
        await cacheDetails(of: places, from: found)
        return places
    }

    private func elements(_ category: NearbyPlaceCategory, in area: String,
                          maximumDuration: TimeInterval) async throws -> [Element] {
        let selectors = category == .parcels ? ParcelPOI.Query().selectors(around: area)
            : "nwr\(category.overpassFilter)(\(area));"
        let query = "[out:json][timeout:10];\(selectors)out center tags;"
        var components = URLComponents()
        components.queryItems = [URLQueryItem(name: "data", value: query)]
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        let data: Data
        do {
            let (responseData, response) = try await OSMRequestTransport.shared.data(
                for: request, priority: true, maximumDuration: maximumDuration)
            guard let http = response as? HTTPURLResponse else { throw NearbyPlaceError.invalidResponse }
            guard (200...299).contains(http.statusCode) else { throw NearbyPlaceError.unavailable }
            data = responseData
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as NearbyPlaceError {
            throw error
        } catch {
            throw NearbyPlaceError.unavailable
        }
        let decoded: Response
        do { decoded = try await Self.decode(data) }
        catch { throw NearbyPlaceError.invalidResponse }

        try Task.checkCancellation()
        guard decoded.remark == nil else { throw NearbyPlaceError.unavailable }
        return decoded.elements
    }

    @concurrent private static func decode(_ data: Data) async throws -> Response {
        try JSONDecoder().decode(Response.self, from: data)
    }

    private func candidates(_ category: NearbyPlaceCategory, from elements: [Element], around center: Coordinate,
                            radius: Double, referenceRoute: [Coordinate]?, resultLimit: Int) -> [NearbyPlaceCandidate] {
        var found: [NearbyPlaceCandidate] = []
        // Neighbouring parts of the route overlap at their common end.
        var known = Set<String>()
        let geometry = referenceRoute.map { RouteProgressGeometry(coordinates: $0) }
        for element in elements {
            guard let coordinate = element.coordinate,
                  known.insert("\(element.type ?? "poi")-\(element.id)").inserted else { continue }
            let pathDistance: Double
            let routeDistance: Double
            if let geometry {
                guard let projection = geometry.nearestProjection(to: coordinate),
                      projection.distanceFromRoute <= radius else { continue }
                pathDistance = projection.alongRoute
                routeDistance = projection.distanceFromRoute
            } else {
                pathDistance = coordinate.distance(to: center)
                guard pathDistance <= radius else { continue }
                routeDistance = pathDistance
            }
            let tags = element.tags ?? [:]
            let name = ParcelPOI.name(tags: tags, fallback: category.fallbackName, includePickupServices: category == .parcels)
            let osmCategory = ParcelPOI.category(tags: tags, includePickupServices: category == .parcels) ?? tags["amenity"] ?? tags["shop"] ?? tags["tourism"]
            let brand = ParcelPOI.brand(tags: tags, includePickupServices: category == .parcels)
            let operatorName = ParcelPOI.operatorName(tags: tags, includePickupServices: category == .parcels)
            let id = "\(element.type ?? "poi")-\(element.id)"
            let poiMetadata = element.type.map {
                POIMetadata(provider: .openStreetMap, osmID: "\($0):\(element.id)",
                            category: osmCategory, brand: brand, operatorName: operatorName)
            }
            let destination = Destination(name: name, coordinate: coordinate,
                                          address: [tags["addr:street"], tags["addr:housenumber"]]
                                            .compactMap { $0 }.joined(separator: " ").nilIfEmpty,
                                          poi: poiMetadata)
            found.append(NearbyPlaceCandidate(id: id, destination: destination,
                                               category: category, distanceFromRoute: pathDistance,
                                               osmCategory: osmCategory,
                                               distanceToRoute: routeDistance,
                                               brand: brand,
                                               operatorName: operatorName,
                                               openingHours: ParcelPOI.openingHours(tags: tags, includePickupServices: category == .parcels),
                                               countryCode: Self.countryCode(from: tags),
                                               fuelTypes: category == .fuel ? Self.fuelTypes(from: tags) : [],
                                               chargingStation: category == .charging
                                                   ? Self.chargingCapabilities(from: tags) : nil))
        }
        let unique: [NearbyPlaceCandidate]
        if category == .charging, let geometry, resultLimit > 25 {
            unique = Self.distributedRouteCandidates(found, routeLength: geometry.length,
                                                     resultLimit: resultLimit)
        } else {
            var nearby: [NearbyPlaceCandidate] = []
            for candidate in found.sorted(by: { $0.distanceFromRoute < $1.distanceFromRoute }) {
                guard !nearby.contains(where: {
                    if category == .parcels { return $0.id == candidate.id }
                    return $0.destination.coordinate.distance(to: candidate.destination.coordinate) < 15
                        && $0.destination.name.caseInsensitiveCompare(candidate.destination.name) == .orderedSame
                        && $0.osmCategory == candidate.osmCategory
                }) else { continue }
                nearby.append(candidate)
                if nearby.count >= max(1, min(resultLimit, 1_000)) { break }
            }
            unique = nearby
        }
        return unique
    }

    /// Resolving opening hours must not delay publishing places or requesting travel times.
    private func cacheDetails(of places: [NearbyPlaceCandidate], from elements: [Element]) async {
        let namesByID = Dictionary(uniqueKeysWithValues: places.map { ($0.id, $0.destination.name) })
        await OpenStreetMapPlaceDetailsProvider.cacheSearchDetails(elements.compactMap { element in
            guard let type = element.type, let tags = element.tags,
                  let name = namesByID["\(type)-\(element.id)"] else { return nil }
            return (id: "\(type):\(element.id)", name: name, tags: tags)
        })
    }

    static func distributedRouteCandidates(_ candidates: [NearbyPlaceCandidate],
                                           routeLength: Double,
                                           resultLimit: Int) -> [NearbyPlaceCandidate] {
        let limit = max(1, min(resultLimit, 1_000))
        let bucketCount = min(100, max(1, (limit + 9) / 10))
        let candidatesPerBucket = (limit + bucketCount - 1) / bucketCount
        let length = routeLength.isFinite ? max(1, routeLength) : 1
        let ordered = candidates.sorted { lhs, rhs in
            func hasUsableChargingData(_ candidate: NearbyPlaceCandidate) -> Bool {
                guard let station = candidate.chargingStation else { return false }
                return station.availability != .unavailable && station.publicAccess != false
                    && (station.maximumPowerKW ?? 0) > 0 && !station.connectorTypes.isEmpty
            }
            let lhsUsable = hasUsableChargingData(lhs)
            let rhsUsable = hasUsableChargingData(rhs)
            if lhsUsable != rhsUsable { return lhsUsable }
            let lhsPower = lhs.chargingStation?.maximumPowerKW ?? 0
            let rhsPower = rhs.chargingStation?.maximumPowerKW ?? 0
            if lhsPower != rhsPower { return lhsPower > rhsPower }
            if lhs.distanceToRoute != rhs.distanceToRoute {
                return lhs.distanceToRoute < rhs.distanceToRoute
            }
            if lhs.distanceFromRoute != rhs.distanceFromRoute {
                return lhs.distanceFromRoute < rhs.distanceFromRoute
            }
            return lhs.id < rhs.id
        }

        var bucketCounts = Array(repeating: 0, count: bucketCount)
        var selected: [NearbyPlaceCandidate] = []
        for candidate in ordered {
            let progress = candidate.distanceFromRoute.isFinite
                ? min(length, max(0, candidate.distanceFromRoute)) : 0
            let bucket = min(bucketCount - 1, Int(progress / length * Double(bucketCount)))
            guard bucketCounts[bucket] < candidatesPerBucket,
                  !selected.contains(where: {
                      $0.destination.coordinate.distance(to: candidate.destination.coordinate) < 15
                  }) else { continue }
            selected.append(candidate)
            bucketCounts[bucket] += 1
            if selected.count >= limit { break }
        }
        return selected.sorted { $0.distanceFromRoute < $1.distanceFromRoute }
    }

    private static func fuelTypes(from tags: [String: String]) -> [String] {
        tags.compactMap { entry -> String? in
            let (key, value) = entry
            guard key.hasPrefix("fuel:"), value.lowercased() != "no" else { return nil }
            return String(key.dropFirst("fuel:".count))
        }.sorted()
    }

    private static func countryCode(from tags: [String: String]) -> String? {
        guard let value = tags["addr:country"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              value.count == 2, value.allSatisfy(\.isLetter) else { return nil }
        return value.lowercased()
    }

    static func chargingCapabilities(from tags: [String: String]) -> ChargingStationCapabilities {
        let connectors = Set(tags.compactMap { entry -> String? in
            let (key, value) = entry
            guard key.hasPrefix("socket:"), value != "no", value != "0",
                  !key.contains("output"), !key.contains("voltage"), !key.contains("current") else { return nil }
            let connector = key.split(separator: ":").dropFirst().first.map(String.init) ?? ""
            return connector.isEmpty ? nil : connector.lowercased()
        })
        func powers(_ value: String) -> [Double] {
                let pattern = #"[0-9]+(?:[.,][0-9]+)?"#
                guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
                let source = value.replacingOccurrences(of: ",", with: ".")
                let range = NSRange(source.startIndex..<source.endIndex, in: source)
                return expression.matches(in: source, range: range).compactMap { match in
                    guard let range = Range(match.range, in: source), let number = Double(source[range]) else { return nil }
                    return source.lowercased().contains("kw") ? number : number / 1_000
                }
        }
        let outputValues = tags.filter { $0.key.contains("output") || $0.key == "charging_station:output" }
            .values.flatMap(powers)
        var connectorPowers: [String: Double] = [:]
        for (key, value) in tags where key.hasPrefix("socket:") && key.hasSuffix(":output") {
            let parts = key.split(separator: ":")
            guard parts.count == 3,
                  let power = powers(value).filter({ $0 > 0 && $0 <= 1_000 }).max() else { continue }
            let connector = ChargingStationCapabilities.normalizedConnector(String(parts[1]))
            connectorPowers[connector] = max(connectorPowers[connector] ?? 0, power)
        }
        let maximumPower = outputValues.filter { $0 > 0 && $0 <= 1_000 }.max()
        let chargingPointCount = [tags["charging_station:capacity"], tags["capacity"]]
            .compactMap { $0 }
            .compactMap(Int.init)
            .first { $0 > 0 }
        let access = tags["access"]?.lowercased()
        let publicAccess: Bool? = {
            guard let access else { return nil }
            return ["yes", "public", "permissive"].contains(access)
        }()
        let operational = tags["operational_status"]?.lowercased() ?? tags["operational"]?.lowercased()
        let availability: ChargingStationAvailability
        if let operational, ["no", "broken", "closed", "out_of_order"].contains(operational) {
            availability = .unavailable
        } else if let operational, ["yes", "operational", "open"].contains(operational) {
            availability = .available
        } else {
            availability = .unknown
        }
        return ChargingStationCapabilities(connectorTypes: connectors.sorted(),
                                           maximumPowerKW: maximumPower,
                                           chargingPointCount: chargingPointCount,
                                           publicAccess: publicAccess,
                                           availability: availability,
                                           connectorPowerKW: connectorPowers)
    }

    nonisolated private struct Response: Decodable { let elements: [Element]; let remark: String? }
    nonisolated private struct Element: Decodable {
        let id: Int64
        let type: String?
        let lat: Double?
        let lon: Double?
        let center: Center?
        let tags: [String: String]?
        var coordinate: Coordinate? {
            guard let latitude = lat ?? center?.lat, let longitude = lon ?? center?.lon,
                  (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
            return Coordinate(latitude: latitude, longitude: longitude)
        }
    }
    nonisolated private struct Center: Decodable { let lat: Double; let lon: Double }
}

struct NearbyPlaceSearchProvider {
    /// OSM covers the whole corridor. For the parts it did not answer for, Apple results
    /// around points on the route still let the driver find fuel or a car park.
    func search(_ category: NearbyPlaceCategory, along route: [Coordinate], radius: Double, resultLimit: Int,
                onPartial: ([NearbyPlaceCandidate]) -> Void = { _ in }) async throws -> RoutePlaceSearchResult {
        var result = RoutePlaceSearchResult(candidates: [], missing: [route])
        var failure: (any Error)?
        do {
            result = try await OpenStreetMapNearbyPlaceProvider().search(
                category, along: route, radius: radius, resultLimit: resultLimit, maximumDuration: 24, onPartial: onPartial)
        } catch {
            try Task.checkCancellation()
            failure = error
        }
        guard !result.missing.isEmpty else { return result }
        do {
            // Apple has no category for rest areas or parcel lockers; its results would be mislabelled.
            guard category != .restArea, category != .parcels else {
                if let failure { throw failure }
                return result
            }
            let centers = Array(result.missing.flatMap { Self.fallbackCenters(on: $0) }.prefix(Self.maximumFallbackCenters))
            let batches = await withTaskGroup(of: [NearbyPlaceCandidate]?.self) { group in
                for center in centers {
                    group.addTask {
                        try? await MapKitNearbyPlaceProvider().search(category, around: center,
                                                                      radius: 5_000, resultLimit: resultLimit)
                    }
                }
                var result: [[NearbyPlaceCandidate]] = []
                for await batch in group { if let batch { result.append(batch) } }
                return result
            }
            try Task.checkCancellation()
            if batches.isEmpty {
                if let failure { throw failure }
                return result
            }
            result.candidates = Self.routeCandidates(result.candidates + batches.flatMap { $0 }, along: route,
                                                     radius: radius, resultLimit: resultLimit)
            return result
        }
    }

    static let maximumFallbackCenters = 12

    /// Five points 8 km apart starting at the vehicle, then one every 40 km of a long route.
    static func fallbackCenters(on route: [Coordinate]) -> [Coordinate] {
        guard let first = route.first else { return [] }
        var centers = [first], sinceLast = 0.0
        for (start, end) in zip(route, route.dropFirst()) {
            sinceLast += start.distance(to: end)
            guard sinceLast >= (centers.count < 5 ? 8_000 : 40_000) else { continue }
            centers.append(end)
            sinceLast = 0
            if centers.count == maximumFallbackCenters { break }
        }
        return centers
    }

    static func routeCandidates(_ candidates: [NearbyPlaceCandidate], along route: [Coordinate],
                                radius: Double, resultLimit: Int) -> [NearbyPlaceCandidate] {
        var known = Set<String>()
        let geometry = RouteProgressGeometry(coordinates: route)
        let matched = candidates.compactMap { candidate -> NearbyPlaceCandidate? in
            guard known.insert(candidate.id).inserted,
                  let projection = geometry.nearestProjection(to: candidate.destination.coordinate),
                  projection.distanceFromRoute <= radius else { return nil }
            var candidate = candidate
            candidate.distanceFromRoute = projection.alongRoute
            candidate.distanceToRoute = projection.distanceFromRoute
            return candidate
        }
        return Array(matched.sorted { $0.distanceFromRoute < $1.distanceFromRoute }.prefix(max(1, resultLimit)))
    }

    func search(_ category: NearbyPlaceCategory, around coordinate: Coordinate,
                radius: Double, resultLimit: Int) async throws -> [NearbyPlaceCandidate] {
        if category == .restArea || category == .parcels {
            return try await OpenStreetMapNearbyPlaceProvider().search(category, around: coordinate,
                                                                       radius: radius, resultLimit: resultLimit)
        }
        return try await withThrowingTaskGroup(of: [NearbyPlaceCandidate]?.self) { group in
            group.addTask {
                do {
                    return try await OpenStreetMapNearbyPlaceProvider().search(
                        category, around: coordinate, radius: radius, resultLimit: resultLimit)
                } catch {
                    try Task.checkCancellation()
                    return nil
                }
            }
            group.addTask {
                // Give OSM a short head start for its richer tags, but do not wait
                // for its shared map queue, retries and failover before trying Apple.
                try await Task.sleep(for: .seconds(1))
                do {
                    return try await MapKitNearbyPlaceProvider().search(
                        category, around: coordinate, radius: radius, resultLimit: resultLimit)
                } catch {
                    try Task.checkCancellation()
                    return nil
                }
            }
            group.addTask {
                try await Task.sleep(for: .seconds(8))
                throw NearbyPlaceError.unavailable
            }
            defer { group.cancelAll() }
            var completedSources = 0
            var failed = false
            while let candidates = try await group.next() {
                try Task.checkCancellation()
                if let candidates, !candidates.isEmpty { return candidates }
                failed = failed || candidates == nil
                completedSources += 1
                if completedSources == 2 {
                    if failed { throw NearbyPlaceError.unavailable }
                    return []
                }
            }
            throw NearbyPlaceError.unavailable
        }
    }
}

struct MapKitNearbyPlaceProvider {
    func search(_ category: NearbyPlaceCategory, around coordinate: Coordinate,
                radius: Double, resultLimit: Int) async throws -> [NearbyPlaceCandidate] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = category.mapKitSearchQuery
        request.resultTypes = [.pointOfInterest]
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: category.mapKitCategories)
        request.region = MKCoordinateRegion(center: coordinate.cl,
                                            latitudinalMeters: radius * 2,
                                            longitudinalMeters: radius * 2)
        let search = MKLocalSearch(request: request)
        let response = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await search.start()
        } onCancel: {
            Task { @MainActor in search.cancel() }
        }
        try Task.checkCancellation()

        let candidates = response.mapItems.compactMap { item -> NearbyPlaceCandidate? in
            guard let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                return nil
            }

            let location = item.location
            let candidateCoordinate = Coordinate(latitude: location.coordinate.latitude,
                                                 longitude: location.coordinate.longitude)
            let distance = coordinate.distance(to: candidateCoordinate)
            guard distance <= radius else { return nil }

            let address = [item.address?.shortAddress, item.address?.fullAddress]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            let providerID = item.identifier?.rawValue
            let categoryValue = item.pointOfInterestCategory?.rawValue
            let destination = Destination(
                name: name,
                coordinate: candidateCoordinate,
                address: address,
                poi: POIMetadata(provider: .mapKit, category: categoryValue))
            let id = providerID.map { "mapkit-\($0)" }
                ?? "mapkit-\(candidateCoordinate.latitude)-\(candidateCoordinate.longitude)"
            return NearbyPlaceCandidate(id: id, destination: destination,
                                        category: category, distanceFromRoute: distance,
                                        osmCategory: categoryValue,
                                        timeZoneIdentifier: item.timeZone?.identifier,
                                        providerID: providerID)
        }

        var unique: [NearbyPlaceCandidate] = []
        for candidate in candidates.sorted(by: { $0.distanceFromRoute < $1.distanceFromRoute }) {
            guard !unique.contains(where: {
                $0.destination.coordinate.distance(to: candidate.destination.coordinate) < 15
            }) else { continue }
            unique.append(candidate)
            if unique.count >= max(1, min(resultLimit, 100)) { break }
        }
        return unique
    }
}

fileprivate extension NearbyPlaceCategory {
    var mapKitSearchQuery: String {
        switch self {
        case .fuel: "gas station"
        case .food: "food"
        case .parking: "parking"
        case .charging: "EV charging station"
        case .restArea: "motorway services"
        case .parcels: "paczkomaty i punkty odbioru przesyłek"
        }
    }

    var mapKitCategories: [MKPointOfInterestCategory] {
        switch self {
        case .fuel: [.gasStation]
        case .food: [.restaurant, .cafe, .bakery]
        case .parking: [.parking]
        case .charging: [.evCharger]
        case .restArea: [.parking]
        case .parcels: [.postOffice]
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// A corridor along a route, searched in parts. One query for a whole long route exceeded
/// the server's time limit, and then nothing was found anywhere on it.
enum RouteSearchCorridor {
    static let sectionLength = 150_000.0

    static func around(_ route: [Coordinate], radius: Double) -> String {
        guard !route.isEmpty else { return "" }
        // The query is widened by the simplification error; results are then
        // checked against the exact route.
        let tolerance = min(100, radius / 10)
        let line = RoadDataSections.simplified(route, tolerance: tolerance)
        return "around:\(Int((radius + tolerance).rounded(.up)))," + line.map {
            String(format: "%.5f,%.5f", $0.latitude, $0.longitude)
        }.joined(separator: ",")
    }

    /// Searches the nearest part first. A failed long part is tried once more in halves and
    /// otherwise reported as missing; the error is thrown only when nothing was loaded.
    static func load<Value>(_ route: [Coordinate], maximumDuration: TimeInterval,
                            download: ([Coordinate], TimeInterval) async throws -> [Value],
                            onPartial: ([Value]) -> Void = { _ in }) async throws -> (values: [Value], missing: [[Coordinate]]) {
        let deadline = Date().addingTimeInterval(maximumDuration)
        var waiting = RoadDataSections.split(route, length: sectionLength).map { (line: $0.coordinates, repeated: false) }
        var values: [Value] = []
        var missing: [[Coordinate]] = []
        var loadedAny = false
        var failuresInRow = 0
        var lastError: any Error = NearbyPlaceError.unavailable
        while !waiting.isEmpty {
            let part = waiting.removeFirst()
            let remaining = deadline.timeIntervalSinceNow
            // Two failures in a row mean the server is down rather than one part too large.
            guard remaining >= 2, failuresInRow < 2 else { missing.append(part.line); continue }
            do {
                values += try await download(part.line, min(12, remaining))
                loadedAny = true
                failuresInRow = 0
                if !waiting.isEmpty { onPartial(values) }
            } catch {
                try Task.checkCancellation()
                if error is CancellationError { throw error }
                lastError = error
                failuresInRow += 1
                let length = RouteProgressGeometry(coordinates: part.line).length
                if part.repeated || length < sectionLength / 3 { missing.append(part.line); continue }
                let halves = RoadDataSections.split(part.line, length: length / 2)
                waiting += halves.map { ($0.coordinates, true) }
            }
        }
        guard loadedAny else { throw lastError }
        return (values, missing)
    }
}
