import Foundation
import Observation

struct NearbySearchRequest: Identifiable {
    let id = UUID()
    let category: NearbyPlaceCategory
    let nearDestination: Bool
}

@MainActor
@Observable
final class PlaceStore {
    @ObservationIgnored private let repository: LocalDataStore

    var places: [SavedPlace] { repository.places }
    var trips: [TripRecord] { repository.trips }
    var historyRevision: UInt64 { repository.historyRevision }
    var searches: [SearchHistoryEntry] { repository.searches }
    var parkedCar: ParkedCar? { repository.parkedCar }
    var previousParkedCar: ParkedCar? { repository.previousParkedCar }
    @ObservationIgnored var onParkedCarChanged: ((ParkedCar?) -> Void)?
    @ObservationIgnored var parkedCarAddress: (Coordinate) async -> String? = {
        await GUGiKAddressProvider().reverseGeocode($0)
    }

    var errorMessage: String? {
        get { repository.errorMessage }
        set { repository.errorMessage = newValue }
    }

    var selectedMapPlaces: [SearchResult] = []
    var nearbyRequest: NearbySearchRequest?

    init() {
        self.repository = LocalDataStore()
    }

    init(repository: LocalDataStore) {
        self.repository = repository
    }

    @discardableResult
    func saveParkedCar(at coordinate: Coordinate, parkedAt: Date = Date(), gpsAccuracy: Double? = nil,
                       automatic: Bool = false) -> Bool {
        let saved = parkedCarChanged(repository.saveParkedCar(
            at: coordinate, parkedAt: parkedAt, gpsAccuracy: gpsAccuracy, automatic: automatic))
        if saved { resolveParkedCarAddress() }
        return saved
    }

    @discardableResult
    func moveParkedCar(to coordinate: Coordinate, gpsAccuracy: Double? = nil) -> Bool {
        let moved = parkedCarChanged(repository.moveParkedCar(to: coordinate, gpsAccuracy: gpsAccuracy))
        if moved { resolveParkedCarAddress() }
        return moved
    }

    @discardableResult
    func updateParkedCar(_ car: ParkedCar) -> Bool { parkedCarChanged(repository.updateParkedCar(car)) }

    @discardableResult
    func removeParkedCar() -> Bool { parkedCarChanged(repository.removeParkedCar()) }

    @discardableResult
    func archiveParkedCarAfterDeparture() -> Bool { parkedCarChanged(repository.archiveParkedCarAfterDeparture()) }

    @discardableResult
    func undoParkedCarSave() -> Bool { parkedCarChanged(repository.undoParkedCarSave()) }

    @discardableResult
    func restorePreviousParkedCar() -> Bool { parkedCarChanged(repository.restorePreviousParkedCar()) }

    private func parkedCarChanged(_ succeeded: Bool) -> Bool {
        if succeeded { onParkedCarChanged?(parkedCar) }
        return succeeded
    }

    private func resolveParkedCarAddress() {
        guard let car = parkedCar else { return }
        Task {
            guard let address = await parkedCarAddress(car.coordinate), var updated = parkedCar,
                  updated.id == car.id, updated.coordinate == car.coordinate else { return }
            updated.address = address
            updateParkedCar(updated)
        }
    }

    func saveParkedCarPhoto(_ data: Data, for carID: UUID) -> String? {
        repository.saveParkedCarPhoto(data, for: carID)
    }

    func parkedCarPhotoData(for car: ParkedCar) async -> Data? {
        await repository.parkedCarPhotoData(for: car)
    }

    @discardableResult
    func add(_ destination: Destination, kind: PlaceKind = .favorite,
             customName: String? = nil, icon: SavedPlaceIcon? = nil,
             isPinned: Bool? = nil, sourceContactIdentifier: String? = nil) -> Bool {
        repository.add(destination, kind: kind, customName: customName, icon: icon,
                       isPinned: isPinned, sourceContactIdentifier: sourceContactIdentifier)
    }

    @discardableResult
    func updatePlace(_ id: UUID, customName: String?, icon: SavedPlaceIcon? = nil,
                     isPinned: Bool? = nil) -> Bool {
        repository.updatePlace(id, customName: customName, icon: icon, isPinned: isPinned)
    }

    @discardableResult
    func updateContactPlace(_ contactReference: String, destination: Destination) -> Bool {
        repository.updateContactPlace(contactReference, destination: destination)
    }

    func removePlace(_ id: UUID) {
        repository.removePlace(id)
    }

    @discardableResult
    func assignVehicle(_ vehicleID: UUID?, to tripID: UUID) -> Bool {
        repository.assignVehicle(vehicleID, to: tripID)
    }

    @discardableResult
    func addTrip(_ trip: TripRecord) -> Bool {
        repository.addTrip(trip)
    }

    @discardableResult
    func saveActiveTrip(_ trip: TripRecord) -> Bool {
        repository.saveActiveTrip(trip)
    }

    func checkpointActiveTrip(_ trip: TripRecord) {
        repository.checkpointActiveTrip(trip)
    }

    func waitForTraces() async { await repository.waitForTraces() }

    func retryPendingHistoryWrites() {
        repository.retryPendingHistoryWrites()
    }

    func recordSearch(_ destination: Destination) {
        repository.recordSearch(destination)
    }

    func removeSearch(_ id: UUID) {
        repository.removeSearch(id)
    }

    @discardableResult
    func removeTrip(_ id: UUID) -> Bool {
        repository.removeTrip(id)
    }
}
