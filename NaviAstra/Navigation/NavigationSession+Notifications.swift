import Foundation

extension NavigationState {
    /// Najbliższy wypadek lub zamknięcie przed autem.
    func nextRouteHazard(within limit: Double, includesClosures: Bool = true) -> (incident: TrafficIncident, distance: Double)? {
        guard transportMode == .car, let route, let progress, progress.geometryRouteID == route.id else { return nil }
        return (traffic?.incidents ?? []).compactMap { incident -> (incident: TrafficIncident, distance: Double)? in
            guard incident.isActive(), incident.isAccident || (includesClosures && incident.isRoadClosure),
                  let position = incident.distanceAlongRoute else { return nil }
            let distance = position - progress.traveledDistance
            return distance > 0 && distance <= limit ? (incident, distance) : nil
        }.min { $0.distance < $1.distance }
    }
}

extension NavigationSession {
    /// Wywoływane co sekundę podczas prowadzenia, także na ekranie: polityka zapamiętuje, co było już widać.
    func updateNavigationNotifications() {
        guard let notifier else { return }
        let onRoute = state.status == .navigating && !state.isPositionLost && state.deviationState == .onRoute
        let tracksArrival = state.transportMode == .car || state.transportMode == .transit
        notifier.update(.init(
            now: Date(), isForeground: appIsForeground,
            arrival: onRoute && tracksArrival ? state.estimatedArrival : nil,
            isStationary: state.transportMode == .car && state.location.map { (0..<1).contains($0.speed) } == true,
            hazard: state.nextRouteHazard(within: NavigationAlertPolicy.hazardDistance, includesClosures: false).map {
                .init(id: $0.incident.id, title: TrafficIncidentCategory.accident.mapLabel, distance: $0.distance)
            },
            alighting: upcomingAlighting))
    }

    private var upcomingAlighting: NavigationAlertPolicy.Alighting? {
        guard let progress = state.transitProgress, progress.isOnVehicle,
              let remaining = progress.stopsUntilAlighting,
              let journey = state.route?.journey, journey.legs.indices.contains(progress.legIndex),
              let stop = journey.legs[progress.legIndex].transitStops.last else { return nil }
        let leg = journey.legs[progress.legIndex]
        let next = journey.legs.dropFirst(progress.legIndex + 1).first { $0.mode.uppercased() != "WALK" }
        return .init(rideID: "\(leg.tripID ?? "leg-\(progress.legIndex)")-\(stop.stopID)", stop: stop.name,
                     remainingStops: remaining,
                     transfer: next.map { "Potem \($0.line.map { "linia \($0)" } ?? "przesiadka"), kierunek \($0.direction ?? $0.to)" })
    }

    func answerRouteOffer(_ id: UUID, accepts: Bool) {
        guard state.routeOffer?.id == id else { return }
        accepts ? acceptRouteOffer() : dismissRouteOffer()
    }
}
