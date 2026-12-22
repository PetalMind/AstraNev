import Foundation
import Testing
@testable import NaviAstra

/// Regressions which would lose saved data or mislead the driver without a visible failure.
@MainActor
struct DriveContinuityCriticalTests {
    @Test func unreadablePlacesAreCopiedBeforeTheNextSave() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("places-critical-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let original = Data("unreadable-places".utf8)
        try original.write(to: url.appendingPathComponent("places.json"))
        let store = LocalDataStore(directory: url, removeLearningTrip: { _ in true })
        #expect(store.errorMessage != nil)
        let files = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        #expect(try files.contains {
            $0.lastPathComponent.hasPrefix("places-recovery-") && (try Data(contentsOf: $0)) == original
        })
    }

    @Test func compactedSamplesKeepDistanceAndNeverBridgeAGap() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        func sample(_ from: Double, _ to: Double) -> TripDistanceSample {
            TripDistanceSample(startedAt: start.addingTimeInterval(from), endedAt: start.addingTimeInterval(to),
                               distanceMeters: (to - from) * 20)
        }
        let driving = (0..<120).map { sample(Double($0), Double($0 + 1)) }
        let afterTunnel = (300..<360).map { sample(Double($0), Double($0 + 1)) }
        let compacted = TripDistanceSample.compacted(driving + afterTunnel)
        #expect(compacted.count < 12)
        #expect(abs(compacted.map(\.distanceMeters).reduce(0, +) - 3_600) < 0.001)
        #expect(compacted.allSatisfy { $0.endedAt.timeIntervalSince($0.startedAt) <= 30 })
        #expect(!compacted.contains { $0.startedAt < start.addingTimeInterval(120) && $0.endedAt > start.addingTimeInterval(120) })
    }

    @Test func roadDataCorridorStaysWithinTheQueryRadius() {
        let route = (0..<6_000).map { index in
            Coordinate(latitude: 52 + Double(index) * 0.0001, longitude: 21 + sin(Double(index) / 40) * 0.01)
        }
        let corridor = OpenStreetMapRoadDataProvider.corridor(route)
        #expect(corridor.count <= 700)
        #expect(corridor.first == route.first && corridor.last == route.last)
        let geometry = RouteProgressGeometry(coordinates: corridor)
        for point in stride(from: 0, to: route.count, by: 25).map({ route[$0] }) {
            #expect((geometry.nearestProjection(to: point)?.distanceFromRoute ?? .infinity) < 120)
        }
    }

    @Test func tunnelEstimateIsLimitedAndNeverReachesTheDestination() {
        func distance(speed: Double = 20, age: Double, length: Double = 5_000) -> Double? {
            TunnelProgressEstimator.distance(from: 1_000, speed: speed, age: age, routeLength: length)
        }
        #expect(distance(age: 30) == 1_600)
        #expect(distance(age: 600) == 2_800)
        #expect(distance(speed: 0, age: 30) == nil)
        #expect(distance(speed: .nan, age: 30) == nil)
        #expect(distance(age: 60, length: 1_500) == 1_400)
        #expect(distance(age: 10, length: 1_050) == nil)
    }
}
