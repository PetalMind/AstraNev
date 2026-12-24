import Foundation

extension NavigationSession {
    /// Distance to the next planned stop. Projections are cached until the route or stops change.
    private func nextStop(on route: NavigationRoute, after traveled: Double)
        -> (destination: Destination, distance: Double, isCharging: Bool)? {
        let charging = state.routingPreferences.evPlanningEnabled ? state.evChargingStops : []
        let stops = state.waypoints + charging
        guard !stops.isEmpty else { return nil }
        let coordinates = stops.map { state.waypointNavigationTargets[$0.id]?.coordinate ?? $0.coordinate }
        if projectedStopsRouteID != route.id || projectedStopCoordinates != coordinates {
            projectedStopsRouteID = route.id
            projectedStopCoordinates = coordinates
            let geometry = RouteProgressGeometry(route)
            projectedStopDistances = coordinates.map { geometry.nearestProjection(to: $0)?.alongRoute }
        }
        return stops.indices.compactMap { index in
            guard let position = projectedStopDistances[index], position >= traveled else { return nil }
            return (stops[index], position - traveled, index >= state.waypoints.count)
        }.min { $0.1 < $1.1 }
    }

    func updateProgress(reuseJourneyMatch: Bool = false) {
        defer { updateLiveActivity() }
        let journeyProgress = updateJourneyVoiceProgress(reuseExistingMatch: reuseJourneyMatch)
        if state.transportMode == .transit,
           let route = state.route, let journey = route.journey {
            state.routeMatch = nil
            state.mapMatchingResult = nil
            state.laneGuidance = nil
            state.guidanceQuality = nil
            state.routeReliability = nil
            state.etaConfidence = nil
            let isActive = state.status == .navigating || state.status == .rerouting
            let transitProgress = journeyProgress

            let progressFraction = transitProgress?.routeFraction ??
                (isActive
                    ? max(0, min(1, 1 - journey.arrival.timeIntervalSinceNow / max(1, route.expectedTravelTime)))
                    : 0)
            let geometryProgress = routeProgressTracker.displayedGeometryProgress(
                routeID: route.id,
                candidate: progressFraction,
                canAdvance: isActive,
                isNavigationActive: isActive)
            let scheduledArrival = journey.arrival
            var estimatedArrival = scheduledArrival
            if let tripID = transitTripDetailsID,
               let leg = journey.legs.first(where: { $0.tripID == tripID }),
               let alightingStop = leg.transitStops.last,
               let liveStop = (transitTripDetails?.pastStops ?? [])
                    .first(where: { $0.stopID == alightingStop.stopID }) ??
                    (transitTripDetails?.nextStops ?? []).first(where: { $0.stopID == alightingStop.stopID }) {
                estimatedArrival = scheduledArrival.addingTimeInterval(
                    liveStop.arrival.timeIntervalSince(alightingStop.arrival))
            }
            let remainingTime = isActive
                ? max(0, estimatedArrival.timeIntervalSinceNow)
                : route.expectedTravelTime
            state.progress = RouteProgress(traveledDistance: route.distance * progressFraction,
                                           remainingDistance: route.distance * (1 - progressFraction),
                                           remainingTime: remainingTime,
                                           distanceToNextManeuver: .infinity,
                                           nextManeuver: nil,
                                           geometryProgress: geometryProgress,
                                           geometryRouteID: route.id)
            state.estimatedArrival = isActive ? estimatedArrival : Date().addingTimeInterval(remainingTime)

            let destinationCoordinate = state.destination.map { destinationRouteCoordinate(for: $0) }
                ?? route.coordinates.last
            if isActive, let destinationCoordinate, let location = state.location,
               arrivalDetector.observe(location, destinationDistance: location.coordinate.distance(to: destinationCoordinate),
                                       remainingDistance: state.progress?.remainingDistance ?? .infinity, mode: .transit) {
                arriveAtDestination()
                return
            }
            if isActive, let transitProgress {
                updateTransitVoice(for: transitProgress, journey: journey)
            }
            return
        }
        guard let route = state.route, let location = state.location else {
            arrivalDetector.reset()
            state.routeMatch = nil
            state.mapMatchingResult = nil
            state.laneGuidance = nil
            state.guidanceQuality = nil
            state.routeReliability = nil
            state.etaConfidence = nil
            return
        }
        // Dane o ruchu i znakach odświeżają postęp także w tunelu. Stary odczyt nie może wtedy
        // cofnąć prowadzenia do miejsca, w którym zniknął sygnał.
        guard state.predictedRouteDistance == nil else { return }
        let previousMatch = previousRouteMatch?.routeID == route.id ? previousRouteMatch : nil
        guard let measurement = routeProgressTracker.measureRoadProgress(
            route: route,
            location: location,
            previousMatch: previousMatch?.projection,
            previousTimestamp: previousMatch?.timestamp) else {
            arrivalDetector.reset()
            state.routeMatch = nil
            state.mapMatchingResult = nil
            state.laneGuidance = nil
            state.guidanceQuality = nil
            state.routeReliability = nil
            state.etaConfidence = nil
            return
        }
        let projection = measurement.projection
        let routeMatch = measurement.matchedRoute
        state.mapMatchingResult = measurement.matching
        if (routeMatch?.confidence ?? 0) >= 0.25, measurement.matching?.ambiguous != true {
            previousRouteMatch = (route.id, projection, location.timestamp)
        }
        state.routeMatch = NavigationRouteMatch(
            routeID: route.id,
            locationTimestamp: location.timestamp,
            match: routeMatch ?? RouteMatch(projection: projection, confidence: 0),
            isAmbiguous: measurement.matching?.ambiguous ?? true)
        if MapDisplayPriorityEngine.canPresentRouteAlerts(state),
           let zone = state.roadSafetyAlerts.last(where: {
               $0.type == .trafficZoneSign && ($0.distanceAlongRoute ?? .infinity) <= projection.alongRoute
           }), state.lastPassedRoadZoneID != zone.id {
            state.lastPassedRoadZoneID = zone.id
            if projection.alongRoute - (zone.distanceAlongRoute ?? 0) <= 40 {
                state.roadZoneNotice = zone
                state.roadZoneNoticeExpiresAt = .now.addingTimeInterval(3)
            }
        }
        let geometryProgress = routeProgressTracker.displayedGeometryProgress(
            routeID: route.id,
            candidate: measurement.geometryFraction,
            canAdvance: measurement.canAdvanceGeometryProgress,
            isNavigationActive: state.status == .navigating || state.status == .rerouting)
        let next = measurement.nextManeuver
        let maneuverDistance = measurement.distanceToNextManeuver
        state.laneGuidance = next.flatMap { LaneGuidanceEngine.guidance(for: $0) }
        let following = next.flatMap { current in
            route.maneuvers.first { $0.shapeIndex > current.shapeIndex && $0.kind != .becomes }
        }
        let followingDistance: Double? = next.flatMap { current in
            following.map {
                routeProgressTracker.cameraGeometry(for: route).distance(
                    from: current.shapeIndex, through: $0.shapeIndex)
            }
        }
        state.guidanceQuality = next.map { GuidanceQualityEngine.evaluate(maneuver: $0,
            followingDistance: followingDistance, speed: location.speed, mode: state.transportMode) }
        if state.transportMode == .car {
            let reliability = RouteReliability.evaluate(route: route, from: measurement.etaProgressDistance,
                through: measurement.etaProgressDistance + RouteTrafficMonitor.lookAheadDistance(for: route, progress: state.progress),
                traffic: state.traffic, geometry: routeProgressTracker.cameraGeometry(for: route))
            state.routeReliability = reliability
            state.etaConfidence = ETAConfidence.evaluate(reliability, gpsConfidence: routeMatch?.confidence)
        }

        // The server's length differs from the drawn line, on long routes by over a kilometre.
        // Positions are measured along the line; only the remainder uses the server's length.
        let remainingDistance = route.distance * max(0, 1 - measurement.geometryFraction)
        let paceMultiplier = roadETAPaceTracker.observe(route: route,
            distance: measurement.etaProgressDistance, location: location,
            reliable: (routeMatch?.confidence ?? 0) >= 0.5 && measurement.matching?.ambiguous != true,
            isNavigating: state.status == .navigating)
        let estimate = routeProgressTracker.estimateRoadETA(route: route, from: measurement.etaProgressDistance,
                                            traffic: state.traffic, paceMultiplier: paceMultiplier)
        // A closure triggers rerouting separately; retain a finite display while it is calculated.
        let remainingTime = estimate.isFinite ? estimate : routeProgressTracker.estimateRoadETA(
            route: route, from: measurement.etaProgressDistance, traffic: nil, paceMultiplier: paceMultiplier)
        state.progress = RouteProgress(traveledDistance: measurement.etaProgressDistance,
                                       remainingDistance: remainingDistance,
                                       remainingTime: max(0, remainingTime),
                                       distanceToNextManeuver: max(0, maneuverDistance), nextManeuver: next,
                                       geometryProgress: geometryProgress,
                                       geometryRouteID: route.id)
        if state.status == .routePreview, state.journeyTimeMode == .arriveBy {
            state.estimatedArrival = state.journeyTargetTime
        } else if state.status == .routePreview, state.journeyTimeMode == .departAt {
            state.estimatedArrival = state.journeyTargetTime.addingTimeInterval(route.expectedTravelTime)
        } else {
            state.estimatedArrival = Date().addingTimeInterval(max(0, remainingTime))
        }
        guard state.status == .navigating || state.status == .rerouting else { return }
        guard abs(location.timestamp.timeIntervalSinceNow) <= 10 else {
            arrivalDetector.reset()
            return
        }
        if reachedRoadDestination(route: route, measurement: measurement, location: location) {
            arriveAtDestination()
            return
        }
        if let next, state.voiceEnabled,
           (routeMatch?.confidence ?? 0) >= 0.25, measurement.matching?.ambiguous != true {
            let maneuverCoordinate = route.coordinates.indices.contains(next.shapeIndex)
                ? route.coordinates[next.shapeIndex] : nil
            voice.announce(next, coordinate: maneuverCoordinate,
                           distance: max(0, maneuverDistance), speed: max(0, location.speed),
                           quality: state.guidanceQuality, lanes: state.laneGuidance, following: following)
            if let stop = nextStop(on: route, after: projection.alongRoute) {
                voice.announceStop(named: stop.destination.name, isCharging: stop.isCharging,
                                   distance: stop.distance, id: stop.destination.id)
            }
        }
        if state.voiceEnabled, state.transportMode == .car, state.voicePreferences.verbosity != .concise,
           UserDefaults.standard.object(forKey: "speedWarningsEnabled") as? Bool ?? true,
           let limit = drivingSpeedLimit(at: location),
           speedLimitReminder.shouldRemind(speed: location.speed, limit: limit, at: location.timestamp) {
            voice.announceSpeedLimitExceeded(limit: limit, at: location.timestamp)
        }
        if state.voiceEnabled, MapDisplayPriorityEngine.canPresentRouteAlerts(state) {
            for alert in MapDisplayPriorityEngine.upcomingAlerts(in: state) {
                guard let alongRoute = alert.distanceAlongRoute else { continue }
                let distance = alongRoute - projection.alongRoute
                if distance >= 0 && distance <= 1_200 {
                    voice.announce(alert, distance: distance, speed: location.speed)
                }
            }
            if let snapshot = state.traffic,
               Date().timeIntervalSince(snapshot.updatedAt) <= 180 {
                for incident in SafetyAlertEngine.alerts(in: snapshot.incidents) {
                    guard let distance = distanceToTrafficIncident(incident, on: route,
                                                                  after: projection.alongRoute),
                          distance >= 0, distance <= 1_200 else { continue }
                    voice.announce(incident, distance: distance, speed: location.speed)
                }
            }
            if let snapshot = state.traffic {
                for incident in RouteTrafficMonitor.flowNotices(in: snapshot, on: route) {
                    guard let start = incident.distanceAlongRoute, start > projection.alongRoute else { continue }
                    voice.announce(incident, distance: start - projection.alongRoute, speed: location.speed)
                }
            }
        }
        let hasSustainedDeparture = offRouteDetector.shouldRequestReroute(
            location: location,
            route: route,
            projection: routeMatch?.projection ?? projection,
            matchConfidence: routeMatch?.confidence ?? 0)
        state.deviationState = offRouteDetector.deviationState
        prepareSignalLossPrediction(match: routeMatch, isAmbiguous: measurement.matching?.ambiguous ?? true,
                                    location: location)
        refreshRouteAlternatives()
        if hasSustainedDeparture,
           Date().timeIntervalSince(rerouteController.lastReroute) > 20,
           state.status != .rerouting {
            rerouteController.recordRerouteRequest()
            resetOffRouteEvidence()
            Task { await reroute(from: location.coordinate) }
        }
    }

