import SwiftUI

extension ContentView {
    private var tripCurrentOrigin: Destination? {
        guard let location = navigationStore.state.location, location.accuracy >= 0,
              location.accuracy <= 100, Date().timeIntervalSince(location.timestamp) < 120 else { return nil }
        return Destination(name: "Miejsce zapisania planu", coordinate: location.coordinate)
    }

    private var tripDraft: PlannedTrip? {
        guard let destination = navigationStore.state.destination,
              let origin = navigationStore.state.routePlan?.origin else { return nil }
        let state = navigationStore.state
        let date = state.journeyTimeMode == .now ? Date().addingTimeInterval(3_600) : max(state.journeyTargetTime, Date().addingTimeInterval(60))
        var trip = PlannedTrip(origin: origin.destination, destination: destination,
            waypoints: state.waypoints, transportMode: state.transportMode,
            preferences: state.routingPreferences,
            timing: state.journeyTimeMode == .arriveBy ? .arrival : .departure, targetDate: date)
        if let route = state.route { trip.preferredRoute = PlannedTrip.fingerprint(route) }
        return trip
    }

    var planTripButton: some View {
        Button {
            beginIOSPlanning(seed: tripDraft, returnToLibrary: false)
        } label: {
            AstraRow("Zaplanuj na później", subtitle: "Z przypomnieniem o wyjeździe", symbol: "calendar.badge.plus")
        }
        .buttonStyle(.astraPress)
        .disabled(navigationStore.state.routePlan == nil || isNavigating)
    }

    /// Godziny wariantu dla wybranego czasu podróży. Komunikacja ma je z rozkładu.
    func journeySchedule(for route: NavigationRoute, now: Date = Date()) -> JourneySchedule {
        let state = navigationStore.state
        if let journey = route.journey {
            return JourneySchedule(departure: journey.departure, arrival: journey.arrival,
                                   missesTarget: state.journeyTimeMode == .arriveBy
                                       && journey.arrival > state.journeyTargetTime.addingTimeInterval(60))
        }
        return JourneySchedule(mode: state.journeyTimeMode, target: state.journeyTargetTime,
                               travelTime: route.previewTravelTime(at: now), now: now)
    }

    /// Plan zapisany przyciskiem „Przypomnij o wyjeździe” dla tej samej trasy i godziny.
    private var departureReminder: PlannedTrip? {
        let state = navigationStore.state
        guard state.journeyTimeMode != .now, let destination = state.destination else { return nil }
        let timing: PlannedTrip.Timing = state.journeyTimeMode == .arriveBy ? .arrival : .departure
        return tripPlanning.trips.first {
            $0.isQuickReminder && $0.timing == timing && $0.targetDate == state.journeyTargetTime
                && $0.transportMode == state.transportMode && $0.destination.coordinate == destination.coordinate
        }
    }

    @ViewBuilder var departureReminderControl: some View {
        let state = navigationStore.state
        if let reminder = departureReminder {
            Button { tripPlanning.delete(reminder.id) } label: {
                AstraRow(tripPlanning.remindersDenied ? "Plan zapisany bez powiadomień" : "Przypomnimy o wyjeździe",
                         subtitle: tripPlanning.remindersDenied ? "Włącz powiadomienia w ustawieniach telefonu"
                             : reminder.reminderSummary ?? "Godzinę ustalimy po przeliczeniu trasy",
                         symbol: tripPlanning.remindersDenied ? "bell.slash.fill" : "bell.badge.fill",
                         tint: tripPlanning.remindersDenied ? .astraWarning : .astraSuccess, filledIcon: true) {
                    Text("Usuń").font(.subheadline.weight(.semibold)).foregroundStyle(Color.astraDanger)
                }
            }
            .buttonStyle(.astraPress)
            .accessibilityHint("Usuwa przypomnienie i zapisany plan tej podróży")
        } else if state.journeyTimeMode != .now, let route = state.route,
                  journeySchedule(for: route).departure > Date().addingTimeInterval(60),
                  state.transportMode != .transit || state.waypoints.isEmpty {
            Button { saveDepartureReminder(for: route) } label: {
                AstraRow("Przypomnij o wyjeździe", subtitle: "15 minut wcześniej i w chwili wyjazdu",
                         symbol: "bell.fill")
            }
            .buttonStyle(.astraPress)
            .disabled(state.routePlan == nil)
        } else {
            planTripButton
        }
    }

    private func saveDepartureReminder(for route: NavigationRoute) {
        guard var trip = tripDraft else { return }
        // Godzina przyjazdu została wybrana świadomie, więc nie dodajemy do niej zapasu.
        trip.bufferMinutes = 0
        trip.targetDate = navigationStore.state.journeyTargetTime
        trip.estimate = trip.makeEstimate(for: trip.targetDate, route: route, travelSeconds: route.previewTravelTime,
                                          currentTraffic: false, matched: true)
        guard tripPlanning.save(trip) else {
            navigationStore.state.errorMessage = tripPlanning.errorMessage
            return
        }
        Task { await tripPlanning.enableReminders() }
    }

