import Foundation
import MapKit

/// Formats whole travel minutes consistently across search results and saved places.
nonisolated enum TravelDurationFormatter {
    static func string(minutes totalMinutes: Int) -> String {
        let totalMinutes = max(0, totalMinutes)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        guard hours > 0 else { return "\(totalMinutes) min" }
        guard minutes > 0 else { return "\(hours) godz." }
        return "\(hours) godz. \(minutes) min"
    }
}

enum SearchError: LocalizedError, Equatable {
    case unavailable, offline, timeout, rateLimited, locationRequired, noActiveRoute
    case locationNotFound(String)

    var canRetry: Bool {
        switch self {
        case .unavailable, .offline, .timeout, .rateLimited: true
        case .locationRequired, .noActiveRoute, .locationNotFound: false
        }
    }

    var errorDescription: String? {
        switch self {
        case .locationRequired: "Włącz lokalizację, wybierz obszar mapy lub dopisz miejscowość."
        case .noActiveRoute: "Wyszukiwanie po trasie wymaga aktywnej nawigacji."
        case .locationNotFound(let name): "Nie znaleziono lokalizacji: \(name)."
        case .unavailable: "Wyszukiwanie miejsc jest chwilowo niedostępne."
        case .offline: "Brak połączenia z internetem."
        case .timeout: "Wyszukiwanie miejsc przekroczyło limit czasu."
        case .rateLimited: "Wyszukiwanie jest chwilowo ograniczone przez usługę."
        }
    }

    static func classify(_ error: Error) -> SearchError {
        if let searchError = error as? SearchError { return searchError }
        guard let urlError = error as? URLError else { return .unavailable }
        return switch urlError.code {
        case .timedOut: .timeout
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed:
            .offline
        default: .unavailable
        }
    }

    static func httpStatus(_ statusCode: Int) -> SearchError {
        switch statusCode {
        case 429: .rateLimited
        case 408, 504: .timeout
        default: .unavailable
        }
    }

    static func preferredFailure(from errors: [SearchError]) -> SearchError {
        for candidate in [SearchError.offline, .timeout, .rateLimited, .unavailable] where errors.contains(candidate) {
            return candidate
        }
        return errors.last ?? .unavailable
    }
}

struct SearchResult: Identifiable {
    var destination: Destination
    var street: String?
    var houseNumber: String?
    var city: String?
    var countryCode: String?

    var isPOI = false
    var osmID: String? = nil
    var providerID: String? = nil
    var placeProvider: PlaceProvider = .openStreetMap
    var category: String? = nil
    /// The OSM key of `category`; tells a town from a business of the same name.
    var placeKey: String? = nil
    var brand: String? = nil
    var operatorName: String? = nil
    var parcelReferences: [String] = []
    var openingHours: String? = nil
    var phone: String? = nil
    var website: String? = nil
    var timeZoneIdentifier: String? = nil
    var photonImportance: Double? = nil
    var straightDistance: Double? = nil
    var selectionDistanceFromTap: Double? = nil
    var travelTime: Double? = nil
    var travelDistance: Double? = nil
    var detour: Double? = nil
    var detourDistance: Double? = nil
    var travelEstimateStatus: TravelEstimateStatus = .notRequested
    var requiresRouteEstimate = false
    var isContact = false
    var contactAddressLabel: String? = nil

    var id: UUID { destination.id }
    var navigationDestination: Destination {
        guard isPOI else { return destination }
        var result = destination
        result.poi = POIMetadata(provider: placeProvider, osmID: osmID,
                                 category: category, brand: brand, operatorName: operatorName,
                                 providerID: providerID)
        return result
    }

    var placeIdentity: PlaceIdentity {
        let osmObject = placeProvider == .openStreetMap ? OpenStreetMapObjectID(osmID) : nil
        return PlaceIdentity(provider: placeProvider,
                             externalID: osmObject?.value.description ?? osmID,
                             providerID: providerID,
                             osmType: osmObject?.type,
                             coordinate: destination.coordinate,
                             name: destination.name,
                             category: category,
                             address: destination.address,
                             brand: brand,
                             operatorName: operatorName,
                             countryCode: countryCode,
                             timeZoneIdentifier: timeZoneIdentifier)
    }

