import CoreLocation
import Foundation

extension NavigationSession {
    func previewNewTrip(_ destination: Destination, transportMode: TransportMode? = nil) async {
        finishActiveTripBeforePreview()
        if let transportMode {
            state.transportMode = transportMode
        } else {
            applyConfiguredDefaultTransportMode()
        }
        await preview(destination)
    }

    func preview(_ destination: Destination) async {
        finishActiveTripBeforePreview()
        requestGeneration += 1
        let token = TransitPlanningCancellationToken()
        roadPlanningCancellationToken = token
        await RoadRoutingContext.$cancellationToken.withValue(token) {
            await performPreview(destination)
        }
        if roadPlanningCancellationToken === token { roadPlanningCancellationToken = nil }
    }

    private func finishActiveTripBeforePreview() {
        guard tripSession != nil else { return }
        arrivalDetector.reset()
        liveActivity.end()
        state.arrivalLocation = nil
        finishTrip(arrived: false, reason: .replaced)
        rerouteController.stop()
        voice.reset()
        locationManager.stopBackgroundNavigationUpdates()
        locationManager.setHeadingUpdatesEnabled(false)
        mapCameraController.resetWalkingCamera()
        state.deviceHeading = nil
        navigationTransitionTask?.cancel()
        mapCameraController.cancelNavigationCameraTasks()
        // Keep route points here: replay and route editors have already supplied
        // the next destination's waypoints before requesting its preview.
    }

    private func performPreview(_ destination: Destination) async {
        let calculationStarted = ProcessInfo.processInfo.systemUptime
        let generation = requestGeneration
        let mode = state.transportMode
        let transitCancellationToken = mode == .transit
            ? TransitPlanningCancellationToken() : nil
        transitPlanningCancellationToken = transitCancellationToken
        defer {
            if let transitCancellationToken,
               self.transitPlanningCancellationToken === transitCancellationToken {
                self.transitPlanningCancellationToken = nil
            }
        }
        let requestedJourneyTimeMode = state.journeyTimeMode
        let requestedJourneyTime = state.journeyTargetTime
        state.destination = destination
        state.navigationTarget = nil
        state.evChargingStops = []
        state.status = .routeCalculating
        refreshEnergyPolicy()
        state.route = nil
        state.routeOptions = []
        state.laterTransitRoutes = []
        state.isLoadingLaterTransitRoutes = false
        state.didSearchLaterTransitRoutes = false
        laterTransitRequestGeneration += 1
        state.transitPlanningPhase = nil
        state.progress = nil
        state.transitProgress = nil
        routeProgressTracker.invalidateGeometries()
        transitTripDetails = nil
        transitTripDetailsID = nil
        lastTransitProgressLegIndex = nil
        resetTransitRideConfirmation()
        state.errorMessage = nil
        guard let origin = await resolvedRouteOriginCoordinate(for: mode),
              generation == requestGeneration else {
            guard generation == requestGeneration else { return }
            state.status = .error
            state.errorMessage = "Czekam na dokładną pozycję GPS."
            return
        }
        // The destination camera stays in place until route geometry is available.
        do {
            let accessTargets = await resolveAccessTarget(for: destination, mode: state.transportMode, from: origin)
            guard generation == requestGeneration else { return }
            state.navigationTarget = accessTargets
            let routeDestination = accessTargets?.coordinate ?? destination.coordinate
            let routes: [NavigationRoute]
            if state.transportMode == .transit {
                let onProgress: TransitPlanningProgressHandler = { [weak self] phase in
                    guard let self, self.requestGeneration == generation else { return }
                    self.state.transitPlanningPhase = phase
                }
                if requestedJourneyTimeMode == .arriveBy {
                    routes = try await transitProvider.calculateRoutesArrivingBy(
                        from: origin, to: routeDestination, deadline: requestedJourneyTime,
                        preferences: state.routingPreferences.transit,
                        onProgress: onProgress,
                        shouldContinue: { [weak self] in
                            self?.requestGeneration == generation
                        },
                        cancellationToken: transitCancellationToken)
                    onProvisionalTransitRoutes(routes, generation: generation)
                } else {
                    let departure = requestedJourneyTimeMode == .departAt ? requestedJourneyTime : Date()
                    routes = try await transitProvider.calculateRoutes(
                        from: origin, to: routeDestination, departingAt: departure,
                        preferences: state.routingPreferences.transit,
                        onProgress: onProgress,
                        onProvisionalRoutes: { [weak self] routes in
                            self?.onProvisionalTransitRoutes(routes, generation: generation)
                        },
                        cancellationToken: transitCancellationToken)
                }
            } else {
                let time = try await ValhallaPlanningTime.resolved(mode: requestedJourneyTimeMode,
                    date: requestedJourneyTime, coordinate: requestedJourneyTimeMode == .arriveBy ? routeDestination : origin)
                routes = try await RoadRoutingContext.$planningTime.withValue(time) {
                    try await RoadRoutingContext.$preferenceDate.withValue(
                        requestedJourneyTimeMode == .now ? Date() : requestedJourneyTime) {
                        try await calculateRoutes(from: origin, to: routeDestination)
                    }
                }
            }
            guard generation == requestGeneration else { return }
            guard let firstRoute = routes.first else { throw RoutingError.invalidResponse }
            state.route = firstRoute
            learningExplicitlySelectedRouteID = nil
            state.routeOptions = routes
            if state.transportMode == .car, RoadRoutingContext.allowsPersonalization {
                RoutingDiagnostics.shared.publish(.make(routes: routes,
                    preference: state.routingPreferences.advanced.effectiveRoutePreference,
                    selected: firstRoute.id, source: "preview-complete",
                    calculationSeconds: ProcessInfo.processInfo.systemUptime - calculationStarted,
                    personalOrder: DrivingLearningEngine.shared.settings.enabled ? routes.map(\.id) : nil,
                    personalEvidence: DrivingLearningEngine.shared.diagnosticAssessments(routes,
                        preference: state.routingPreferences.advanced.effectiveRoutePreference)))
            }
            state.status = .routePreview
            refreshEnergyPolicy()
            state.cameraState = .routeOverview
            state.transitPlanningPhase = nil
            if state.transportMode == .transit { lastTransitPlanRefresh = Date() }
            updateProgress()
            updateCameraIntent()
#if os(macOS)
            revealRoute()
#else
            // MapLibre replaces the full route shape when its reveal progress changes.
            // Draw it once on iOS instead of rebuilding an increasingly large shape every frame.
            state.routeRevealProgress = 1
#endif
            invalidateTraffic()
            if !plannedTripCalculation {
                if state.transportMode == .car { refreshTraffic(force: true) }
                if usesRoadVoiceGuidance { loadRoadData(for: firstRoute) }
            }
        } catch {
            guard generation == requestGeneration else { return }
            state.route = nil
            state.routeOptions = []
            state.transitPlanningPhase = nil
            state.status = .error
            // A cancelled plan with no successor stays recoverable, but it is not a server failure.
            state.errorMessage = error is CancellationError
                ? "Przerwano wyznaczanie trasy. Spróbuj ponownie." : RoutingErrorMessage.text(for: error)
            if state.transportMode == .car, !(error is CancellationError) {
                RoutingDiagnostics.shared.publish(.make(routes: [], preference: state.routingPreferences.advanced.effectiveRoutePreference,
                    selected: nil, source: "preview-error", calculationSeconds: ProcessInfo.processInfo.systemUptime - calculationStarted,
                    failure: error.localizedDescription))
            }
        }
    }