    func updateJourneyVoiceProgress(reuseExistingMatch: Bool = false) -> TransitNavigationProgress? {
        guard usesJourneyVoiceGuidance,
              let route = state.route, let journey = route.journey else {
            state.transitProgress = nil
            return nil
        }
        let isActive = state.status == .navigating || state.status == .rerouting
        let tracked: TransitNavigationProgress?
        if reuseExistingMatch {
            tracked = state.transitProgress
        } else {
            tracked = state.location.flatMap {
                routeProgressTracker.transitProgress(
                    route: route,
                    at: $0.coordinate,
                    accuracy: $0.accuracy,
                    previousLegIndex: lastTransitProgressLegIndex)
            }
        }
        if let tracked { lastTransitProgressLegIndex = tracked.legIndex }
        if let projection = tracked?.routeProjection, let location = state.location {
            previousRouteMatch = (route.id, projection, location.timestamp)
        } else {
            previousRouteMatch = nil
        }
        var progress = tracked
        if var matched = progress, journey.legs.indices.contains(matched.legIndex) {
            let leg = journey.legs[matched.legIndex]
            if leg.mode.uppercased() == "WALK" {
                resetTransitRideConfirmation()
            } else if isActive, let location = state.location {
                let isOnVehicle = confirmTransitRide(progress: matched, leg: leg, location: location)
                if isOnVehicle, let tripID = leg.tripID,
                   let vehicle = currentTransitVehicle(for: tripID),
                   let vehicleProgress = routeProgressTracker.transitProgress(
                    route: route,
                    at: vehicle.coordinate,
                    accuracy: 80,
                    previousLegIndex: matched.legIndex),
                   vehicleProgress.legIndex == matched.legIndex {
                    matched = vehicleProgress
                }
                matched.isOnVehicle = isOnVehicle
                progress = matched
            }
        }
        state.transitProgress = progress
        return progress
    }

