import Foundation

struct RouteETAMarkerData: Equatable {
    let routeID: UUID
    let coordinate: Coordinate
    let timeText: String
    let isSelected: Bool
    var isFaster = false
    var accessibilityText: String
    /// Tylko podczas jazdy: mapa sama wybiera miejsce na widocznej części wariantu.
    var labelPath: RouteLabelPath?

    /// Podczas jazdy etykieta stoi tuż za rozjazdem i mówi, ile czasu zmienia skręt.
    /// Każdy narysowany wariant ma etykietę.
    @MainActor
    static func drivingMarkers(in state: NavigationState) -> [RouteETAMarkerData] {
        guard state.status == .navigating else { return [] }
        return state.alternativeMarkers.map { marker in
            RouteETAMarkerData(routeID: marker.routeID, coordinate: marker.coordinate,
                               timeText: marker.difference?.text ?? "inna trasa",
                               isSelected: false, isFaster: marker.difference?.isFaster == true,
                               accessibilityText: ["Alternatywna trasa", marker.difference?.spokenText]
                                   .compactMap { $0 }.joined(separator: ", "),
                               labelPath: marker.labelPath)
        }
    }

    @MainActor
    static func planningMarkers(in state: NavigationState) -> [RouteETAMarkerData] {
        guard state.status == .routePreview else { return [] }

        var routes = state.routeOptions
        if let selectedRoute = state.route,
           !routes.contains(where: { $0.id == selectedRoute.id }) {
            routes.append(selectedRoute)
        }
        guard !routes.isEmpty else { return [] }

        let selectedID = state.route?.id
        let orderedRoutes = routes.filter { $0.id != selectedID } + routes.filter { $0.id == selectedID }
        var placedCoordinates: [Coordinate] = []
        return orderedRoutes.compactMap { route in
            guard route.coordinates.count > 1, route.expectedTravelTime.isFinite else { return nil }
            let geometry = RouteProgressGeometry(route)
            guard geometry.length.isFinite, geometry.length > 0 else { return nil }
            let candidates = [0.5, 0.35, 0.65, 0.2, 0.8].compactMap { geometry.coordinate(at: geometry.length * $0) }
            guard let coordinate = candidates.max(by: { lhs, rhs in
                clearance(of: lhs, from: placedCoordinates) < clearance(of: rhs, from: placedCoordinates)
            }) else { return nil }
            placedCoordinates.append(coordinate)
            let totalMinutes = max(1, Int(ceil(route.expectedTravelTime / 60)))
            let hours = totalMinutes / 60
            let minutes = totalMinutes % 60
            let timeText: String
            if hours == 0 {
                timeText = "\(totalMinutes) min"
            } else if minutes == 0 {
                timeText = "\(hours) godz."
            } else {
                timeText = "\(hours) godz. \(minutes) min"
            }
            return RouteETAMarkerData(routeID: route.id,
                                      coordinate: coordinate,
                                      timeText: timeText,
                                      isSelected: route.id == selectedID,
                                      accessibilityText: (route.id == selectedID
                                          ? "Wybrana trasa, " : "Alternatywna trasa, ") + timeText)
        }
    }

    private static func clearance(of coordinate: Coordinate, from placedCoordinates: [Coordinate]) -> Double {
        guard !placedCoordinates.isEmpty else { return .infinity }
        return placedCoordinates.map { coordinate.distance(to: $0) }.min() ?? .infinity
    }
}

struct RouteLegGeometry {
    let targetID: UUID?
    let active: [Coordinate]
    let continuation: [Coordinate]
}

nonisolated struct RouteGeometrySplit {
    let completed: [Coordinate]
    let remaining: [Coordinate]
}

