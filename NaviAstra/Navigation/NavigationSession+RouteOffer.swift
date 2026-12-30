import Foundation

/// Dane porównania wariantów podczas jazdy. Widok dostaje z nich tylko gotowe etykiety i pytanie.
@MainActor
final class RouteChoiceTracker {
    struct Key: Equatable {
        let routeID: UUID
        let alternativeIDs: [UUID]
    }
    struct Estimate {
        let seconds: Double
        let measuredAt: Date
        let traveled: Double
    }
    struct Measurement {
        let traffic: TrafficSnapshot
        let measuredAt: Date
    }

    /// Porównanie ruchu odświeża się najczęściej co trzy minuty.
    static let estimateLifetime: TimeInterval = 300
    /// Starszy pomiar nadal mówi więcej niż same czasy trasy, ale jest już przybliżeniem.
    static let approximateLifetime: TimeInterval = 900

    var key: Key?
    var forks: [UUID: [RouteFork]] = [:]
    /// Różnica czasu wariantu względem prowadzonej trasy, w sekundach.
    var estimates: [UUID: Estimate] = [:]
    var measurements: [UUID: Measurement] = [:]
    var forkTask: Task<Void, Never>?
    var expiryTask: Task<Void, Never>?
    /// Odrzucona propozycja wraca dopiero po przerwie albo przy wyraźnie większym zysku.
    var quietUntil = Date.distantPast
    var quietSavings = 0.0

    static func difference(estimate: Estimate?, fork: RouteFork, forks: [RouteFork], traveled: Double,
                           at now: Date = Date()) -> RouteTimeDifference? {
        if let estimate, estimate.seconds.isFinite {
            let age = now.timeIntervalSince(estimate.measuredAt)
            // Po minięciu rozjazdu część różnicy już przepadła i liczba byłaby nieprawdziwa.
            let passed = forks.contains { $0.start > estimate.traveled && $0.start <= traveled }
            if !passed, age <= approximateLifetime {
                return RouteTimeDifference(seconds: estimate.seconds, isMeasured: age <= estimateLifetime)
            }
        }
        return fork.routerSeconds.map { RouteTimeDifference(seconds: $0, isMeasured: false) }
    }

    func reset() {
        forkTask?.cancel()
        expiryTask?.cancel()
        forkTask = nil
        expiryTask = nil
        key = nil
        forks = [:]
        estimates = [:]
        measurements = [:]
        quietUntil = .distantPast
        quietSavings = 0
    }
}

extension NavigationSession {
    private static let offerDuration: TimeInterval = 30
    /// Poza aplikacją kierowca potrzebuje czasu, żeby wrócić do ekranu.
    private static let backgroundOfferDuration: TimeInterval = 120
    private static let quietDuration: TimeInterval = 600
    private static let quietImprovement: TimeInterval = 300

    private var choosesRoutesWhileDriving: Bool {
        state.status == .navigating && state.transportMode == .car && state.route?.journey == nil
    }

    // MARK: Warianty na mapie

    /// Wywoływane przy każdym odczycie. Rozjazdy liczą się raz na zestaw tras, poza wątkiem ekranu.
    func refreshRouteAlternatives() {
        guard choosesRoutesWhileDriving, let route = state.route, !state.alternatives.isEmpty else {
            if !state.alternativeMarkers.isEmpty { state.alternativeMarkers = [] }
            withdrawRouteOffer()
            return
        }
        let key = RouteChoiceTracker.Key(routeID: route.id, alternativeIDs: state.alternatives.map(\.id))
        if routeChoices.key != key {
            if routeChoices.key?.routeID != route.id { seedRouteEstimates(for: route) }
            prepareRouteForks(for: key)
        }
        publishAlternativeMarkers()
    }

    @discardableResult
    private func prepareRouteForks(for key: RouteChoiceTracker.Key) -> Task<Void, Never>? {
        guard let route = state.route, route.id == key.routeID else { return nil }
        let alternatives = state.alternatives
        let known = routeChoices.key?.routeID == key.routeID ? routeChoices.forks : [:]
        routeChoices.key = key
        routeChoices.forks = known.filter { key.alternativeIDs.contains($0.key) }
        routeChoices.forkTask?.cancel()
        let missing = alternatives.filter { known[$0.id] == nil }
        let task = Task { @MainActor [weak self] in
            let computed = await Task.detached(priority: .utility) {
                Dictionary(missing.map { ($0.id, RouteAlternativeForks.forks(of: $0, from: route)) },
                           uniquingKeysWith: { first, _ in first })
            }.value
            guard !Task.isCancelled, let self, self.routeChoices.key == key else { return }
            self.routeChoices.forks.merge(computed) { _, new in new }
            self.publishAlternativeMarkers()
        }
        routeChoices.forkTask = task
        return task
    }