    func mergingMetadata(from other: SearchResult) -> SearchResult {
        var merged = self
        merged.isPOI = merged.isPOI || other.isPOI
        if merged.osmID == nil { merged.osmID = other.osmID }
        if merged.providerID == nil { merged.providerID = other.providerID }
        if merged.category == nil {
            merged.category = other.category
            merged.placeKey = other.placeKey
        }
        if merged.brand == nil { merged.brand = other.brand }
        if merged.operatorName == nil { merged.operatorName = other.operatorName }
        for reference in other.parcelReferences where !merged.parcelReferences.contains(reference) {
            merged.parcelReferences.append(reference)
        }
        if merged.openingHours == nil { merged.openingHours = other.openingHours }
        if merged.phone == nil { merged.phone = other.phone }
        if merged.website == nil { merged.website = other.website }
        if merged.timeZoneIdentifier == nil { merged.timeZoneIdentifier = other.timeZoneIdentifier }
        if merged.photonImportance == nil { merged.photonImportance = other.photonImportance }
        if merged.contactAddressLabel == nil { merged.contactAddressLabel = other.contactAddressLabel }
        merged.isContact = merged.isContact || other.isContact
        return merged.replacingAddressFields(from: other)
    }

    private func replacingAddressFields(from other: SearchResult) -> SearchResult {
        var merged = self
        if merged.street == nil { merged.street = other.street }
        if merged.houseNumber == nil { merged.houseNumber = other.houseNumber }
        if merged.city == nil { merged.city = other.city }
        if merged.countryCode == nil { merged.countryCode = other.countryCode }
        if merged.destination.address == nil, let address = other.destination.address {
            merged.destination.address = address
        }
        return merged
    }

    var needsTravelEstimate: Bool {
        requiresRouteEstimate && RoutedTravelMetrics(time: travelTime, distance: travelDistance) == nil
    }

    var travelSummary: String? {
        func valid(_ value: Double?, limit: Double) -> Double? {
            value.flatMap { $0.isFinite && (0...limit).contains($0) ? $0 : nil }
        }
        func kilometers(_ meters: Double) -> String {
            (meters / 1_000).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "pl_PL")))
        }
        if let detour = valid(detour, limit: 31_536_000) {
            let duration = TravelDurationFormatter.string(minutes: max(0, Int((detour / 60).rounded(.up))))
            if let distance = valid(travelDistance, limit: 400_000_000) {
                return "\(kilometers(distance)) km trasą · +\(duration) objazdu"
            }
            return "+\(duration) objazdu (szacunek)"
        }
        if let time = valid(travelTime, limit: 31_536_000),
           let distance = valid(travelDistance, limit: 400_000_000) {
            let duration = TravelDurationFormatter.string(minutes: max(1, Int((time / 60).rounded(.up))))
            return "\(kilometers(distance)) km trasą · ~\(duration)"
        }
        if let distance = valid(travelDistance, limit: 400_000_000) {
            return "\(kilometers(distance)) km trasą"
        }
        if let time = valid(travelTime, limit: 31_536_000) {
            return "~\(TravelDurationFormatter.string(minutes: max(1, Int((time / 60).rounded(.up)))))"
        }
        switch travelEstimateStatus {
        case .calculating:
            return "Sprawdzam dojazd…"
        case .unavailable, .notRequested:
            // Missing metrics are handled by an actionable recovery control in
            // the list. Never substitute geometric distance for routed distance.
            return nil
        }
    }
    var isAddress: Bool {
        !isPOI && ((houseNumber != nil && (street != nil || city != nil)) || street != nil)
    }
    var subtitle: String {
        if isContact {
            let address = destination.address ?? "Adres kontaktu"
            return contactAddressLabel.map { "\($0) · \(address)" } ?? address
        }
        if let address = destination.address { return address }
        if isAddress { return houseNumber == nil ? "Ulica lub obszar adresowy" : "Adres · punkt budynku" }
        return isPOI ? "Miejsce · \(placeProvider.detailsSource.title)" : "Miejsce lub obszar"
    }
}

enum TravelEstimateStatus: Equatable {
    case notRequested
    case calculating
    case unavailable
}

struct SearchRouteEstimate: Sendable {
    var travelTime: TimeInterval
    var distanceMeters: Double
}

typealias SearchRouteEstimator = @MainActor (Coordinate, Destination, TransportMode) async throws -> SearchRouteEstimate?

protocol SearchProvider {
    func search(_ query: String, near: Coordinate?) async throws -> [SearchResult]
}

