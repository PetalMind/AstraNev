import Foundation

/// Parking przy celu i godziny otwarcia w chwili przyjazdu.
extension NavigationSession {
    private static let parkingLoadDistance = 10_000.0
    private static let parkingCardDistance = 2_500.0
    private static let parkingCardTime: TimeInterval = 5 * 60
    /// Przy samym celu kierowca już skręca i nie powinien czytać listy.
    private static let parkingCardMinimumDistance = 200.0

    private var isDriving: Bool { state.status == .navigating || state.status == .rerouting }

    func refreshDestinationAdvice() {
        guard !plannedTripCalculation else { return }
        guard isDriving || state.status == .routePreview, state.route != nil,
              let place = state.placeBeyondParking ?? state.destination else {
            withdrawDestinationCard()
            return
        }
        refreshArrivalHours(for: place)
        refreshDestinationParking()
    }

    /// Godzina wejścia do celu, razem z dojściem z wybranego parkingu.
    private var expectedVisit: Date? {
        guard let route = state.route else { return nil }
        let arrival: Date?
        if isDriving {
            arrival = state.estimatedArrival
        } else if let journey = route.journey {
            arrival = journey.arrival
        } else {
            arrival = switch state.journeyTimeMode {
            case .now: Date().addingTimeInterval(max(0, route.previewTravelTime))
            case .departAt: state.journeyTargetTime.addingTimeInterval(max(0, route.previewTravelTime))
            case .arriveBy: state.journeyTargetTime
            }
        }
        let walking = state.placeBeyondParking == nil ? 0 : state.parkingChoice?.walkingTime ?? 0
        return arrival?.addingTimeInterval(walking)
    }

    // MARK: - Godziny otwarcia

    private func refreshArrivalHours(for place: Destination) {
        if destinationAdvice.hoursID != place.id { destinationAdvice.startHours(for: place.id) }
        guard place.poi != nil, isOwnPlace?(place) != true else { return }
        guard destinationAdvice.hoursLoaded else {
            loadArrivalHours(for: place)
            return
        }
        guard let hours = destinationAdvice.hours, let visit = expectedVisit else { return }
        if let last = destinationAdvice.hoursEvaluatedFor, abs(visit.timeIntervalSince(last)) < 60 {
            presentArrivalHoursIfNeeded(for: place)
            return
        }
        destinationAdvice.hoursEvaluatedFor = visit
        destinationAdvice.hoursTask?.cancel()
        destinationAdvice.hoursTask = Task { @MainActor [weak self] in
            let presentation = await hours.presentation(at: visit)
            guard !Task.isCancelled, let self, self.destinationAdvice.hoursID == place.id else { return }
            let zone = hours.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
            let notice = ArrivalHoursNotice(placeID: place.id, visit: visit, presentation: presentation, timeZone: zone)
            if self.state.arrivalHours != notice { self.state.arrivalHours = notice }
            if notice == nil, self.state.destinationCard == .hours { self.withdrawDestinationCard() }
            self.presentArrivalHoursIfNeeded(for: place)
        }
    }

    private func loadArrivalHours(for place: Destination) {
        guard destinationAdvice.hoursTask == nil, destinationAdvice.hoursAttempts < 3,
              destinationAdvice.hoursRetryAt <= Date() else { return }
        destinationAdvice.hoursAttempts += 1
        destinationAdvice.hoursTask = Task { @MainActor [weak self] in
            let result = await PlaceArrivalHours.schedule(for: place)
            guard !Task.isCancelled, let self, self.destinationAdvice.hoursID == place.id else { return }
            self.destinationAdvice.hoursTask = nil
            self.destinationAdvice.hoursRetryAt = Date().addingTimeInterval(60)
            guard case .success(let hours) = result else { return }
            self.destinationAdvice.hours = hours
            self.destinationAdvice.hoursLoaded = true
            self.refreshDestinationAdvice()
        }
    }