    /// Na starcie jazdy używamy pomiarów z podglądu. Bez nich etykieta korzysta z czasów trasy.
    private func seedRouteEstimates(for route: NavigationRoute) {
        routeChoices.forks = [:]
        routeChoices.estimates = [:]
        routeChoices.measurements = [:]
        let traveled = state.progress?.traveledDistance ?? 0
        for alternative in state.alternatives {
            guard let current = route.freshTrafficPreviewEstimate(),
                  let other = alternative.freshTrafficPreviewEstimate() else { continue }
            routeChoices.estimates[alternative.id] = .init(seconds: other.travelTime - current.travelTime,
                                                           measuredAt: Date(), traveled: traveled)
        }
    }

    private func reachableFork(to routeID: UUID) -> RouteFork? {
        guard !state.isPositionLost, state.deviationState == .onRoute,
              let forks = routeChoices.forks[routeID] else { return nil }
        return RouteAlternativeForks.next(in: forks, after: state.progress?.traveledDistance ?? 0,
                                          speed: state.location?.speed ?? 0)
    }

    /// Najpierw pomiar ruchu, potem starszy pomiar, na końcu czasy trasy od najbliższego rozjazdu.
    private func timeDifference(to routeID: UUID, from fork: RouteFork) -> RouteTimeDifference? {
        RouteChoiceTracker.difference(estimate: routeChoices.estimates[routeID], fork: fork,
                                      forks: routeChoices.forks[routeID] ?? [],
                                      traveled: state.progress?.traveledDistance ?? 0)
    }

    private func publishAlternativeMarkers() {
        let markers = choosesRoutesWhileDriving ? state.alternatives.compactMap { route -> RouteAlternativeMarker? in
            guard let fork = reachableFork(to: route.id) else { return nil }
            return RouteAlternativeMarker(routeID: route.id, coordinate: fork.labelCoordinate,
                                          labelPath: fork.labelPath,
                                          difference: timeDifference(to: route.id, from: fork))
        } : []
        if state.alternativeMarkers != markers { state.alternativeMarkers = markers }
        if let offer = state.routeOffer, !markers.contains(where: { $0.routeID == offer.routeID }) {
            withdrawRouteOffer()
        }
    }

    // MARK: Pytanie o zmianę

    /// Zapisuje wynik porównania i, gdy zysk jest wyraźny, pyta kierowcę o zmianę trasy.
    func publishRouteComparison(routes: [NavigationRoute], estimates: [UUID: Double],
                                traffic: [UUID: TrafficSnapshot], traveled: Double, fastest: UUID?) async {
        guard choosesRoutesWhileDriving, let route = state.route,
              let current = estimates[route.id], current.isFinite,
              routes.contains(where: { $0.id == route.id }) else { return }
        state.routeOptions = routes
        let now = Date()
        for alternative in routes where alternative.id != route.id {
            guard let time = estimates[alternative.id], time.isFinite else { continue }
            routeChoices.estimates[alternative.id] = .init(seconds: time - current, measuredAt: now, traveled: traveled)
            routeChoices.measurements[alternative.id] = traffic[alternative.id].map {
                .init(traffic: $0, measuredAt: now)
            }
        }
        let key = RouteChoiceTracker.Key(routeID: route.id, alternativeIDs: state.alternatives.map(\.id))
        if routeChoices.key != key { await prepareRouteForks(for: key)?.value } else { await routeChoices.forkTask?.value }
        guard !Task.isCancelled, choosesRoutesWhileDriving, state.route?.id == route.id else { return }
        publishAlternativeMarkers()

        guard let fastest, fastest != route.id, let time = estimates[fastest], time.isFinite else { return }
        let savings = current - time
        guard savings >= max(120, current * 0.15),
              now >= routeChoices.quietUntil || savings >= routeChoices.quietSavings + Self.quietImprovement
        else { return }
        presentRouteOffer(for: fastest, requestedByDriver: false)
    }

    /// Dotknięcie wariantu na mapie. Trasa zmienia się dopiero po potwierdzeniu.
    func requestRouteChange(to routeID: UUID) {
        presentRouteOffer(for: routeID, requestedByDriver: true)
    }