/// Publishes every completed source without waiting for the slowest service.
@MainActor
struct SearchProviderBatch {
    struct Request {
        var authoritative = false
        var operation: @MainActor @Sendable () async throws -> [SearchResult]
    }
    private struct Reply {
        var index: Int
        var results: [SearchResult]?
        var error: SearchError?
    }

    static func search(_ requests: [Request],
                       onUpdate: ([SearchResult]) -> Void) async throws -> [SearchResult] {
        try await withThrowingTaskGroup(of: Reply.self) { group in
            for (index, request) in requests.enumerated() {
                group.addTask { @MainActor in
                    do {
                        try Task.checkCancellation()
                        let results = try await request.operation()
                        try Task.checkCancellation()
                        return Reply(index: index, results: results)
                    } catch {
                        try Task.checkCancellation()
                        if error is CancellationError { throw error }
                        return Reply(index: index, error: SearchError.classify(error))
                    }
                }
            }
            var replies: [Int: Reply] = [:]
            var merged: [SearchResult] = []
            for try await reply in group {
                try Task.checkCancellation()
                replies[reply.index] = reply
                // Stable source precedence keeps identity and metadata from jumping as replies arrive.
                let ordered = replies.values.sorted { $0.index < $1.index }
                if let exact = ordered.first(where: {
                    requests[$0.index].authoritative && !($0.results ?? []).isEmpty
                }) {
                    merged = exact.results ?? []
                    onUpdate(merged)
                    group.cancelAll()
                    return merged
                }
                if let results = reply.results, !results.isEmpty {
                    merged = ordered.flatMap { $0.results ?? [] }
                    onUpdate(merged)
                }
            }
            if replies.values.contains(where: { $0.results != nil }) { return merged }
            throw SearchError.preferredFailure(from: replies.values.compactMap { $0.error })
        }
    }
}

struct AddressSearchProvider: SearchProvider {
    func search(_ query: String, near: Coordinate?) async throws -> [SearchResult] {
        try await search(query, near: near, onUpdate: { _ in })
    }

    func search(_ query: String, near: Coordinate?, includeUUGFallback: Bool = false,
                includeContacts: Bool = true,
                onUpdate: ([SearchResult]) -> Void) async throws -> [SearchResult] {
        var requests: [SearchProviderBatch.Request] = [
            .init { try await PhotonSearchProvider().search(query, near: near) },
            .init { try await MapKitSearchProvider().search(query, near: near) }
        ]
        if includeContacts, ContactsAccessStatus.current().canReadContacts {
            requests.append(.init { try await ContactsSearchProvider().search(query, near: near) })
        }
        if includeUUGFallback, PhotonSearchProvider.houseNumber(in: query) != nil {
            requests.append(.init(authoritative: true) {
                if let exact = await GUGiKAddressProvider().searchExact(query) { return [exact] }
                // GUGiK is optional: a miss must not turn failures of other services into success.
                throw SearchError.unavailable
            })
        } else if includeUUGFallback {
            requests.append(.init {
                let results = await GUGiKAddressProvider().search(query)
                guard !results.isEmpty else { throw SearchError.unavailable }
                return results
            })
        }
        return try await SearchProviderBatch.search(requests, onUpdate: onUpdate)
    }
}

