import Foundation
import Testing
@testable import NaviAstra

@MainActor
struct FuelStationCatalogCriticalTests {
    private let here = Coordinate(latitude: 52.2297, longitude: 21.0122)
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func station(_ id: Int, _ coordinate: Coordinate) -> FuelStopStation {
        FuelStopStation(id: "node/\(id)", identity: PlaceIdentity(provider: .openStreetMap, externalID: "\(id)",
            osmType: "node", coordinate: coordinate, name: "Stacja \(id)", category: "fuel", address: nil))
    }

    @Test func squareIsAskedOnceAndOnlyWhenSlow() async throws {
        var requests = 0
        let catalog = FuelStationCatalog { _ in
            requests += 1
            return [self.station(1, self.here), self.station(2, Coordinate(latitude: 52.24, longitude: 21.0122))]
        }
        #expect(try await catalog.stations(near: here, allowsDownload: false, at: now) == nil)
        #expect(requests == 0)
        #expect(try await catalog.stations(near: here, allowsDownload: true, at: now)?.map(\.id) == ["node/1"])
        // Later checks in the same square, also at speed, use the stored list.
        #expect(try await catalog.stations(near: here, allowsDownload: false, at: now)?.count == 1)
        _ = try await catalog.stations(near: here, allowsDownload: true, at: now.addingTimeInterval(3_600))
        #expect(requests == 1)
        _ = try await catalog.stations(near: here, allowsDownload: true, at: now.addingTimeInterval(90_000))
        #expect(requests == 2)
    }

    @Test func failureKeepsKnownStationsAndWaitsBeforeRetrying() async throws {
        var requests = 0, fails = false
        let catalog = FuelStationCatalog { _ in
            requests += 1
            if fails { throw URLError(.timedOut) }
            return [self.station(1, self.here)]
        }
        _ = try await catalog.stations(near: here, allowsDownload: true, at: now)
        fails = true
        let later = now.addingTimeInterval(90_000)
        #expect(try await catalog.stations(near: here, allowsDownload: true, at: later)?.count == 1)
        _ = try await catalog.stations(near: here, allowsDownload: true, at: later.addingTimeInterval(60))
        #expect(requests == 2)
        _ = try await catalog.stations(near: here, allowsDownload: true, at: later.addingTimeInterval(301))
        #expect(requests == 3)
    }

    @Test func responseIsReadAndExactPositionStaysOnDevice() throws {
        let data = Data("""
        {"elements":[
         {"type":"node","id":1,"lat":52.2297,"lon":21.0122,"tags":{"amenity":"fuel","brand":"Orlen"}},
         {"type":"way","id":2,"center":{"lat":52.22975,"lon":21.0123},"tags":{"amenity":"fuel","name":"ORLEN"}},
         {"type":"way","id":3,"center":{"lat":52.231,"lon":21.0123},"tags":{"amenity":"fuel"}}]}
        """.utf8)
        let stations = try FuelStationCatalog.stations(from: data)
        #expect(stations.map(\.id) == ["node/1", "way/3"])
        #expect(stations.map(\.identity.name) == ["Orlen", "Stacja paliw"])
        #expect(throws: (any Error).self) {
            try FuelStationCatalog.stations(from: Data(#"{"elements":[],"remark":"timeout"}"#.utf8))
        }
        let query = try #require(FuelStationTile(here)?.overpassQuery)
        #expect(query.contains("(52.197,20.995,52.303,21.155)"))
    }
}
