#if os(iOS)
import Foundation
import Testing
@testable import NaviAstra

@MainActor
struct VoiceGuidancePhrasesCriticalTests {
    private func turn(_ kind: ManeuverKind, streets: [String] = [], exits: Int? = nil) -> Maneuver {
        var maneuver = Maneuver(shapeIndex: 1, instruction: "Tekst dostawcy", type: kind.rawValue, streetNames: streets)
        if let exits { maneuver.roundabout = RoundaboutGuidance(exitCount: exits) }
        return maneuver
    }

    @Test func spokenTurnsUseCorrectPolishRoadNames() {
        let expected = [
            "Piotrkowska": "Skręć w prawo w ulicę Piotrkowską.",
            "Henryka Sienkiewicza": "Skręć w prawo w ulicę Henryka Sienkiewicza.",
            "Aleja Adama Mickiewicza": "Skręć w prawo w aleję Adama Mickiewicza.",
            "Aleja „Solidarności”": "Skręć w prawo w aleję Solidarności.",
            "Rondo Solidarności": "Skręć w prawo na rondo Solidarności.",
            "3 Maja": "Skręć w prawo w ulicę 3 Maja.",
            "488": "Skręć w prawo na drogę numer 488.",
            "A1": "Skręć w prawo na autostradę A1."
        ]
        for (street, text) in expected { #expect(turn(.right, streets: [street]).spokenInstruction == text) }
    }

    @Test func keepingSideAndDestinationAreNeverAnnouncedAsTurns() {
        #expect(turn(.stayRight).displayInstruction == "Trzymaj się prawej strony")
        #expect(turn(.stayLeft).spokenInstruction == "Trzymaj się lewej strony.")
        #expect(turn(.destinationRight).spokenInstruction == "Cel po prawej stronie.")
        #expect(turn(.startLeft).displayInstruction == "Tekst dostawcy")
        #expect(turn(.roundaboutEnter, exits: 2).spokenInstruction == "Na rondzie zjedź drugim zjazdem.")
    }

    @Test func distancesAreRoundedAndDeclined() {
        #expect(VoiceGuidancePhrases.sentence("Skręć w lewo.", distance: 262) == "Za 250 metrów skręć w lewo.")
        #expect(VoiceGuidancePhrases.sentence("STOP.", distance: 20) == "STOP.")
        #expect(VoiceGuidancePhrases.length(1_020) == "kilometr")
        #expect(VoiceGuidancePhrases.length(1_500) == "półtora kilometra")
        #expect(VoiceGuidancePhrases.length(3_100) == "3 kilometry")
        #expect(VoiceGuidancePhrases.length(12_000) == "12 kilometrów")
        #expect(VoiceGuidancePhrases.minutes(22 * 60) == "22 minuty")
    }

    @Test func secondCloseTurnIsAddedToTheFirst() {
        #expect(VoiceGuidancePhrases.chained(turn(.left), distance: 60, speed: 10) == "Potem od razu skręć w lewo.")
        #expect(VoiceGuidancePhrases.chained(turn(.left), distance: 400, speed: 10) == nil)
        #expect(VoiceGuidancePhrases.chained(turn(.straight), distance: 60, speed: 10) == nil)
    }

    @Test func alertsLeaveTimeToReactAndOnlyCamerasRepeat() {
        #expect(RoadAlertVoicePolicy.stage(distance: 1_000, speed: 33, isEnforcement: true) == 0)
        #expect(RoadAlertVoicePolicy.stage(distance: 190, speed: 33, isEnforcement: true) == 1)
        #expect(RoadAlertVoicePolicy.stage(distance: 30, speed: 33, isEnforcement: false) == 0)
        #expect(RoadAlertVoicePolicy.stage(distance: 900, speed: 14, isEnforcement: true) == nil)
        #expect(VoiceVerbosity.standard.includes(RoadAlertType.speedCamera))
        #expect(!VoiceVerbosity.standard.includes(RoadAlertType.giveWaySign))
        #expect(VoiceVerbosity.detailed.includes(RoadAlertType.giveWaySign))
    }

    @Test func speedReminderNeedsSustainedExcessAndDoesNotNag() {
        var reminder = SpeedLimitVoiceReminder()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func check(_ seconds: Double, _ kph: Double, _ limit: Int?) -> Bool {
            reminder.shouldRemind(speed: kph / 3.6, limit: limit, at: start.addingTimeInterval(seconds))
        }
        #expect(!check(0, 65, 50))
        #expect(!check(3, 65, 50))
        #expect(check(6, 65, 50))
        #expect(!check(20, 65, 50))
        #expect(!check(30, 55, 50))
        #expect(!check(200, 65, nil))
        #expect(!check(400, 65, 50))
        #expect(check(406, 65, 50))
    }

    @Test func reportsAreRecognisedOnlyAsCompleteCommands() {
        #expect(VoiceCommandParser.parse("Astra, zgłoś wypadek") == .report(.accident))
        #expect(VoiceCommandParser.parse("Zgłoś korek") == .report(.jam))
        #expect(VoiceCommandParser.parse("nie zgłoś wypadek") == .unknown)
    }

    @Test func routeFallbackStartsAtVehicleAndDropsPlacesAwayFromRoute() {
        let route = (0...40).map { Coordinate(latitude: 52, longitude: 21 + Double($0) * 0.0146) } // about 40 km
        let centers = NearbyPlaceSearchProvider.fallbackCenters(on: route)
        #expect(centers.first == route.first)
        #expect(centers.count == 5)
        func place(_ id: String, _ latitude: Double, _ longitude: Double) -> NearbyPlaceCandidate {
            NearbyPlaceCandidate(id: id, destination: Destination(name: id, coordinate: Coordinate(
                latitude: latitude, longitude: longitude)), category: .fuel, distanceFromRoute: 0)
        }
        let result = NearbyPlaceSearchProvider.routeCandidates(
            [place("dalej", 52.001, 21.3), place("obok", 52.2, 21.1), place("bliżej", 52.001, 21.05),
             place("dalej", 52.001, 21.3)], along: route, radius: 5_000, resultLimit: 10)
        #expect(result.map(\.id) == ["bliżej", "dalej"])
        #expect((result.first?.distanceFromRoute ?? 0) > 3_000)
    }
}
#endif