    var routeOriginCoordinate: Coordinate? {
        if let origin = state.routeOrigin, !origin.isCurrentLocation { return origin.coordinate }
        return state.location?.coordinate
    }

    func resolvedRouteOriginCoordinate(for mode: TransportMode) async -> Coordinate? {
        guard let origin = state.routeOrigin, !origin.isCurrentLocation else {
            if let location = state.location, abs(location.timestamp.timeIntervalSinceNow) <= 15 {
                return location.coordinate
            }
            let fix = await locationManager.freshLocation()
            guard !Task.isCancelled, RoadRoutingContext.cancellationToken?.isCancelled != true else { return nil }
            if let fix { return Coordinate(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude) }
            // Indoors GPS can stay silent for longer than the request. A recent,
            // reasonably accurate position is enough to plan; driving still
            // starts from live updates and reroutes when they differ.
            guard let last = state.location, (0...120).contains(Date().timeIntervalSince(last.timestamp)),
                  last.accuracy.isFinite, (0...150).contains(last.accuracy) else { return nil }
            return last.coordinate
        }
        guard origin.poi != nil else { return origin.coordinate }
        let destination = origin.destination
        return await POIAccessResolver.shared.resolve(for: destination, mode: mode, purpose: .departure)?.coordinate
            ?? origin.coordinate
    }

    private func onProvisionalTransitRoutes(_ routes: [NavigationRoute], generation: Int) {
        guard requestGeneration == generation, let firstRoute = routes.first else { return }
        state.route = firstRoute
        state.routeOptions = routes
        state.status = .routePreview
        state.transitPlanningPhase = nil
        state.cameraState = .routeOverview
        lastTransitPlanRefresh = Date()
        updateProgress()
        updateCameraIntent()
#if os(macOS)
        revealRoute()
#else
        state.routeRevealProgress = 1
#endif
    }

}
