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
        let navigationStore = NavigationStore(session: session)
        let dependencies = AppDependencies(
            tripPlanning: .shared,
            energyStore: energyStore,
            router: AppRouter(),
            navigationStore: navigationStore,
            placeStore: placeStore,
            searchStore: SearchStore(transitRepository: transitDataProvider),
            routePlanningStore: RoutePlanningStore(),
            transitStore: TransitStore(repository: transitDataProvider),
            mapStore: MapStore())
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