    private func reachedRoadDestination(route: NavigationRoute, measurement: RouteProgressMeasurement,
                                        location: NavigationLocation) -> Bool {
        guard let end = route.coordinates.last else { arrivalDetector.reset(); return false }
        let mode = state.transportMode
        if mode != .car {
            let target = state.destination.map { destinationRouteCoordinate(for: $0) } ?? end
            return arrivalDetector.observe(location, destinationDistance: location.coordinate.distance(to: target),
                remainingDistance: state.progress?.remainingDistance ?? .infinity, mode: mode)
        }
        // Use the current fix on the actual approach, not displayed/stabilized progress.
        // A car can stop beside a POI well before reaching its parking entrance.
        let remaining = measurement.geometryLength - measurement.projection.alongRoute
        let distanceToEnd = location.coordinate.distance(to: end)
        guard remaining < ArrivalDetector.carRemainingMeters, distanceToEnd <= ArrivalDetector.carRadiusMeters,
              state.status == .navigating, !state.weakGPS, state.deviationState == .onRoute,
              MapDisplayPriorityEngine.matchedRoad(in: state) != nil,
              state.pendingWaypointIDs.isEmpty, unvisitedStops(from: location.coordinate).isEmpty else {
            arrivalDetector.reset()
            return false
        }
        let destination = state.destination
        let access = destination?.poi != nil ? state.navigationTarget?.coordinate : destination?.coordinate
        let distanceToAccess = access.map { location.coordinate.distance(to: $0) } ?? distanceToEnd
        return arrivalDetector.observe(location, destinationDistance: max(distanceToEnd, distanceToAccess),
                                       remainingDistance: remaining, mode: .car)
    }

