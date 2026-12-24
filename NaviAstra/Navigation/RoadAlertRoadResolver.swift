import Foundation

/// Associates a device with a road before checking the user's route. The nearest
/// route alone cannot distinguish neighboring carriageways or a service road.
nonisolated enum RoadAlertRoadResolver {
    static func context(at point: Coordinate, roads: [OSMRoadSpeedSegment],
                        requireDirection: Bool) -> RoadSignRouteContext? {
        let candidates = RoadSegmentIndex.roads(roads, near: point, within: 25).compactMap { road -> (OSMRoadSpeedSegment, Double)? in
            guard let match = MapMatcher.project(point, onto: road.coordinates),
                  match.distanceFromRoute <= 25 else { return nil }
            return (road, match.distanceFromRoute)
        }.sorted { $0.1 < $1.1 }
        guard let best = candidates.first,
              candidates.count == 1 || candidates[1].1 > best.1 + 3 else { return nil }
        let direction: Bool?
        switch best.0.tags["oneway"] {
        case "yes", "1", "true": direction = true
        case "-1": direction = false
        default:
            if best.0.tags["junction"] == "roundabout" { direction = true }
            else if requireDirection { return nil }
            else { direction = nil }
        }
        return RoadSignRouteContext(road: best.0.coordinates, forward: direction,
                                    travelBearing: nil, roadID: best.0.id)
    }

    enum DriverRoad: Equatable {
        /// No mapped road is near, so the data says nothing about this place.
        case unmapped
        /// The nearest road is not the one the route follows.
        case otherRoad
        /// The way is unknown where two ways of the same road meet.
        case onRoute(wayID: Int64?)
    }

    /// Checks whether the driver is on the road used by the route.
    /// OpenStreetMap divides one street into many ways and joins every side street to it, so near
    /// each junction several roads are equally close. That alone is not a doubt about the street.
    static func driverRoad(at point: Coordinate, route: [Coordinate],
                           roads: [OSMRoadSpeedSegment]) -> DriverRoad {
        let nearby = RoadSegmentIndex.roads(roads, near: point, within: 25).compactMap {
            road -> (road: OSMRoadSpeedSegment, position: RouteProjection)? in
            guard let position = MapMatcher.project(point, onto: road.coordinates),
                  position.distanceFromRoute <= 25 else { return nil }
            return (road, position)
        }.sorted { $0.position.distanceFromRoute < $1.position.distanceFromRoute }
        guard let nearest = nearby.first else { return .unmapped }
        let geometry = RouteProgressGeometry(coordinates: route)
        guard let onRoute = geometry.project(point), onRoute.distanceFromRoute <= 20,
              let before = geometry.coordinate(at: max(0, onRoute.alongRoute - 6)),
              let after = geometry.coordinate(at: min(geometry.length, onRoute.alongRoute + 6)) else { return .otherRoad }
        // Candidates the position cannot tell apart; crossing and opposite roads are not the route.
        let candidates = nearby.filter { candidate in
            guard candidate.position.distanceFromRoute <= nearest.position.distanceFromRoute + 3 else { return false }
            let a = candidate.road.coordinates[candidate.position.segment]
            let b = candidate.road.coordinates[candidate.position.segment + 1]
            guard RoadGeometryAlignment.isAligned(a, b, before, after) else { return false }
            return switch direction(of: candidate.road) {
            case .some(let forward):
                RoadGeometryAlignment.isAligned(forward ? a : b, forward ? b : a, before, after, directed: true)
            case .none: true
            }
        }
        guard let selected = candidates.first else { return .otherRoad }
        // Two parallel roads remain a doubt. Consecutive ways of one road meet at a node nearby.
        guard candidates.dropFirst().allSatisfy({ meets($0.road, selected.road, near: point) }) else { return .otherRoad }
        let distance = candidates.compactMap {
            MapMatcher.project(onRoute.coordinate, onto: $0.road.coordinates)?.distanceFromRoute
        }.min() ?? .infinity
        guard distance <= 8 else { return .otherRoad }
        // The route may run along another mapped road beside the driver.
        let ids = Set(candidates.map(\.road.id))
        let hasCloserRoad = RoadSegmentIndex.roads(roads, near: onRoute.coordinate, within: distance).contains { road in
            guard !ids.contains(road.id),
                  let other = MapMatcher.project(onRoute.coordinate, onto: road.coordinates) else { return false }
            return other.distanceFromRoute + 2 < distance && !meets(road, selected.road, near: point)
        }
        guard !hasCloserRoad else { return .otherRoad }
        return .onRoute(wayID: candidates.count == 1 ? selected.road.id : nil)
    }

    private static func direction(of road: OSMRoadSpeedSegment) -> Bool? {
        switch road.tags["oneway"] {
        case "yes", "1", "true": true
        case "-1": false
        default: road.tags["junction"] == "roundabout" ? true : nil
        }
    }

    private static func meets(_ first: OSMRoadSpeedSegment, _ second: OSMRoadSpeedSegment,
                              near point: Coordinate) -> Bool {
        [second.coordinates.first, second.coordinates.last].contains { end in
            guard let end, end.distance(to: point) <= 30 else { return false }
            return first.coordinates.first == end || first.coordinates.last == end
        }
    }

    static func belongsToRoute(_ context: RoadSignRouteContext, at point: Coordinate,
                               route: [Coordinate], roads: [OSMRoadSpeedSegment]) -> Bool {
        guard let routePoint = RouteProgressGeometry(coordinates: route).nearestProjection(to: point)?.coordinate,
              let selected = MapMatcher.project(routePoint, onto: context.road) else { return false }
        // Reject a parallel route that is closer to another mapped road, even if
        // both road centerlines fit the geometric tolerance.
        return !RoadSegmentIndex.roads(roads, near: routePoint, within: selected.distanceFromRoute).contains { road in
            guard road.id != context.roadID,
                  let other = MapMatcher.project(routePoint, onto: road.coordinates) else { return false }
            return other.distanceFromRoute + 2 < selected.distanceFromRoute
        }
    }

    static func sectionType(at point: Coordinate, otherEnd: Coordinate,
                            context: RoadSignRouteContext) -> RoadAlertType? {
        guard let forward = context.forward,
              let here = MapMatcher.project(point, onto: context.road),
              let other = MapMatcher.project(otherEnd, onto: context.road),
              here.distanceFromRoute <= 25, other.distanceFromRoute <= 25,
              abs(here.alongRoute - other.alongRoute) > 3 else { return nil }
        return (forward ? here.alongRoute > other.alongRoute : here.alongRoute < other.alongRoute)
            ? .averageSpeedEnd : .averageSpeedStart
    }
}