    private func presentArrivalHoursIfNeeded(for place: Destination) {
        guard let notice = state.arrivalHoursNotice, notice.placeID == place.id else {
            destinationAdvice.hoursSeenSince = nil
            return
        }
        guard isDriving else {
            // Uwaga przeczytana w podglądzie nie wraca zaraz po ruszeniu.
            let seen = destinationAdvice.hoursSeenSince ?? Date()
            destinationAdvice.hoursSeenSince = seen
            if Date().timeIntervalSince(seen) >= 3 { destinationAdvice.hoursAnnounced = notice.kind }
            return
        }
        guard destinationAdvice.hoursAnnounced != .closed, destinationAdvice.hoursAnnounced != notice.kind,
              appIsForeground, state.routeOffer == nil, state.destinationCard != .hours else { return }
        destinationAdvice.hoursAnnounced = notice.kind
        presentDestinationCard(.hours, for: 15)
    }

    // MARK: - Parking

    private func refreshDestinationParking() {
        guard state.transportMode == .car, state.placeBeyondParking == nil,
              let destination = state.destination, needsParking(destination) else {
            if state.destinationCard == .parking { withdrawDestinationCard() }
            return
        }
        if destinationAdvice.parkingID != destination.id { destinationAdvice.startParking(for: destination.id) }
        if isDriving, (state.progress?.remainingDistance ?? .infinity) > Self.parkingLoadDistance { return }
        if destinationAdvice.parkingArea?.hasWalkingTimes != true,
           destinationAdvice.parkingArea?.options.isEmpty != true { loadDestinationParking(for: destination) }
        guard let area = destinationAdvice.parkingArea, let arrival = expectedVisit else { return }
        if let last = destinationAdvice.parkingEvaluatedFor, abs(arrival.timeIntervalSince(last)) < 600 {
            presentParkingCardIfNeeded()
            return
        }
        destinationAdvice.parkingEvaluatedFor = arrival
        Task { @MainActor [weak self] in
            let options = await area.options(at: arrival)
            guard let self, self.destinationAdvice.parkingID == destination.id,
                  self.destinationAdvice.parkingEvaluatedFor == arrival else { return }
            self.state.destinationParking = DestinationParkingSuggestions(
                destinationID: destination.id, options: options,
                leadsToOwnLot: area.isOwnLot(self.state.navigationTarget))
            self.presentParkingCardIfNeeded()
        }
    }

    private func loadDestinationParking(for destination: Destination) {
        guard destinationAdvice.parkingTask == nil, destinationAdvice.parkingAttempts < 4,
              destinationAdvice.parkingRetryAt <= Date() else { return }
        destinationAdvice.parkingAttempts += 1
        destinationAdvice.parkingTask = Task { @MainActor [weak self] in
            let area = try? await self?.destinationParkingArea(for: destination, urgent: false)
            guard !Task.isCancelled, let self, self.destinationAdvice.parkingID == destination.id else { return }
            self.destinationAdvice.parkingTask = nil
            self.destinationAdvice.parkingRetryAt = Date().addingTimeInterval(60)
            guard let area else { return }
            self.destinationAdvice.parkingArea = area
            self.destinationAdvice.parkingEvaluatedFor = nil
            self.refreshDestinationAdvice()
        }
    }

