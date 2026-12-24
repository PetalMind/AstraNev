import Foundation

/// Rozpoznaje, że auto odjechało z zapisanego miejsca. Spacer obok auta ani pojedynczy
/// błędny odczyt GPS nie wystarczają.
struct ParkedCarDepartureDetector {
    private static let nearDistance = 100.0
    private static let leftDistance = 150.0
    private static let drivingSpeed = 5.0
    private static let maximumAccuracy = 50.0
    private static let memory: TimeInterval = 15 * 60
    private var carID: UUID?
    private var lastNearAt: Date?
    private var drivingFixes = 0

    mutating func observe(_ fix: NavigationLocation, car: ParkedCar) -> Bool {
        if carID != car.id { self = Self(); carID = car.id }
        guard fix.accuracy.isFinite, (0...Self.maximumAccuracy).contains(fix.accuracy) else { return false }
        let distance = fix.coordinate.distance(to: car.coordinate)
        if distance <= Self.nearDistance {
            lastNearAt = fix.timestamp
            drivingFixes = 0
            return false
        }
        guard let lastNearAt, fix.timestamp.timeIntervalSince(lastNearAt) <= Self.memory,
              distance >= Self.leftDistance, fix.speed.isFinite, fix.speed >= Self.drivingSpeed else {
            drivingFixes = 0
            return false
        }
        drivingFixes += 1
        return drivingFixes >= 2
    }
}

/// Zapisuje miejsce auta bez udziału kierowcy, także przy zablokowanym ekranie:
/// po dojeździe do celu i po rozłączeniu telefonu z autem podczas prowadzenia.
@MainActor
final class ParkedCarMonitor {
    nonisolated static let automaticSaveKey = "parkedCarAutoSave"
    /// Podczas prowadzenia samochodem: ostatnia pozycja i początek podróży.
    struct Drive {
        var location: NavigationLocation?
        var startedAt: Date?
    }

    private let store: PlaceStore
    private let isEnabled: () -> Bool
    private var departure = ParkedCarDepartureDetector()
    var currentDrive: () -> Drive? = { nil }
    var isAtDestination: () -> Bool = { false }
    var freshLocation: () async -> NavigationLocation? = { nil }

    init(store: PlaceStore, isEnabled: @escaping () -> Bool = {
        UserDefaults.standard.object(forKey: ParkedCarMonitor.automaticSaveKey) as? Bool ?? true
    }) {
        self.store = store
        self.isEnabled = isEnabled
    }

    func vehicleMoved(_ fix: NavigationLocation) {
        guard isEnabled(), let car = store.parkedCar, departure.observe(fix, car: car) else { return }
        store.archiveParkedCarAfterDeparture()
    }

    func vehicleArrived(at location: NavigationLocation, tripStartedAt: Date?) {
        guard isEnabled(), !wasSaved(since: tripStartedAt) else { return }
        save(location)
    }

    func carDisconnected(at now: Date = Date()) async {
        guard isEnabled() else { return }
        if let drive = currentDrive() {
            guard let location = drive.location, !wasSaved(since: drive.startedAt) else { return }
            let age = now.timeIntervalSince(location.timestamp)
            // W garażu podziemnym ostatni odczyt pochodzi sprzed wjazdu i nadal prowadzi do auta.
            guard age <= 15 * 60, age > 10 || location.speed < 3 else { return }
            save(location)
        } else if isAtDestination(), let car = store.parkedCar, car.savedAutomatically == true,
                  now.timeIntervalSince(car.parkedAt) <= 15 * 60 {
            // Od celu do wolnego miejsca bywa jeszcze kawałek; zgaszenie silnika wskazuje je dokładniej.
            guard let location = await freshLocation(), location.accuracy <= 50,
                  store.parkedCar?.id == car.id,
                  (20...2_000).contains(location.coordinate.distance(to: car.coordinate)) else { return }
            store.moveParkedCar(to: location.coordinate, gpsAccuracy: location.accuracy)
        }
    }

    /// Miejsce zapisane w tej podróży jest pewniejsze niż późniejszy odczyt, bo kierowca
    /// może już iść pieszo do celu.
    private func wasSaved(since start: Date?) -> Bool {
        guard let start, let car = store.parkedCar else { return false }
        return car.parkedAt >= start
    }

    private func save(_ location: NavigationLocation) {
        store.saveParkedCar(at: location.coordinate, gpsAccuracy: location.accuracy, automatic: true)
    }
}