    func arriveAtDestination() {
        guard state.status == .navigating || state.status == .rerouting else { return }
        arrivalDetector.reset()
        rerouteController.stop()
        routeChoices.reset()
        state.alternativeMarkers = []
        state.routeOffer = nil
        requestGeneration += 1
        invalidateTraffic()
        navigationTransitionTask?.cancel()
        mapCameraController.cancelNavigationCameraTasks()
        mapCameraController.cancelManeuverTransition()
        liveActivity.end()
        state.arrivalLocation = state.location
        state.status = .arrived
        refreshEnergyPolicy()
        state.cameraState = .arrived
        locationManager.setHeadingUpdatesEnabled(false)
        state.deviceHeading = nil
        updateCameraIntent()
        locationManager.stopBackgroundNavigationUpdates()
        if state.voiceEnabled {
            voice.announceArrival(destination: state.destination)
        }
        finishTrip(arrived: true)
    }

    func distanceToTrafficIncident(_ incident: TrafficIncident,
                                           on route: NavigationRoute,
                                           after traveledDistance: Double) -> Double? {
        if let observedAt = incident.observedAt, Date().timeIntervalSince(observedAt) > RouteTrafficMonitor.incidentLifetime { return nil }
        guard let projection = RouteTrafficMonitor.incidentProjection(
            incident, geometry: RouteProgressGeometry(route), route: route) else { return nil }
        return projection.alongRoute - traveledDistance
    }

