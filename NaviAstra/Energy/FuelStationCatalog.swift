import Foundation

nonisolated enum FuelStationCategory {
    static func matches(_ category: String?) -> Bool {
        guard let category else { return false }
        let value = (category.split(separator: "=").last.map(String.init) ?? category)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pl_PL"))
            .filter { $0.isLetter || $0.isNumber }
            .replacingOccurrences(of: "mkpoicategory", with: "")
        return ["fuel", "gasstation", "petrolstation", "stacjapaliw"].contains(value)
    }
}

/// A fixed map square. Only its bounds leave the device, never the exact position.
nonisolated struct FuelStationTile: Hashable, Sendable {
    let row: Int
    let column: Int

    private static let latitudeStep = 0.1
    private static let longitudeStep = 0.15

    init?(_ coordinate: Coordinate) {
        guard coordinate.latitude.isFinite, coordinate.longitude.isFinite,
              abs(coordinate.latitude) <= 85, abs(coordinate.longitude) <= 180 else { return nil }
        row = Int((coordinate.latitude / Self.latitudeStep).rounded(.down))
        column = Int((coordinate.longitude / Self.longitudeStep).rounded(.down))
    }

    /// The margin covers a station standing just behind the edge of the square.
    var overpassQuery: String {
        let latitude = Double(row) * Self.latitudeStep, longitude = Double(column) * Self.longitudeStep
        let bounds = [latitude - 0.003, longitude - 0.005,
                      latitude + Self.latitudeStep + 0.003, longitude + Self.longitudeStep + 0.005]
            .map { String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), arguments: [$0]) }
            .joined(separator: ",")
        return "[out:json][timeout:15];nwr[\"amenity\"=\"fuel\"](\(bounds));out center tags;"
    }
}

/// OpenStreetMap stations around the car, used to recognise a refuelling stop.
@MainActor
final class FuelStationCatalog {
    static let shared = FuelStationCatalog()

    typealias Loader = @MainActor (FuelStationTile) async throws -> [FuelStopStation]
    private struct Entry {
        var stations: [FuelStopStation]?
        var refreshAfter: Date
    }

    private static let lifetime: TimeInterval = 24 * 60 * 60
    private static let retryDelay: TimeInterval = 5 * 60
    private let load: Loader
    private var tiles: [FuelStationTile: Entry] = [:]

    init(load: @escaping Loader = FuelStationCatalog.download) { self.load = load }

    /// `allowsDownload` is false while driving fast: a passed square is not worth a request.
    /// Returns nil when the stations of this square are not known.
    func stations(near coordinate: Coordinate, radius: Double = 200, allowsDownload: Bool,
                  at now: Date = Date()) async throws -> [FuelStopStation]? {
        guard let tile = FuelStationTile(coordinate) else { return nil }
        if allowsDownload, tiles[tile].map({ $0.refreshAfter <= now }) ?? true {
            do {
                let loaded = try await load(tile)
                tiles[tile] = Entry(stations: loaded, refreshAfter: now.addingTimeInterval(Self.lifetime))
            } catch {
                try Task.checkCancellation()
                // Older stations stay useful; a failing server is not asked at every check.
                tiles[tile] = Entry(stations: tiles[tile]?.stations, refreshAfter: now.addingTimeInterval(Self.retryDelay))
            }
            if tiles.count > 40, let oldest = tiles.filter({ $0.key != tile })
                .min(by: { $0.value.refreshAfter < $1.value.refreshAfter })?.key { tiles[oldest] = nil }
        }
        return tiles[tile]?.stations?
            .filter { $0.identity.coordinate.distance(to: coordinate) <= radius }
            .sorted { $0.identity.coordinate.distance(to: coordinate) < $1.identity.coordinate.distance(to: coordinate) }
    }

    private static func download(_ tile: FuelStationTile) async throws -> [FuelStopStation] {
        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "data", value: tile.overpassQuery)]
        var request = URLRequest(url: MapRoadPOIEndpoint.url, timeoutInterval: 18)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("NaviAstra", forHTTPHeaderField: "User-Agent")
        request.httpBody = form.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await OSMRequestTransport.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try stations(from: data)
    }

    static func stations(from data: Data) throws -> [FuelStopStation] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        // A remark means that the server gave up and the list may be incomplete.
        guard response.remark == nil else { throw URLError(.cannotParseResponse) }
        var result: [FuelStopStation] = []
        for element in response.elements {
            guard let latitude = element.lat ?? element.center?.lat, let longitude = element.lon ?? element.center?.lon,
                  abs(latitude) <= 90, abs(longitude) <= 180 else { continue }
            let tags = element.tags ?? [:]
            let coordinate = Coordinate(latitude: latitude, longitude: longitude)
            let name = [tags["name"], tags["brand"], tags["operator"]].compactMap { $0 }
                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? "Stacja paliw"
            // One station is sometimes mapped both as a point and as an outline.
            guard !result.contains(where: {
                $0.identity.name.caseInsensitiveCompare(name) == .orderedSame
                    && $0.identity.coordinate.distance(to: coordinate) < 40
            }) else { continue }
            result.append(FuelStopStation(id: "\(element.type)/\(element.id)", identity: PlaceIdentity(
                provider: .openStreetMap, externalID: String(element.id), osmType: element.type,
                coordinate: coordinate, name: name, category: "fuel", address: nil,
                brand: tags["brand"], operatorName: tags["operator"], countryCode: tags["addr:country"]?.lowercased())))
        }
        return result
    }

    private struct Response: Decodable { let elements: [Element]; let remark: String? }
    private struct Element: Decodable {
        let type: String
        let id: Int64
        let lat: Double?
        let lon: Double?
        let center: Center?
        let tags: [String: String]?
    }
    private struct Center: Decodable { let lat: Double; let lon: Double }
}
