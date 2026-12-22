import Foundation
import Testing
@testable import NaviAstra

@MainActor
struct ActiveStopOrderCriticalTests {
    @Test func reorderedStopsAreRoutedInTheNewOrderWithoutTheVisitedOne() async throws {
        let provider = StopOrderProvider()
        let session = NavigationSession(dependencies: .live(
            routeEndpoint: URL(string: "https://routing.invalid")!, trafficAPIKey: nil))
        session.routeProvider = provider
        session.trafficProvider = nil
        session.plannedTripCalculation = true
        session.appIsForeground = false
        session.voice.setEnabled(false)
        session.state.voiceEnabled = false
        session.state.transportMode = .walking
        func stop(_ name: String, _ latitude: Double) -> Destination {
            Destination(name: name, coordinate: Coordinate(latitude: latitude, longitude: 21))
        }
        let visited = stop("Odwiedzony", 52.002), near = stop("Bliższy", 52.01), far = stop("Dalszy", 52.015)
        let destination = stop("Cel", 52.02)
        let route = StopOrderProvider.route([Coordinate(latitude: 52, longitude: 21), destination.coordinate])
        let here = Coordinate(latitude: 52.005, longitude: 21)
        let now = Date()
        session.state.route = route
        session.state.routeOptions = [route]
        session.state.destination = destination
        session.state.waypoints = [visited, near, far]
        session.state.status = .navigating
        session.state.location = NavigationLocation(coordinate: here, speed: 1.5, course: 0, accuracy: 5, timestamp: now)
        let projection = try #require(MapMatcher.project(here, onto: route.coordinates))
        session.state.routeMatch = NavigationRouteMatch(routeID: route.id, locationTimestamp: now,
                                                        match: RouteMatch(projection: projection, confidence: 1))

        // A failed request must not lose the order for the next recalculation.
        provider.fails = true
        await session.moveWaypoint(far.id, by: -1)
        #expect(provider.stops == [far, near].map(\.coordinate))
        #expect(session.unvisitedStops(from: here).map(\.id) == [far.id, near.id])

        provider.fails = false
        await session.reroute(from: here)
        #expect(provider.stops == [far, near].map(\.coordinate))
        #expect(session.state.waypoints.map(\.id) == [visited.id, far.id, near.id])
        #expect(session.state.pendingWaypointIDs.isEmpty)
    }
}

@MainActor
private final class StopOrderProvider: AdvancedRouteProvider {
    private(set) var stops: [Coordinate] = []
    var fails = false

    static func route(_ coordinates: [Coordinate]) -> NavigationRoute {
        let distance = zip(coordinates, coordinates.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        return NavigationRoute(coordinates: coordinates, distance: distance,
                               expectedTravelTime: distance / 1.5, maneuvers: [])
    }

    func calculateRoutes(from: Coordinate, to: Coordinate, mode: TransportMode) async throws -> [NavigationRoute] {
        try await calculateRoutes(from: from, to: to, through: [], mode: mode,
                                  preferences: RoutingPreferences(), avoiding: [])
    }

    func calculateRoutes(from: Coordinate, to: Coordinate, through: [Coordinate], mode: TransportMode,
                         preferences: RoutingPreferences, avoiding: [Coordinate]) async throws -> [NavigationRoute] {
        stops = through
        if fails { throw RoutingError.network }
        return [Self.route([from] + through + [to])]
    }

    func optimizedWaypointOrder(from: Coordinate, to: Coordinate, waypoints: [Destination], mode: TransportMode,
                                preferences: RoutingPreferences) async throws -> [Int] { [] }
}