    func confirmTransitRide(progress: TransitNavigationProgress, leg: JourneyLeg,
                                    location: NavigationLocation) -> Bool {
        guard leg.mode.uppercased() != "WALK", let tripID = leg.tripID else { return false }
        if transitRideTrackingID != tripID {
            transitRideTrackingID = tripID
            confirmedTransitTripID = nil
            transitRideMotionEvidence = 0
            lastTransitRideDistance = 0
        }

        let hasMovedPastBoardingStop = progress.legDistance >= 120
        if hasMovedPastBoardingStop, let vehicle = currentTransitVehicle(for: tripID),
           Date().timeIntervalSince(location.timestamp) <= 30,
           location.speed >= 1.5,
           location.coordinate.distance(to: vehicle.coordinate) <= max(250, location.accuracy * 2) {
            confirmedTransitTripID = tripID
        }

        let isMovingForward = progress.legDistance >= lastTransitRideDistance + 5
        if hasMovedPastBoardingStop, isMovingForward, location.speed >= 4 {
            transitRideMotionEvidence += 1
        } else if confirmedTransitTripID != tripID {
            transitRideMotionEvidence = 0
        }
        if transitRideMotionEvidence >= 2 { confirmedTransitTripID = tripID }
        lastTransitRideDistance = max(lastTransitRideDistance, progress.legDistance)
        return confirmedTransitTripID == tripID
    }

    func currentTransitVehicle(for tripID: String) -> TransitVehicle? {
        let now = Date()
        if transitTripDetailsID == tripID, let vehicle = transitTripDetails?.vehicle,
           (-60...120).contains(now.timeIntervalSince(vehicle.updatedAt)) {
            return vehicle
        }
        return state.transitVehicles.first {
            $0.tripID == tripID && (-60...120).contains(now.timeIntervalSince($0.updatedAt))
        }
    }