struct MapKitSearchProvider: SearchProvider {
    func search(_ query: String, near: Coordinate?) async throws -> [SearchResult] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = [.address, .pointOfInterest]
        if let near {
            request.region = MKCoordinateRegion(center: near.cl, latitudinalMeters: 10_000, longitudinalMeters: 10_000)
        }
        let search = MKLocalSearch(request: request)
        let response = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await search.start()
        } onCancel: {
            // Typing another query or selecting a partial result stops the old Apple request too.
            Task { @MainActor in search.cancel() }
        }
        try Task.checkCancellation()
        let requestedNumber = PhotonSearchProvider.houseNumber(in: query)
        return Array(response.mapItems.compactMap { item -> SearchResult? in
            let address = item.address
            let addressRepresentations = item.addressRepresentations
            let isPOI = item.pointOfInterestCategory != nil
            let addressNames = [
                address?.shortAddress,
                addressRepresentations?.fullAddress(includingRegion: false, singleLine: true),
                address?.fullAddress
            ]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
            let itemName = item.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = itemName.flatMap { $0.isEmpty ? nil : $0 } ?? addressNames
            guard let name else { return nil }

            let addressText = [address?.fullAddress, address?.shortAddress, name]
                .compactMap { $0 }
                .joined(separator: " ")
            var confirmedNumber: String?
            if let requestedNumber {
                confirmedNumber = Self.confirmedHouseNumber(requestedNumber, in: addressText)
                guard confirmedNumber != nil else { return nil }
            }

            let location = item.location
            let coordinate = Coordinate(latitude: location.coordinate.latitude,
                                        longitude: location.coordinate.longitude)
            guard (-90...90).contains(coordinate.latitude), (-180...180).contains(coordinate.longitude) else { return nil }
            let category = item.pointOfInterestCategory?.rawValue
            let fullAddress = address?.fullAddress
            return SearchResult(destination: Destination(name: name, coordinate: coordinate,
                                                         address: fullAddress == name ? nil : fullAddress), street: nil,
                                houseNumber: confirmedNumber, city: addressRepresentations?.cityName,
                                countryCode: addressRepresentations?.region?.identifier.lowercased(),
                                isPOI: isPOI, providerID: item.identifier?.rawValue,
                                placeProvider: .mapKit, category: category,
                                phone: item.phoneNumber,
                                website: item.url?.absoluteString,
                                timeZoneIdentifier: item.timeZone?.identifier)
        })
    }

    private static func confirmedHouseNumber(_ requestedNumber: String, in address: String) -> String? {
        let pattern = #"(?<![\p{L}\p{N}])\d+[a-zA-Z]?(?:/\d+)?(?![\p{L}\p{N}])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(address.startIndex..<address.endIndex, in: address)
        let numbers = regex.matches(in: address, range: range).compactMap { match in
            Range(match.range, in: address).map { PhotonSearchProvider.normalized(String(address[$0])) }
        }
        if numbers.contains(requestedNumber) { return requestedNumber }
        return PhotonSearchProvider.buildingNumber(of: requestedNumber).flatMap { numbers.contains($0) ? $0 : nil }
    }
}

struct PhotonSearchProvider: SearchProvider {
    var endpoint = URL(string: UserDefaults.standard.string(forKey: "photonServer") ?? "https://photon.komoot.io/api/")!

    func search(_ query: String, near: Coordinate?) async throws -> [SearchResult] {
        try await search(query, near: near, addressesOnly: true)
    }
    /// Settlements only. The ordinary request prefers places near the driver, so
    /// "Kraków" typed in Łódź returns the segments of Krakowska street instead of the city.
    func towns(_ query: String, near: Coordinate?) async throws -> [SearchResult] {
        let name = QueryClassifier.normalize(query)
        guard !name.isEmpty else { return [] }
        return try await search(query, near: near, addressesOnly: false, layer: "city").filter {
            SearchLocality.isTown($0) && (SearchLocality.names($0, location: query)
                || QueryClassifier.normalize($0.destination.name).hasPrefix(name))
        }
    }

