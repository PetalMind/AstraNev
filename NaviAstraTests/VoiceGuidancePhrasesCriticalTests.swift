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
        #expect(!VoiceVerbosity.standard.includes(RoadAlertType.stopSign))
        #expect(VoiceVerbosity.detailed.includes(RoadAlertType.stopSign))
        #expect(VoiceVerbosity.allCases.allSatisfy { !$0.includes(RoadAlertType.giveWaySign) })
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

    @Test func approachingTrafficIsAnnouncedOnceWithDistanceEvenInConciseGuidance() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let route = NavigationRoute(coordinates: [Coordinate(latitude: 52, longitude: 21),
                                                  Coordinate(latitude: 52.01, longitude: 21)],
                                    distance: 1_112, expectedTravelTime: 600, maneuvers: [])
        let coordinate = try #require(route.coordinates.first)
        let voice = VoiceGuidanceEngine(preferences: .init(isEnabled: true, verbosity: .concise,
            voiceIdentifier: nil, speechRate: 0.5, volume: 1))
        for (category, label) in [(TrafficIncidentCategory.jam, "zaczyna się korek"),
                                  (.roadClosed, "droga jest zamknięta")] {
            let early = try #require(voice.trafficNotice(category, coordinate: coordinate, distance: 505, reportID: "odcinek"))
            let matched = Coordinate(latitude: coordinate.latitude + 0.0005, longitude: coordinate.longitude)
            let close = try #require(voice.trafficNotice(category, coordinate: matched, distance: 35, reportID: "odcinek"))
            #expect(early.text == "Za 500 metrów \(label).")
            #expect(close.text.lowercased() == "\(label).")
            #expect(early.key == close.key)
            #expect(voice.trafficNotice(category, coordinate: coordinate, distance: 200, reportID: "drugie-źródło")?.key == early.key)
            #expect(voice.trafficNotice(category, coordinate: coordinate, distance: -2) == nil)
        }
        voice.setEnabled(false)
        #expect(voice.trafficNotice(.jam, coordinate: coordinate, distance: 300) == nil)

        func segment(_ start: Double, _ end: Double, id: UUID, date: Date, closed: Bool = false) -> RouteTrafficSegment {
            RouteTrafficSegment(id: String(start), routeID: id, startDistance: start, endDistance: end,
                coordinates: route.coordinates, colorHex: 0, isRoadClosure: closed,
                currentSpeedKph: 5, freeFlowSpeedKph: 50, measuredAt: date)
        }
        let measured = [segment(100, 180, id: route.id, date: now), segment(180, 320, id: route.id, date: now),
                        segment(390, 460, id: route.id, date: now, closed: true),
                        segment(600, 700, id: route.id, date: now.addingTimeInterval(-300)),
                        segment(700, 800, id: UUID(), date: now)]
        func notices(_ incidents: [TrafficIncident]) -> [TrafficIncident] {
            RouteTrafficMonitor.flowNotices(in: TrafficSnapshot(flow: nil, incidents: incidents,
                routeFlowSegments: measured, updatedAt: now, partialError: nil, incidentDataAvailable: true),
                on: route, at: now)
        }
        #expect(notices([]).map(\.category) == [.jam, .roadClosed])
        #expect(notices([]).compactMap(\.distanceAlongRoute) == [100, 390])
        let reported = TrafficIncident(id: "reported", description: "Korek", coordinate: coordinate,
            delaySeconds: nil, category: .jam, severity: .moderate, distanceAlongRoute: 120, observedAt: now)
        #expect(notices([reported]).map(\.category) == [.roadClosed])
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
