import Foundation

extension NavigationSession {
    /// Wywoływane po każdym odczycie GPS, zanim sygnał zdąży zaniknąć.
    func prepareSignalLossPrediction(match: RouteMatch?, isAmbiguous: Bool, location: NavigationLocation) {
        let available = state.transportMode == .car && state.route?.journey == nil
            && state.status == .navigating
            && SignalLossPrediction.available(match: match, isAmbiguous: isAmbiguous, location: location,
                                              deviation: state.deviationState)
        let prediction = available ? SignalLossPrediction.open : .none
        if state.signalLossPrediction != prediction { state.signalLossPrediction = prediction }
    }

    /// Prowadzi dalej po trasie bez GPS: przesuwa manewry, odległości, czas i komunikaty.
    /// Zmierzona pozycja, wykrywanie zjazdu z trasy i przyjazd czekają na prawdziwy odczyt.
    /// Zwraca `false`, gdy nie ma pewnego punktu wyjścia albo minął czas przewidywania.
    func predictProgress(after age: TimeInterval) -> Bool {
        guard state.status == .navigating, state.signalLossPrediction.duration > 0,
              let route = state.route, let location = state.location,
              let match = state.routeMatch, match.routeID == route.id,
              match.locationTimestamp == location.timestamp else { return false }
        let geometry = routeProgressTracker.cameraGeometry(for: route)
        guard geometry.length > 0 else { return false }
        let start = match.match.projection.alongRoute
        if state.predictedRouteDistance == nil,
           let tunnel = SignalLossPrediction.tunnel(in: state.roadAlertRoadSegments ?? [], on: geometry,
                                                    after: start, speed: location.speed) {
            state.signalLossPrediction = tunnel
        }
        let prediction = state.signalLossPrediction
        // Po upływie limitu ostatnie szacowane miejsce zostaje, żeby mapa nie cofała się do wjazdu.
        guard age <= prediction.duration else { return false }
        let distance = max(state.predictedRouteDistance ?? 0, prediction.distance(
            from: start, speed: location.speed, elapsed: age, length: geometry.length))
        state.predictedRouteDistance = distance
        updateRouteAlertVisibility()
        publishPredictedProgress(on: route, geometry: geometry, at: distance, speed: location.speed)
        refreshRouteAlternatives()
        return true
    }

    private func publishPredictedProgress(on route: NavigationRoute, geometry: RouteProgressGeometry,
                                          at distance: Double, speed: Double) {
        let positions = geometry.cumulativeDistances
        func position(_ maneuver: Maneuver) -> Double? {
            positions.indices.contains(maneuver.shapeIndex) ? positions[maneuver.shapeIndex] : nil
        }
        let next = route.maneuvers.first { (position($0) ?? 0) > distance }
        let maneuverDistance = next.flatMap(position).map { max(0, $0 - distance) } ?? 0
        let following = next.flatMap { current in
            route.maneuvers.first { $0.shapeIndex > current.shapeIndex && $0.kind != .becomes }
        }
        let followingDistance = next.flatMap { current in
            following.map { geometry.distance(from: current.shapeIndex, through: $0.shapeIndex) }
        }
        state.laneGuidance = next.flatMap { LaneGuidanceEngine.guidance(for: $0) }
        state.guidanceQuality = next.map {
            GuidanceQualityEngine.evaluate(maneuver: $0, followingDistance: followingDistance,
                                           speed: speed, mode: state.transportMode)
        }
        let fraction = max(0, min(1, distance / geometry.length))
        let pace = roadETAPaceTracker.multiplier
        let estimate = routeProgressTracker.estimateRoadETA(route: route, from: distance,
                                                            traffic: state.traffic, paceMultiplier: pace)
        let remainingTime = max(0, estimate.isFinite ? estimate : routeProgressTracker.estimateRoadETA(
            route: route, from: distance, traffic: nil, paceMultiplier: pace))
        state.progress = RouteProgress(traveledDistance: distance,
                                       remainingDistance: route.distance * (1 - fraction),
                                       remainingTime: remainingTime,
                                       distanceToNextManeuver: maneuverDistance, nextManeuver: next,
                                       geometryProgress: max(fraction, state.routeGeometryProgress),
                                       geometryRouteID: route.id)
        state.estimatedArrival = Date().addingTimeInterval(remainingTime)

        guard let next, state.voiceEnabled else { return }
        voice.announce(next,
                       coordinate: route.coordinates.indices.contains(next.shapeIndex)
                           ? route.coordinates[next.shapeIndex] : nil,
                       distance: maneuverDistance, speed: max(0, speed),
                       quality: state.guidanceQuality, lanes: state.laneGuidance, following: following)
    }

    /// Pozycja dla kamery. Czas odczytu pozostaje prawdziwy, więc nikt nie uzna jej za pomiar.
    func predictedCameraLocation(from location: NavigationLocation, after age: TimeInterval) -> NavigationLocation {
        guard let route = state.route, let distance = state.predictedRouteDistance else {
            return CameraPlanner.predictedLocation(from: location, elapsed: age, route: state.route)
        }
        let geometry = routeProgressTracker.cameraGeometry(for: route)
        guard let coordinate = geometry.coordinate(at: distance) else { return location }
        return NavigationLocation(coordinate: coordinate, speed: location.speed,
                                  course: geometry.bearing(at: distance, lookAhead: 20) ?? location.course,
                                  accuracy: location.accuracy + age * 3, timestamp: location.timestamp,
                                  speedAccuracy: location.speedAccuracy, courseAccuracy: location.courseAccuracy)
    }
}