nonisolated enum RouteGeometrySplitter {
    static func length(of coordinates: [Coordinate]) -> Double {
        zip(coordinates, coordinates.dropFirst())
            .reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    static func split(_ coordinates: [Coordinate], atDistance distance: Double) -> RouteGeometrySplit {
        guard coordinates.count > 1 else {
            return RouteGeometrySplit(completed: [], remaining: coordinates)
        }

        let target = max(0, distance.isFinite ? distance : 0)
        let totalLength = length(of: coordinates)
        guard target > 0 else {
            return RouteGeometrySplit(completed: [], remaining: coordinates)
        }
        guard target < totalLength else {
            return RouteGeometrySplit(completed: coordinates, remaining: [])
        }

        var traversed = 0.0
        for index in 0..<(coordinates.count - 1) {
            let start = coordinates[index]
            let end = coordinates[index + 1]
            let segmentLength = start.distance(to: end)
            guard segmentLength > 0 else { continue }
            if traversed + segmentLength >= target {
                let fraction = (target - traversed) / segmentLength
                let boundary = Coordinate(
                    latitude: start.latitude + (end.latitude - start.latitude) * fraction,
                    longitude: start.longitude + (end.longitude - start.longitude) * fraction)
                var completed = Array(coordinates.prefix(index + 1))
                if (completed.last?.distance(to: boundary) ?? .infinity) > 0.5 {
                    completed.append(boundary)
                }
                var remaining = [boundary]
                for coordinate in coordinates.dropFirst(index + 1) where
                    (remaining.last?.distance(to: coordinate) ?? .infinity) > 0.5 {
                    remaining.append(coordinate)
                }
                return RouteGeometrySplit(completed: completed, remaining: remaining)
            }
            traversed += segmentLength
        }

        return RouteGeometrySplit(completed: coordinates, remaining: [])
    }
}

/// Route colors use measured TomTom intervals only; completed intervals stay gray.
enum RouteTrafficMapGeometry {
    /// Stable measurements for render invalidation; moving the car does not change traffic data.
    static func measuredSegments(in state: NavigationState) -> [RouteTrafficSegment] {
        let navigating = state.status == .navigating || state.status == .rerouting
        let preview = state.status == .routePreview && state.journeyTimeMode == .now
        guard state.transportMode == .car, navigating || preview,
              let route = state.route, let traffic = state.traffic,
              Date().timeIntervalSince(traffic.updatedAt) <= 240 else { return [] }
        let measured = traffic.routeColorSegments.isEmpty ? traffic.routeFlowSegments : traffic.routeColorSegments
        return measured.filter { $0.routeID == route.id }
    }

    struct ColoredLine {
        let coordinates: [Coordinate]
        let colorHex: UInt32
    }

    /// Partition the base line itself: no blue geometry beneath measured colors.
    static func coloredLine(_ geometry: RouteProgressGeometry, from start: Double, through end: Double,
                            segments: [RouteTrafficSegment], defaultColor: UInt32) -> [ColoredLine] {
        guard geometry.coordinates.count > 1, end > start else { return [] }
        let boundaries = Set([start, end] + segments.flatMap {
            [max(start, min(end, $0.startDistance)), max(start, min(end, $0.endDistance))]
        }).sorted()
        return zip(boundaries, boundaries.dropFirst()).compactMap { lower, upper in
            guard upper - lower > 0.5 else { return nil }
            let midpoint = (lower + upper) / 2
            let color = segments.last(where: {
                $0.startDistance <= midpoint && $0.endDistance >= midpoint
            })?.colorHex ?? defaultColor
            let points = geometry.corridor(from: lower, through: upper)
            return points.count > 1 ? ColoredLine(coordinates: points, colorHex: color) : nil
        }
    }
}

enum RouteMapGeometry {
    static func activeLeg(in route: [Coordinate], from position: Coordinate?, through stops: [Destination]) -> RouteLegGeometry {
        guard let (stop, projection) = nextStop(in: route, from: position, through: stops) else {
            return RouteLegGeometry(targetID: nil, active: route, continuation: [])
        }

        let segment = min(projection.segment, route.count - 2)
        var active = Array(route.prefix(segment + 1))
        if active.last?.distance(to: projection.coordinate) ?? .infinity > 0.5 {
            active.append(projection.coordinate)
        }

        var continuation = [projection.coordinate]
        for coordinate in route.dropFirst(segment + 1) {
            if continuation.last?.distance(to: coordinate) ?? .infinity > 0.5 {
                continuation.append(coordinate)
            }
        }

        return RouteLegGeometry(targetID: stop.id, active: active, continuation: continuation)
    }

    /// Only the next stop, without copying the line. The map asks for it on every update.
    static func nextStop(in route: [Coordinate], from position: Coordinate?,
                         through stops: [Destination]) -> (Destination, RouteProjection)? {
        guard route.count > 1, !stops.isEmpty else { return nil }
        let geometry = RouteProgressGeometry(coordinates: route)
        let currentDistance = position.flatMap { geometry.nearestProjection(to: $0)?.alongRoute } ?? 0
        return stops
            .compactMap { stop -> (Destination, RouteProjection)? in
                guard let projection = geometry.project(stop.coordinate, within: 1_000),
                      projection.distanceFromRoute <= 1_000,
                      projection.alongRoute > currentDistance + 30 else { return nil }
                return (stop, projection)
            }
            .min { $0.1.alongRoute < $1.1.alongRoute }
    }

    static func dashedSegments(_ coordinates: [Coordinate], dashLength: Double = 18, gapLength: Double = 10) -> [[Coordinate]] {
        guard coordinates.count > 1 else { return [] }
        var segments: [[Coordinate]] = []
        var current: [Coordinate] = []
        var drawing = true
        var remaining = dashLength

        for index in 0..<(coordinates.count - 1) {
            let start = coordinates[index]
            let end = coordinates[index + 1]
            let length = start.distance(to: end)
            guard length > 0 else { continue }
            var consumed = 0.0

            while consumed < length {
                let step = min(remaining, length - consumed)
                let from = interpolate(start, end, fraction: consumed / length)
                let to = interpolate(start, end, fraction: (consumed + step) / length)
                if drawing {
                    if current.isEmpty {
                        current.append(from)
                    } else if current.last!.distance(to: from) > 0.5 {
                        current.append(from)
                    }
                    current.append(to)
                }

                consumed += step
                remaining -= step
                if remaining <= 0.0001 {
                    if drawing, current.count > 1 { segments.append(current) }
                    if drawing { current = [] }
                    drawing.toggle()
                    remaining = drawing ? dashLength : gapLength
                }
            }
        }

        if drawing, current.count > 1 { segments.append(current) }
        return segments
    }

    private static func interpolate(_ start: Coordinate, _ end: Coordinate, fraction: Double) -> Coordinate {
        Coordinate(latitude: start.latitude + (end.latitude - start.latitude) * fraction,
                   longitude: start.longitude + (end.longitude - start.longitude) * fraction)
    }
}

struct RouteProgress {
    /// Measured along the route line, like the positions of signs, traffic and stops.
    var traveledDistance: Double
    var remainingDistance: Double
    var remainingTime: TimeInterval
    var distanceToNextManeuver: Double
    var nextManeuver: Maneuver?
    var geometryProgress: Double = 0
    var geometryRouteID: UUID?
}