    func updateTransitVoice(for progress: TransitNavigationProgress, journey: Journey) {
        guard state.voiceEnabled, journey.legs.indices.contains(progress.legIndex) else { return }
        let leg = journey.legs[progress.legIndex]
        if leg.mode.uppercased() == "WALK" {
            let followingRide = journey.legs.dropFirst(progress.legIndex + 1).first {
                $0.mode.uppercased() != "WALK"
            }
            let instruction: String
            if let followingRide {
                instruction = "Idź do przystanku \(leg.to). Następnie wsiądź do \(lineName(followingRide)), kierunek \(followingRide.direction ?? followingRide.to)."
            } else {
                instruction = "Idź pieszo do celu: \(leg.to)."
            }
            voice.announceTransit(instruction, key: "walk|\(journeyLegIdentity(leg))")
            return
        }

        guard progress.isOnVehicle,
              let remainingStops = progress.stopsUntilAlighting,
              let alightingStop = leg.transitStops.last else { return }
        let followingRide = journey.legs.dropFirst(progress.legIndex + 1).first {
            $0.mode.uppercased() != "WALK"
        }
        let transfer = followingRide.map {
            " Potem przesiądź się do \(lineName($0)), kierunek \($0.direction ?? $0.to)."
        } ?? ""
        let tripID = leg.tripID ?? "leg-\(progress.legIndex)"
        if remainingStops == 2, voice.shouldAnnounceAlighting(remainingStops: remainingStops) {
            voice.announceTransit("Za dwa przystanki wysiadasz: \(alightingStop.name).\(transfer)",
                                  key: "alight-2-\(tripID)-\(alightingStop.stopID)")
        } else if remainingStops == 1 {
            voice.announceTransit("Wysiądź na następnym przystanku: \(alightingStop.name).\(transfer)",
                                  key: "alight-1-\(tripID)-\(alightingStop.stopID)", urgent: true)
        }
    }

    private func lineName(_ leg: JourneyLeg) -> String {
        leg.line.flatMap { $0.isEmpty ? nil : "linii \($0)" } ?? "pojazdu"
    }

    func journeyLegIdentity(_ leg: JourneyLeg) -> String {
        let from = leg.from.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let to = leg.to.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let endpoint = leg.coordinates.last.map {
            "\(Int(($0.latitude * 10_000).rounded()))-\(Int(($0.longitude * 10_000).rounded()))"
        } ?? "unknown"
        return "\(leg.mode.uppercased())|\(from)|\(to)|\(endpoint)"
    }

    func resetTransitRideConfirmation() {
        transitRideTrackingID = nil
        confirmedTransitTripID = nil
        transitRideMotionEvidence = 0
        lastTransitRideDistance = 0
    }
    func refreshTransitVehicles(near coordinate: Coordinate) {
        guard let refreshInterval = energyPolicyEngine.currentPolicy.transitRefreshInterval else { return }
        let provider = transitDataProvider
        let coverage = transitDataProvider.region
        guard coordinate.distance(to: coverage.coverageCenter) <= coverage.coverageRadiusMeters else {
            if insideTransitCoverage {
                insideTransitCoverage = false
                transitVehiclesGeneration &+= 1
                transitVehiclesRequestInFlight = false
                state.transitVehicles = []
                state.transitVehiclesUpdatedAt = nil
                state.transitStops = []
            }
            return
        }
        insideTransitCoverage = true
        guard !transitVehiclesRequestInFlight,
              Date().timeIntervalSince(lastTransitVehiclesFetch) >= refreshInterval else { return }
        transitVehiclesRequestInFlight = true
        lastTransitVehiclesFetch = Date()
        transitVehiclesGeneration &+= 1
        let generation = transitVehiclesGeneration
        Task {
            let feed = await provider.vehiclePositions(near: coordinate)
            guard generation == transitVehiclesGeneration else { return }
            transitVehiclesRequestInFlight = false
            state.transitVehicles = feed.vehicles
            state.transitVehiclesUpdatedAt = feed.updatedAt
            state.transitStops = feed.stops
            if self.state.transportMode == .transit,
               self.state.status == .navigating || self.state.status == .rerouting {
                self.updateProgress()
            }
        }
    }
}