    @ViewBuilder var planTripSheet: some View {
        iosTripWorkspace(IOSPlannedTripPresentation(seed: plannedTripDraft))
    }

    @ViewBuilder var plannedTripsSheet: some View {
        IOSPlannedTripsView(service: tripPlanning, focusTripID: tripCoordinator.libraryFocusID,
            navigationIsActive: isNavigating,
            onCreate: { beginIOSPlanning(seed: nil, returnToLibrary: true) },
            onEdit: { beginIOSPlanning(seed: $0, returnToLibrary: true) },
            onStart: openPlannedTrip,
            onHistory: { appRouter.present(.history) },
            onClose: { tripCoordinator.libraryFocusID = nil; appRouter.dismiss(.plannedTrips) })
    }

    func beginIOSPlanning(seed: PlannedTrip?, returnToLibrary: Bool) {
        var presentation = IOSPlannedTripPresentation(seed: seed)
        presentation.draft = IOSPlannedTripDraft(seed: seed, currentOrigin: iosPlanningOrigin,
            initialCenter: navigationStore.state.searchMapCenter ?? navigationStore.state.location?.coordinate,
            preferences: navigationStore.state.routingPreferences)
        tripCoordinator.begin(presentation, returnToLibrary: returnToLibrary, router: appRouter)
    }

    func iosTripWorkspace(_ presentation: IOSPlannedTripPresentation) -> some View {
        IOSPlannedTripWorkspace(seed: presentation.seed, preparedDraft: presentation.draft, service: tripPlanning,
            places: placeStore.places, recentPlaces: placeStore.searches.map(\.destination) + recentDestinations,
            currentOrigin: iosPlanningOrigin,
            initialCenter: navigationStore.state.searchMapCenter ?? navigationStore.state.location?.coordinate,
            preferences: navigationStore.state.routingPreferences, mapSettings: navigationMapSettings,
            onRecordPlace: { placeStore.recordSearch($0) },
            onSaved: { trip in tripCoordinator.didSave(trip) })
    }

    private var iosPlanningOrigin: Destination? {
        tripCurrentOrigin.map { point in
            var point = point; point.name = "Bieżące miejsce"; return point
        }
    }

    func finishIOSPlanning() {
        tripCoordinator.finish(router: appRouter)
    }

    func openPlannedTrip(_ trip: PlannedTrip) {
        guard !isNavigating else {
            tripPlanning.errorMessage = "Zakończ bieżącą nawigację przed rozpoczęciem kolejnej podróży."
            return
        }
        appRouter.dismiss(.plannedTrips)
        navigationStore.stop()
        let state = navigationStore.state
        state.transportMode = trip.transportMode
        state.routingPreferences = trip.preferences
        state.routeOrigin = RoutePoint(trip.origin, source: .savedPlace)
        state.waypoints = trip.waypoints
        state.journeyTimeMode = .now
        state.journeyTargetTime = Date()
        navigationStore.selectDestination(trip.destination, applyConfiguredMode: false)
        state.routeOrigin = RoutePoint(trip.origin, source: .savedPlace)
        state.waypoints = trip.waypoints
        pendingPlannedTripID = trip.id
        pendingPlannedTripOccurrence = trip.occurrences(after: Date()).first
        Task {
            guard let location = await navigationStore.freshDepartureLocation(), location.accuracy >= 0,
                  location.accuracy <= 100, Date().timeIntervalSince(location.timestamp) < 60 else {
                state.errorMessage = "Do rozpoczęcia podróży potrzebna jest aktualna pozycja GPS."
                pendingPlannedTripID = nil
                pendingPlannedTripOccurrence = nil
                return
            }
            guard state.status == .destinationPreview, state.destination?.id == trip.destination.id else { return }
            state.routeOrigin = RoutePoint(Destination(name: "Twoja lokalizacja", coordinate: location.coordinate), source: .mapSelection)
            await RoadRoutingContext.$allowsPersonalization.withValue(
                trip.preferences.advanced.effectiveRoutePreference == .personalized) {
                await navigationStore.planRoute()
            }
            guard state.status == .routePreview, state.destination?.id == trip.destination.id else {
                pendingPlannedTripID = nil
                pendingPlannedTripOccurrence = nil
                return
            }
            let preferred = trip.preferredOption(in: state.routeOptions)
            if let route = preferred.route { navigationStore.select(route) }
            if !preferred.matched {
                state.errorMessage = "Poprzedni wariant jest niedostępny. Wybrano aktualną rekomendację trasy."
            }
            navigationStore.begin()
        }
    }
}