    func search(_ query: String, near: Coordinate?, addressesOnly: Bool,
                osmTag: String? = nil, layer: String? = nil) async throws -> [SearchResult] {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        var items = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "20"), URLQueryItem(name: "lang", value: "default"),
                     // Keep separate branches sharing a name/postcode. Dedupe by identity downstream.
                     URLQueryItem(name: "dedupe", value: "0")]
        if let osmTag { items.append(URLQueryItem(name: "osm_tag", value: osmTag)) }
        if let layer { items.append(URLQueryItem(name: "layer", value: layer)) }
        if let near {
            items += [URLQueryItem(name: "lat", value: String(near.latitude)), URLQueryItem(name: "lon", value: String(near.longitude)),
                      URLQueryItem(name: "location_bias_scale", value: "0.1")]
        }
        components.queryItems = items
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 10
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SearchError.unavailable }
        guard (200...299).contains(http.statusCode) else { throw SearchError.httpStatus(http.statusCode) }
        let collection = try JSONDecoder().decode(Collection.self, from: data)
        let requestedNumber = addressesOnly ? Self.houseNumber(in: query) : nil
        let found = collection.features.compactMap { feature -> SearchResult? in
            guard feature.geometry.coordinates.count >= 2 else { return nil }
            let p = feature.properties
            let city = p.city ?? p.locality
            let postal = PostalAddressText.line(street: p.street, houseNumber: p.housenumber, place: nil,
                                                postcode: p.postcode, city: city)
            let isNumberedOrStreet = p.street != nil || p.housenumber != nil
            let name = isNumberedOrStreet ? postal ?? "" : [p.name, postal].compactMap { $0 }.joined(separator: ", ")
            guard !name.isEmpty else { return nil }
            // Never silently resolve a numbered address to the centre of a city or street.
            if let requestedNumber {
                let number = Self.normalized(p.housenumber)
                // OSM maps "10" for the building; the requested "10/5" adds a flat or an entrance.
                guard number == requestedNumber || number == Self.buildingNumber(of: requestedNumber) else { return nil }
            }
            let coordinate = Coordinate(latitude: feature.geometry.coordinates[1], longitude: feature.geometry.coordinates[0])
            guard (-90...90).contains(coordinate.latitude), (-180...180).contains(coordinate.longitude) else { return nil }
            let poi = !addressesOnly && p.osm_key.map {
                Self.poiKeys.contains($0)
            } == true
            let title = !addressesOnly ? (p.name ?? name) : name
            // Poland has dozens of villages with the same name. The county and
            // the voivodeship are the only way to tell their rows apart.
            let region = poi || isNumberedOrStreet ? [] : [p.county, p.state].compactMap { $0 }.filter { $0 != title }
            let place = !addressesOnly && name != title
                ? (isNumberedOrStreet ? name : postal) : nil
            let address = ([place].compactMap { $0 } + region).joined(separator: ", ")
            return SearchResult(destination: Destination(name: title, coordinate: coordinate, address: address.isEmpty ? nil : address), street: p.street,
                                houseNumber: p.housenumber, city: city, countryCode: p.countrycode,
                                isPOI: poi, osmID: p.osm_id.map { "\(p.osm_type ?? ""):\($0)" },
                                category: p.osm_value, placeKey: p.osm_key, photonImportance: p.importance)
        }
        let sorted = found.sorted { a, b in
            let aExact = requestedNumber.map { Self.normalized(a.houseNumber) == $0 } ?? false
            let bExact = requestedNumber.map { Self.normalized(b.houseNumber) == $0 } ?? false
            if aExact != bExact { return aExact }
            guard let near else { return false }
            return near.distance(to: a.destination.coordinate) < near.distance(to: b.destination.coordinate)
        }
        return sorted
    }
    nonisolated static func normalized(_ value: String?) -> String {
        (value ?? "").lowercased().filter { $0.isLetter || $0.isNumber || $0 == "/" }
    }
    private static let poiKeys: Set<String> = [
        "amenity", "shop", "tourism", "leisure", "office", "healthcare", "craft", "historic", "sport", "railway",
        "public_transport", "natural", "cuisine", "aeroway", "aerialway", "club", "emergency", "education", "man_made"
    ]

    /// The building in "10/5". Only a plain number may precede the slash.
    nonisolated static func buildingNumber(of number: String) -> String? {
        guard let slash = number.firstIndex(of: "/"), slash > number.startIndex else { return nil }
        return String(number[..<slash])
    }

    /// Numbers that belong to a name rather than to a building.
    private static func isPartOfName(before prefix: String, after suffix: String) -> Bool {
        let following = QueryClassifier.normalize(suffix)
        // "3 Maja", "3-go Maja", "1000-lecia", "15 Pułku Piechoty".
        let ordinal = #"^(?:[ .]*|-?(?:go|ego|tego)[ .]*)"#
        let names = #"(?:stycznia|lutego|marca|kwietnia|maja|czerwca|lipca|sierpnia|wrzesnia|pazdziernika|listopada|grudnia|pulku|armii|dywizji|korpusu|brygady|batalionu)(?![\p{L}\p{N}])"#
        if following.range(of: ordinal + names, options: .regularExpression) != nil
            || following.range(of: #"^[ -]*lecia(?![\p{L}\p{N}])"#, options: .regularExpression) != nil { return true }
        // The trailing space matters: normalize() removes it.
        let preceding = QueryClassifier.normalize(prefix)
        // A flat never identifies the building: "Piotrkowska 10 m. 5".
        if preceding.range(of: #"\d[a-z]?[ ,]+(?:m|lok|lokal|lokalu|mieszkanie|mieszkania|apt)\.?$"#,
                           options: .regularExpression) != nil { return true }
        // "Szkoła Podstawowa nr 12", "Liceum nr 5", "Terminal 2".
        let institution = #"(?<![\p{L}\p{N}])(?:(?:szkol\p{L}*|przedszkol\p{L}*|liceum|technikum|zlob\p{L}*|szpital\p{L}*|przychodni\p{L}*|aptek\p{L}*|urzad\p{L}*|bibliotek\p{L}*|poczt\p{L}*|komisariat\p{L}*)(?: \p{L}+){0,3} (?:nr|numer)\.?|terminal|hala|brama|gate|sp|lo|szkola podstawowa|liceum ogolnoksztalcace)$"#
        return preceding.range(of: institution, options: .regularExpression) != nil
    }

    static func houseNumber(in query: String) -> String? {
        let pattern = #"(?<![\p{L}\p{N}])\d+[a-zA-Z]?(?:/\d+)?(?![\p{L}\p{N}])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let queryWithoutPostcodes = query.replacingOccurrences(of: #"\b\d{2}-\d{3}\b"#, with: "", options: .regularExpression)
        let matches = regex.matches(in: queryWithoutPostcodes, range: NSRange(queryWithoutPostcodes.startIndex..<queryWithoutPostcodes.endIndex, in: queryWithoutPostcodes))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: queryWithoutPostcodes) else { continue }
            if isPartOfName(before: String(queryWithoutPostcodes[..<range.lowerBound]),
                            after: String(queryWithoutPostcodes[range.upperBound...])) { continue }
            return normalized(String(queryWithoutPostcodes[range]))
        }
        return nil
    }
    private struct Collection: Decodable { let features: [Feature] }
    private struct Feature: Decodable { let geometry: Geometry; let properties: Properties }
    private struct Geometry: Decodable { let coordinates: [Double] }
    private struct Properties: Decodable {
        let name: String?
        let street: String?
        let housenumber: String?
        let postcode: String?
        let city: String?
        let locality: String?
        let county: String?
        let state: String?
        let countrycode: String?
        let osm_id: Int64?
        let osm_type: String?
        let osm_key: String?
        let osm_value: String?
        let importance: Double?
    }
}