    func destinationParkingArea(for destination: Destination, urgent: Bool) async throws -> DestinationParkingArea {
        try await DestinationParkingProvider.area(around: destination.coordinate, urgent: urgent) { points in
            guard let matrix = self.routeProvider as? ValhallaRouteProvider else { return nil }
            let entrance = await POIAccessResolver.shared.resolve(for: destination, mode: .walking)?.coordinate
                ?? destination.coordinate
            let rows = try? await matrix.searchMatrix(sources: points, targets: [entrance], mode: .walking,
                                                      preferences: self.state.routingPreferences)
            return rows?.map { row in row.first?.time.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
        }
    }

    /// Parkingi dla arkusza „Parking przy celu”, z opłatą liczoną na chwilę przyjazdu.
    func destinationParkingOptions(for destination: Destination) async throws -> [DestinationParkingOption] {
        let area = try await destinationParkingArea(for: destination, urgent: true)
        return await area.options(at: expectedVisit ?? Date())
    }

    private func needsParking(_ destination: Destination) -> Bool {
        let category = (destination.poi?.category ?? "").lowercased()
        let served = ["parking", "fuel", "gasstation", "charging", "evcharger", "rest_area", "services"]
        return !served.contains(where: category.contains) && isOwnPlace?(destination) != true
    }

    private func presentParkingCardIfNeeded() {
        guard state.status == .navigating, appIsForeground, let destination = state.destination,
              destinationAdvice.parkingCardShownFor != destination.id,
              UserDefaults.standard.object(forKey: DestinationAdviceTracker.parkingHintsKey) as? Bool ?? true,
              let suggestions = state.destinationParkingSuggestions, !suggestions.options.isEmpty,
              !suggestions.leadsToOwnLot,
              state.routeOffer == nil, state.destinationCard == nil, state.pendingWaypointIDs.isEmpty,
              let progress = state.progress, progress.remainingDistance >= Self.parkingCardMinimumDistance,
              progress.remainingDistance <= Self.parkingCardDistance || progress.remainingTime <= Self.parkingCardTime,
              let location = state.location, unvisitedStops(from: location.coordinate).isEmpty else { return }
        destinationAdvice.parkingCardShownFor = destination.id
        presentDestinationCard(.parking, for: 25)
    }

    func selectDestinationParking(_ option: DestinationParkingOption) async {
        withdrawDestinationCard()
        await selectNearbyPlace(option.destination, asFinalParking: true)
    }

    /// Zapamiętuje miejsce, do którego kierowca idzie z parkingu.
    func rememberPlaceBeyondParking(_ parking: Destination) {
        guard let place = state.placeBeyondParking ?? state.destination, place.id != parking.id,
              needsParking(place) || isOwnPlace?(place) == true else { return }
        let option = destinationAdvice.parkingArea?.options.first { $0.destination.id == parking.id }
            ?? state.nearbySuggestions.first { $0.candidate.destination.id == parking.id }?.candidate.parking
        state.parkingChoice = DestinationParkingChoice(parkingID: parking.id, place: place,
                                                       walkingTime: option?.walkingTime)
        destinationAdvice.hoursEvaluatedFor = nil
    }

    /// Rezygnacja z parkingu: trasa znów prowadzi prosto do celu.
    func cancelParkingChoice() async {
        guard let place = state.placeBeyondParking else { return }
        state.parkingChoice = nil
        await replaceFinalDestination(with: place)
    }

    /// Po zaparkowaniu prowadzi pieszo do właściwego celu.
    func walkToPlaceBeyondParking() async {
        guard state.status == .arrived, let place = state.placeBeyondParking else { return }
        stop()
        state.routeOrigin = nil
        selectDestination(place, applyConfiguredMode: false)
        setJourneyTimeMode(.now)
        await previewNewTrip(place, transportMode: .walking)
        guard state.status == .routePreview, state.transportMode == .walking,
              state.destination?.id == place.id else { return }
        begin()
    }

    // MARK: - Karta na mapie

    private func presentDestinationCard(_ card: DestinationCard, for duration: TimeInterval) {
        destinationAdvice.cardTask?.cancel()
        state.destinationCard = card
        destinationAdvice.cardTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, let self, self.state.destinationCard == card else { return }
            self.withdrawDestinationCard()
        }
    }

    func withdrawDestinationCard() {
        destinationAdvice.cardTask?.cancel()
        destinationAdvice.cardTask = nil
        if state.destinationCard != nil { state.destinationCard = nil }
    }
}
