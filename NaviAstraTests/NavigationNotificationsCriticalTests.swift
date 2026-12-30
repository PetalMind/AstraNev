import Foundation
import Testing
@testable import NaviAstra

/// Powiadomienie w złej chwili odwraca uwagę kierowcy, a pominięte nie ostrzeże go wcale.
@MainActor struct NavigationNotificationsCriticalTests {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func snapshot(_ seconds: TimeInterval, foreground: Bool = false, arrival: TimeInterval? = nil,
                          stationary: Bool = false, hazard: NavigationAlertPolicy.Hazard? = nil,
                          alighting: NavigationAlertPolicy.Alighting? = nil) -> NavigationAlertPolicy.Snapshot {
        .init(now: start.addingTimeInterval(seconds), isForeground: foreground,
              arrival: arrival.map { start.addingTimeInterval($0) }, isStationary: stationary,
              hazard: hazard, alighting: alighting)
    }

    @Test func hazardIsAnnouncedOnceAndNeverAfterItWasVisibleInTheApp() {
        var policy = NavigationAlertPolicy()
        let accident = NavigationAlertPolicy.Hazard(id: "a", title: "Wypadek", distance: 9_000)
        #expect(policy.alerts(for: snapshot(0, foreground: true, hazard: accident)).isEmpty)
        // Pasek pojawia się dopiero od 5 km, więc tego wypadku kierowca jeszcze nie widział.
        #expect(policy.alerts(for: snapshot(1, hazard: accident)) == [.hazard(accident)])
        #expect(policy.alerts(for: snapshot(2, hazard: accident)).isEmpty)

        let seen = NavigationAlertPolicy.Hazard(id: "b", title: "Zamknięcie", distance: 4_000)
        #expect(policy.alerts(for: snapshot(3, foreground: true, hazard: seen)).isEmpty)
        #expect(policy.alerts(for: snapshot(4, hazard: seen)).isEmpty)
    }

    @Test func delayNeedsConfirmationAndIgnoresJumpsAndOwnStops() {
        var policy = NavigationAlertPolicy()
        #expect(policy.alerts(for: snapshot(0, arrival: 3_600)).isEmpty)
        // Chwilowy skok po utracie GPS.
        #expect(policy.alerts(for: snapshot(10, arrival: 4_800)).isEmpty)
        #expect(policy.alerts(for: snapshot(40, arrival: 3_600)).isEmpty)
        #expect(policy.alerts(for: snapshot(80, arrival: 4_800)).isEmpty)
        #expect(policy.alerts(for: snapshot(141, arrival: 4_800))
            == [.delay(minutes: 20, arrival: start.addingTimeInterval(4_800))])
        #expect(policy.alerts(for: snapshot(300, arrival: 4_800)).isEmpty)

        var refuelling = NavigationAlertPolicy()
        #expect(refuelling.alerts(for: snapshot(0, arrival: 3_600)).isEmpty)
        for minute in 1...20 {
            let elapsed = Double(minute) * 60
            #expect(refuelling.alerts(for: snapshot(elapsed, arrival: 3_600 + elapsed, stationary: true)).isEmpty)
        }
    }

    @Test func alightingIsAnnouncedBeforeTheStopOncePerStage() {
        var policy = NavigationAlertPolicy()
        func ride(_ stops: Int) -> NavigationAlertPolicy.Alighting {
            .init(rideID: "15", stop: "Rondo", remainingStops: stops, transfer: nil)
        }
        #expect(policy.alerts(for: snapshot(0, alighting: ride(3))).isEmpty)
        #expect(policy.alerts(for: snapshot(1, alighting: ride(2))) == [.alighting(ride(2))])
        #expect(policy.alerts(for: snapshot(2, alighting: ride(2))).isEmpty)
        #expect(policy.alerts(for: snapshot(3, alighting: ride(1))) == [.alighting(ride(1))])
    }

    @Test func journeyScheduleNeverPromisesAnUnreachableArrival() {
        let target = start.addingTimeInterval(3_600)
        let possible = JourneySchedule(mode: .arriveBy, target: target, travelTime: 1_800, now: start)
        #expect(possible == JourneySchedule(departure: start.addingTimeInterval(1_800), arrival: target))
        let late = JourneySchedule(mode: .arriveBy, target: target, travelTime: 5_400, now: start)
        #expect(late == JourneySchedule(departure: start, arrival: start.addingTimeInterval(5_400), missesTarget: true))
        #expect(JourneyTimeMode.departAt.isExpired(target: start, at: start.addingTimeInterval(1)))
        #expect(!JourneyTimeMode.now.isExpired(target: start, at: start.addingTimeInterval(1)))
    }
}