struct GUGiKAddressProvider {
    func search(_ query: String) async -> [SearchResult] {
        guard let reply = await request(address: serviceAddress(for: query), exactNumber: false),
              let addresses = reply.results?.values else { return [] }

        return addresses.compactMap { address -> (SearchResult, Double)? in
            guard let result = searchResult(for: address) else { return nil }
            return (result, Double(address.distance ?? "") ?? .infinity)
        }
        .sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            return lhs.0.destination.name.localizedStandardCompare(rhs.0.destination.name) == .orderedAscending
        }
        .map { $0.0 }
    }

    func searchExact(_ query: String) async -> SearchResult? {
        guard let requestedNumber = PhotonSearchProvider.houseNumber(in: query),
              let reply = await request(address: serviceAddress(for: query), exactNumber: true) else { return nil }
        let normalizedQuery = normalized(query)
        let matches = reply.results?.values.filter { candidate in
            guard normalized(candidate.number) == requestedNumber,
                  let city = candidate.city else { return false }
            let cityKey = normalized(city)
            guard !cityKey.isEmpty else { return false }
            let cityMatches = normalizedQuery.contains(cityKey)
            let street = normalizedStreet(candidate.street)
            let streetMatches = street.isEmpty || normalizedStreet(query).contains(street)
            return cityMatches && streetMatches
        } ?? []
        // Duplicate locality/street names must never select an arbitrary UUG record.
        guard matches.count == 1, let address = matches.first else { return nil }
        return searchResult(for: address)
    }

    func preciseDestination(for result: SearchResult) async -> Destination? {
        guard result.providerID?.hasPrefix("gugik:") != true,
              result.isAddress, result.countryCode?.lowercased() == "pl",
              let city = result.city, let street = result.street, let number = result.houseNumber else { return nil }
        guard let reply = await request(address: "\(city), \(street) \(number)", exactNumber: true) else { return nil }
        let expectedStreet = normalizedStreet(street)
        let matches = reply.results?.values.filter {
            let returnedStreet = normalizedStreet($0.street)
            return normalized($0.number) == normalized(number)
                && normalized($0.city) == normalized(city)
                && !returnedStreet.isEmpty
                && (returnedStreet == expectedStreet
                    || returnedStreet.contains(expectedStreet) || expectedStreet.contains(returnedStreet))
        } ?? []
        guard matches.count == 1, let address = matches.first,
              let coordinate = coordinate(for: address) else { return nil }
        // Only the position is corrected. The chosen place keeps its identity,
        // address and metadata; a few metres do not justify another route plan.
        guard coordinate.distance(to: result.destination.coordinate) > 15 else { return nil }
        var destination = result.navigationDestination
        destination.coordinate = coordinate
        return destination
    }

    /// The registry expects "Miejscowość, Ulica 12", while people usually type
    /// "Ulica 12, Miejscowość". The postcode is not part of its address format.
    private func serviceAddress(for query: String) -> String {
        let parts = query.replacingOccurrences(of: #"\b\d{2}-\d{3}\b"#, with: "", options: .regularExpression)
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard parts.count == 2, PhotonSearchProvider.houseNumber(in: parts[0]) != nil,
              PhotonSearchProvider.houseNumber(in: parts[1]) == nil else { return parts.joined(separator: ", ") }
        return "\(parts[1]), \(parts[0])"
    }

    func reverseGeocode(_ coordinate: Coordinate) async -> String? {
        guard isWithinPolandEnvelope(coordinate) else { return nil }
        var components = URLComponents(string: "https://services.gugik.gov.pl/uug/")!
        components.queryItems = [
            URLQueryItem(name: "request", value: "GetAddressReverse"),
            URLQueryItem(name: "location", value: "POINT(\(coordinate.longitude) \(coordinate.latitude))"),
            URLQueryItem(name: "srid", value: "4326")
        ]
        guard let reply = await request(components),
              let nearest = reply.results?.values.compactMap({ address -> (String, Double?)? in
                  guard let formatted = formattedAddress(for: address) else { return nil }
                  return (formatted, Double(address.distance ?? ""))
              }).min(by: { ($0.1 ?? .infinity) < ($1.1 ?? .infinity) }) else { return nil }

        return "Znaleziony adres: \(nearest.0)"
    }

    private func request(address: String, exactNumber: Bool) async -> Reply? {
        var components = URLComponents(string: "https://services.gugik.gov.pl/uug/")!
        components.queryItems = [URLQueryItem(name: "request", value: "GetAddress"),
                                 URLQueryItem(name: "address", value: address),
                                 URLQueryItem(name: "srid", value: "4326")]
        if exactNumber {
            components.queryItems?.append(URLQueryItem(name: "exact_number", value: "1"))
        }
        return await request(components)
    }

    private func request(_ components: URLComponents) async -> Reply? {
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
        return try? JSONDecoder().decode(Reply.self, from: data)
    }

    private func searchResult(for address: Address) -> SearchResult? {
        guard let coordinate = coordinate(for: address),
              let name = formattedAddress(for: address) else { return nil }
        let identity = [address.idiip, address.teryt, address.simc, address.ulic, address.number]
            .compactMap { $0 }.joined(separator: ":")
        return SearchResult(destination: Destination(name: name, coordinate: coordinate),
                            street: address.street, houseNumber: address.number,
                            city: address.city, countryCode: "pl",
                            providerID: "gugik:\(identity.isEmpty ? name : identity)")
    }

    private func formattedAddress(for address: Address) -> String? {
        PostalAddressText.line(street: address.street, houseNumber: address.number, place: nil,
                               postcode: address.code, city: address.city)
    }

    private func coordinate(for address: Address) -> Coordinate? {
        guard let longitude = Double(address.x ?? ""), let latitude = Double(address.y ?? ""),
              (48...56).contains(latitude), (13...25).contains(longitude) else { return nil }
        return Coordinate(latitude: latitude, longitude: longitude)
    }
    private func normalized(_ value: String?) -> String {
        (value ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pl_PL"))
            .filter { $0.isLetter || $0.isNumber || $0 == "/" }
    }
    private func normalizedStreet(_ value: String?) -> String {
        var result = normalized(value)
        for prefix in ["ulica", "ul"] where result.hasPrefix(prefix) {
            result.removeFirst(prefix.count)
            break
        }
        return result
    }
    private func isWithinPolandEnvelope(_ coordinate: Coordinate) -> Bool {
        (48...56).contains(coordinate.latitude) && (13...25).contains(coordinate.longitude)
    }
    private struct Reply: Decodable { let results: [String: Address]? }
    private struct Address: Decodable {
        let city: String?
        let street: String?
        let number: String?
        let code: String?
        let x: String?
        let y: String?
        let teryt: String?
        let simc: String?
        let ulic: String?
        let idiip: String?
        let distance: String?
    }
}