    private func presentRouteOffer(for routeID: UUID, requestedByDriver: Bool) {
        guard choosesRoutesWhileDriving, let current = state.route,
              state.alternativeMarkers.contains(where: { $0.routeID == routeID }),
              let alternative = state.alternatives.first(where: { $0.id == routeID }),
              let fork = reachableFork(to: routeID) else { return }
        // Pytanie wybrane przez kierowcę nie może zniknąć pod automatycznym.
        if !requestedByDriver, state.routeOffer?.requestedByDriver == true { return }
        let duration = appIsForeground ? Self.offerDuration : Self.backgroundOfferDuration
        let now = Date()
        let offer = RouteOffer(routeID: routeID, currentRouteID: current.id,
                               difference: timeDifference(to: routeID, from: fork),
                               extraDistance: fork.extraDistance,
                               road: Self.distinctiveRoad(of: alternative, comparedWith: current),
                               requestedByDriver: requestedByDriver,
                               startedAt: now, expiresAt: now.addingTimeInterval(duration))
        state.routeOffer = offer
        if !requestedByDriver, state.voiceEnabled, let estimate = routeChoices.estimates[routeID] {
            voice.announceFasterRoute(savedSeconds: -estimate.seconds, routeID: routeID)
        }
        if !requestedByDriver, !appIsForeground { notifier?.offer(offer) }
        routeChoices.expiryTask?.cancel()
        routeChoices.expiryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, let self, self.state.routeOffer?.id == offer.id else { return }
            self.dismissRouteOffer()
        }
    }

    func dismissRouteOffer() {
        guard let offer = state.routeOffer else { return }
        if !offer.requestedByDriver { quietRouteOffers(savings: -(routeChoices.estimates[offer.routeID]?.seconds ?? 0)) }
        withdrawRouteOffer()
    }

    func withdrawRouteOffer() {
        routeChoices.expiryTask?.cancel()
        routeChoices.expiryTask = nil
        if state.routeOffer != nil {
            state.routeOffer = nil
            notifier?.withdrawOffer()
        }
    }

    private func quietRouteOffers(savings: Double) {
        routeChoices.quietUntil = Date().addingTimeInterval(Self.quietDuration)
        routeChoices.quietSavings = max(0, savings)
    }

    func acceptRouteOffer() {
        guard let offer = state.routeOffer, let current = state.route, current.id == offer.currentRouteID,
              choosesRoutesWhileDriving, reachableFork(to: offer.routeID) != nil,
              let selected = state.alternatives.first(where: { $0.id == offer.routeID }) else {
            withdrawRouteOffer()
            return
        }
        let measurement = routeChoices.measurements[selected.id].flatMap {
            Date().timeIntervalSince($0.measuredAt) <= 120 ? $0.traffic : nil
        }
        let difference = routeChoices.estimates[selected.id]?.seconds ?? 0
        let estimates = rebasedEstimates(to: selected.id, from: current.id)
        let measurements = routeChoices.measurements
        withdrawRouteOffer()
        // Porównanie w toku dotyczy poprzedniej trasy.
        trafficComparisonTask?.cancel()
        trafficCandidateCancellationToken?.cancel()
        trafficRouteSelectionGeneration += 1
        trafficComparisonInFlight = false
        applyRoadRoute(selected, options: state.routeOptions, traffic: measurement)
        let traveled = state.progress?.traveledDistance ?? 0
        routeChoices.estimates = estimates.mapValues {
            .init(seconds: $0.seconds, measuredAt: $0.measuredAt, traveled: traveled)
        }
        routeChoices.measurements = measurements
        // Świadomy wybór wolniejszej drogi nie wywołuje zaraz pytania o powrót.
        quietRouteOffers(savings: difference)
        resetOffRouteEvidence()
        updateNavigationCameraState()
        if measurement == nil { refreshTraffic(force: true) }
    }

    /// Te same pomiary po zmianie trasy: wariant porównujemy teraz z nową drogą.
    private func rebasedEstimates(to selectedID: UUID, from currentID: UUID) -> [UUID: RouteChoiceTracker.Estimate] {
        guard let base = routeChoices.estimates[selectedID] else { return [:] }
        var result = routeChoices.estimates.filter { $0.key != selectedID }.mapValues {
            RouteChoiceTracker.Estimate(seconds: $0.seconds - base.seconds,
                                        measuredAt: min($0.measuredAt, base.measuredAt), traveled: $0.traveled)
        }
        result[currentID] = .init(seconds: -base.seconds, measuredAt: base.measuredAt, traveled: base.traveled)
        return result
    }

    /// Droga o numerze, której nie ma na prowadzonej trasie; najlepiej opisuje wariant.
    static func distinctiveRoad(of route: NavigationRoute, comparedWith current: NavigationRoute) -> String? {
        func roads(_ route: NavigationRoute) -> [String: Double] {
            var lengths: [String: Double] = [:]
            let positions = RouteProgressGeometry(route).cumulativeDistances
            for (index, maneuver) in route.maneuvers.enumerated() {
                let end = index + 1 < route.maneuvers.count ? route.maneuvers[index + 1].shapeIndex : positions.count - 1
                guard positions.indices.contains(maneuver.shapeIndex), positions.indices.contains(end) else { continue }
                let length = positions[end] - positions[maneuver.shapeIndex]
                for name in Set(maneuver.streetNames.map { $0.trimmingCharacters(in: .whitespaces) }) where !name.isEmpty {
                    lengths[name, default: 0] += length
                }
            }
            return lengths
        }
        let shared = roads(current)
        let distinct = roads(route).filter { $0.value >= 300 && $0.value > (shared[$0.key] ?? 0) + 300 }
        // Numer europejski powtarza krajowy, a kierowca szuka na znaku tego drugiego.
        let national = distinct.filter { VoiceGuidancePhrases.roadNumber($0.key)?.hasPrefix("drogę E") != true }
        let candidates = national.isEmpty ? distinct : national
        return candidates.max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?.key
    }
}
