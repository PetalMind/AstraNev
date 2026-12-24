import Foundation
import Testing
@testable import NaviAstra

/// Automatyczny zapis zastępuje dane użytkownika bez pytania, więc pomyłka nie może zgubić miejsca auta.
@MainActor
struct ParkedCarCriticalTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func makeStore(_ directory: URL) -> PlaceStore {
        let store = PlaceStore(repository: LocalDataStore(directory: directory, removeLearningTrip: { _ in true }))
        store.parkedCarAddress = { _ in nil }
        return store
    }

    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("parked-car-\(UUID().uuidString)")
    }

    private func fix(north meters: Double, speed: Double, after seconds: Double, accuracy: Double = 5) -> NavigationLocation {
        NavigationLocation(coordinate: Coordinate(latitude: 52 + meters / 111_195, longitude: 21), speed: speed,
                           course: 0, accuracy: accuracy, timestamp: start.addingTimeInterval(seconds),
                           speedAccuracy: 1, courseAccuracy: 5)
    }

    @Test func replacedPlaceSurvivesUndoRestoreAndRelaunch() throws {
        let url = directory()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = makeStore(url)
        #expect(store.saveParkedCar(at: fix(north: 0, speed: 0, after: 0).coordinate, gpsAccuracy: 5))
        var first = try #require(store.parkedCar)
        first.note = "Poziom -2"
        #expect(store.updateParkedCar(first))

        #expect(store.saveParkedCar(at: fix(north: 5_000, speed: 0, after: 0).coordinate, automatic: true))
        #expect(makeStore(url).previousParkedCar?.note == "Poziom -2")
        #expect(store.undoParkedCarSave())
        #expect(store.parkedCar == first)
        #expect(store.previousParkedCar == nil)

        // Odjazd usuwa pinezkę, a cofnięcie późniejszego zapisu nie przywraca opuszczonego miejsca samo z siebie.
        #expect(store.archiveParkedCarAfterDeparture())
        #expect(store.parkedCar == nil)
        #expect(store.saveParkedCar(at: fix(north: 9_000, speed: 0, after: 0).coordinate, automatic: true))
        #expect(store.undoParkedCarSave())
        #expect(store.parkedCar == nil)
        let relaunched = makeStore(url)
        #expect(relaunched.parkedCar == nil)
        #expect(relaunched.restorePreviousParkedCar())
        #expect(relaunched.parkedCar == first)

        #expect(relaunched.moveParkedCar(to: fix(north: 30, speed: 0, after: 0).coordinate, gpsAccuracy: 4))
        #expect(relaunched.parkedCar?.note == "Poziom -2")
        #expect(relaunched.parkedCar?.id == first.id)
        #expect(relaunched.removeParkedCar())
        #expect(makeStore(url).previousParkedCar == nil)
    }

    @Test func onlyDrivingAwayClearsThePlace() {
        let car = ParkedCar(coordinate: fix(north: 0, speed: 0, after: 0).coordinate, parkedAt: start)
        func leaves(_ fixes: [NavigationLocation]) -> Bool {
            var detector = ParkedCarDepartureDetector()
            return fixes.contains { detector.observe($0, car: car) }
        }
        #expect(leaves([fix(north: 10, speed: 0, after: 0), fix(north: 200, speed: 12, after: 20), fix(north: 212, speed: 12, after: 21)]))
        #expect(!leaves([fix(north: 10, speed: 0, after: 0), fix(north: 400, speed: 1.5, after: 300), fix(north: 402, speed: 1.5, after: 301)]))
        #expect(!leaves([fix(north: 10, speed: 0, after: 0), fix(north: 900, speed: 15, after: 1), fix(north: 11, speed: 0, after: 2)]))
        #expect(!leaves([fix(north: 5_000, speed: 20, after: 0), fix(north: 5_020, speed: 20, after: 1), fix(north: 5_040, speed: 20, after: 2)]))
    }

    @Test func disconnectingFromTheCarWinsOverLaterArrivalOnFoot() async throws {
        let url = directory()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = makeStore(url)
        var enabled = true
        let monitor = ParkedCarMonitor(store: store, isEnabled: { enabled })
        var driving = fix(north: 0, speed: 14, after: 0)
        monitor.currentDrive = { .init(location: driving, startedAt: start.addingTimeInterval(-600)) }

        await monitor.carDisconnected(at: start)
        #expect(store.parkedCar == nil, "Rozłączone słuchawki w trakcie jazdy nie oznaczają postoju")
        driving = fix(north: 0, speed: 0.4, after: 0)
        await monitor.carDisconnected(at: start.addingTimeInterval(1))
        let parked = try #require(store.parkedCar)
        #expect(parked.savedAutomatically == true)
        monitor.vehicleArrived(at: fix(north: 90, speed: 1, after: 120), tripStartedAt: start.addingTimeInterval(-600))
        #expect(store.parkedCar?.coordinate == parked.coordinate)

        // Następna podróż: odjazd usuwa stare miejsce, a dojazd zapisuje nowe.
        monitor.vehicleMoved(fix(north: 5, speed: 0, after: 4_000))
        monitor.vehicleMoved(fix(north: 200, speed: 12, after: 4_020))
        monitor.vehicleMoved(fix(north: 212, speed: 12, after: 4_021))
        #expect(store.parkedCar == nil)
        monitor.vehicleArrived(at: fix(north: 8_000, speed: 0, after: 5_000), tripStartedAt: Date())
        #expect(store.parkedCar != nil)
        enabled = false
        #expect(store.removeParkedCar())
        monitor.vehicleArrived(at: fix(north: 8_000, speed: 0, after: 5_000), tripStartedAt: nil)
        #expect(store.parkedCar == nil)
    }

    @Test func reminderFallsBackToTheEndAndOldRecordsStillLoad() throws {
        var car = ParkedCar(coordinate: fix(north: 0, speed: 0, after: 0).coordinate, parkedAt: start)
        car.parkingExpiresAt = start.addingTimeInterval(3_600)
        #expect(ParkedCarReminder.fireDate(for: car, now: start) == nil)
        car.parkingReminderMinutes = 10
        #expect(ParkedCarReminder.fireDate(for: car, now: start) == start.addingTimeInterval(3_000))
        #expect(ParkedCarReminder.fireDate(for: car, now: start.addingTimeInterval(3_300)) == car.parkingExpiresAt)
        #expect(ParkedCarReminder.fireDate(for: car, now: start.addingTimeInterval(3_700)) == nil)

        let old = Data(#"{"id":"8D4E3C39-0C1C-4C0E-8C43-0D7E3B0B7E11","coordinate":{"latitude":52,"longitude":21},"parkedAt":800000000}"#.utf8)
        let decoded = try JSONDecoder().decode(ParkedCar.self, from: old)
        #expect(decoded.savedAutomatically == nil && decoded.parkingReminderMinutes == nil)
    }
}
