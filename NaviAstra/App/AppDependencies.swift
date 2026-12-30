import Foundation
import UIKit

@MainActor
struct AppDependencies {
    let tripPlanning: TripPlanningService
    let energyStore: EnergyStore
    let router: AppRouter
    let navigationStore: NavigationStore
    let placeStore: PlaceStore
    let searchStore: SearchStore
    let routePlanningStore: RoutePlanningStore
    let transitStore: TransitStore
    let mapStore: MapStore
    let carAudioObserver: CarAudioDisconnectObserver

    static func live() -> AppDependencies {
        let configuredAddress = UserDefaults.standard.string(forKey: "routingServer") ?? ""
        let endpoint = URL(string: configuredAddress)
            ?? URL(string: "https://valhalla1.openstreetmap.de")!
        let transitProvider = TransitousRouteProvider()
        let transitDataProvider = TransitousTransitDataProvider()
        let navigationDependencies = NavigationSessionDependencies.live(
            routeEndpoint: endpoint,
            trafficAPIKey: TrafficCredential.read(),
            transitProvider: transitProvider,
            transitDataProvider: transitDataProvider)
        let placeStore = PlaceStore()
        let energyStore = EnergyStore()
        energyStore.historyRevisionProvider = { [weak placeStore] in placeStore?.historyRevision ?? 0 }
        let session = NavigationSession(dependencies: navigationDependencies)
        session.selectedVehicleID = { [weak energyStore] in energyStore?.selectedVehicle?.id }
        session.onTripFinished = { [weak placeStore] trip in _ = placeStore?.addTrip(trip) }
        session.onTripCheckpoint = { [weak placeStore] trip in
            placeStore?.retryPendingHistoryWrites()
            // Off screen the app may be suspended at any moment, so finish the write immediately.
            if UIApplication.shared.applicationState == .active { placeStore?.checkpointActiveTrip(trip) }
            else { _ = placeStore?.saveActiveTrip(trip) }
        }
        session.onHistoryMaintenance = { [weak placeStore] in placeStore?.retryPendingHistoryWrites() }
        placeStore.onParkedCarChanged = { ParkedCarReminder.shared.sync($0) }
        let parkedCarMonitor = ParkedCarMonitor(store: placeStore)
        parkedCarMonitor.currentDrive = { [weak session] in
            guard let session, session.state.transportMode == .car,
                  session.state.status == .navigating || session.state.status == .rerouting else { return nil }
            return .init(location: session.state.location, startedAt: session.tripSession?.startedAt)
        }
        parkedCarMonitor.isAtDestination = { [weak session] in
            session?.state.status == .arrived && session?.state.transportMode == .car
        }
        session.isOwnPlace = { [weak placeStore] destination in
            placeStore?.places.contains {
                $0.kind != .favorite && $0.destination.coordinate.distance(to: destination.coordinate) <= 60
            } == true
        }
        session.notifier = .shared
        NavigationNotifier.shared.onOfferAnswer = { [weak session] in session?.answerRouteOffer($0, accepts: $1) }
        session.onCarFix = { parkedCarMonitor.vehicleMoved($0) }
        session.onCarArrival = { parkedCarMonitor.vehicleArrived(at: $0, tripStartedAt: $1) }
        let carAudioObserver = CarAudioDisconnectObserver()
        carAudioObserver.start { Task { await parkedCarMonitor.carDisconnected() } }
        let navigationStore = NavigationStore(session: session)
        parkedCarMonitor.freshLocation = { [weak navigationStore] in await navigationStore?.freshDepartureLocation() }
        let dependencies = AppDependencies(
            tripPlanning: .shared,
            energyStore: energyStore,
            router: AppRouter(),
            navigationStore: navigationStore,
            placeStore: placeStore,
            searchStore: SearchStore(transitRepository: transitDataProvider),
            routePlanningStore: RoutePlanningStore(),
            transitStore: TransitStore(repository: transitDataProvider),
            mapStore: MapStore(),
            carAudioObserver: carAudioObserver)
        #if DEBUG
        if IOSDebugDrivingScenario.isEnabled {
            IOSDebugDrivingScenario.prepare(dependencies.navigationStore)
        } else {
            IOSDebugRoutePlanningScenario.prepare(dependencies.navigationStore)
        }
        #endif
        return dependencies
    }

    func recoverDrivingHistoryAfterLaunch() async {
        await placeStore.waitForTraces()
        await DrivingLearningEngine.shared.recoverHistoricalTripsAfterLaunch(
            records: { placeStore.trips }, historyRevision: { placeStore.historyRevision })
    }
}
