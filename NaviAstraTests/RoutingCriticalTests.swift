import Foundation
import Testing
@testable import NaviAstra

/// Regressions in navigation decisions and EV reachability, not UI behavior.
@MainActor
struct RoutingCriticalTests {
    @Test func detailedRoadEventsPreserveEvidenceAndSeparateSafetyFromRouting() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let json = #"""
        {"incidents":[{"geometry":{"type":"LineString","coordinates":[[21,52],[21,52.01]]},
        "properties":{"id":"closure","iconCategory":"roadClosed","magnitudeOfDelay":"major",
        "events":[{"code":401,"description":"Droga zamknięta","iconCategory":"roadClosed"},
        {"code":99999,"description":"Przedmioty na jezdni","iconCategory":"dangerousConditions"}],
        "startTime":"2020-01-01T00:00:00Z","endTime":"2040-01-01T00:00:00.000Z",
        "numberOfReports":3,"lastReportTime":"2020-01-01T00:00:00Z","probabilityOfOccurrence":"probable"}}]}
        """#
        let closure = try #require(TomTomTrafficProvider.decodeIncidents(Data(json.utf8), observedAt: now).first)
        #expect(closure.events.map(\.code) == [401, 99999])
        #expect(closure.detailDescriptions == ["Przedmioty na jezdni"])
        #expect(closure.isRoadClosure)
        #expect(closure.community?.numberOfReports == 3)
        #expect(closure.expiresAt != nil)
        #expect(try TomTomTrafficProvider.decodeIncidents(Data(json.utf8),
            observedAt: Date(timeIntervalSince1970: 2_300_000_000)).isEmpty)
        let route = NavigationRoute(coordinates: closure.geometry, distance: 1_112,
            expectedTravelTime: 100, maneuvers: [])
        let matched = try #require(RouteTrafficMonitor.matching([closure], to: route, from: 0,
            through: 1_112, routeGeometry: RouteProgressGeometry(route)).first)
        #expect(matched.events.map(\.code) == closure.events.map(\.code))
        #expect(matched.expiresAt == closure.expiresAt)
        #expect(matched.community?.numberOfReports == 3)
        // Explicit informational causes must never turn into a closure or ETA penalty.
        let police = TrafficIncident(id: "police", description: "Kontrola policyjna",
            coordinate: route.coordinates.last!, delaySeconds: 900,
            category: .roadClosed, severity: .major, cause: .policeCheckpoint)
        #expect(!police.isRoadClosure)
        #expect(police.routingDelaySeconds == nil)
        #expect(SafetyAlertEngine.alerts(in: [police], at: now).count == 1)
        let snapshot = TrafficSnapshot(flow: nil, incidents: [police], updatedAt: .now,
            partialError: nil, incidentDataAvailable: true)
        #expect(abs(RoadRouteETA.estimate(route, from: 0, traffic: snapshot) - 100) < 0.001)
        let expired = TrafficIncident(id: "expired", description: "Wypadek", coordinate: police.coordinate,
            delaySeconds: 900, category: .accident, severity: .major, expiresAt: .distantPast)
        #expect(SafetyAlertEngine.alerts(in: [expired], at: now).isEmpty)
        #expect(RouteTrafficMonitor.incidentProjection(expired, geometry: RouteProgressGeometry(route)) == nil)
        let jam = TrafficIncident(id: "jam", description: "Korek", coordinate: police.coordinate,
            delaySeconds: 75, category: .jam, severity: .moderate)
        #expect(jam.mapAlert(showsCongestion: true)?.title == "Korek")
        #expect(jam.mapAlert(showsCongestion: true)?.symbolName == TrafficIncidentCategory.jam.mapSymbolName)
        #expect(jam.mapAlert(showsCongestion: false) == nil)
        let mixed = TrafficIncident(id: "jam-accident", description: "Wypadek i korek",
            coordinate: police.coordinate, delaySeconds: nil, category: .jam, severity: .major,
            events: [RoadEventDetail(code: nil, description: nil, category: .accident)])
        #expect(mixed.mapAlert(showsCongestion: true)?.title == TrafficIncidentCategory.accident.mapLabel)
        #expect(closure.mapAlert(showsCongestion: true)?.title == TrafficIncidentCategory.roadClosed.mapLabel)
    }

    @Test func osmRestrictionsPreserveEmbeddedValuesAndConditionalMeaning() throws {
        let height = try #require(OSMHeightRestriction.parse(["traffic_sign": "PL:B-16[3,5];B-18[12]" ]))
        #expect(height.value == "3,5 m")
        #expect(height.source == .explicitTrafficSign)
        let weight = OSMWeightRestriction.parse(["traffic_sign": "PL:B-16[3,5];B-18[12]"])
        #expect(weight.first?.value == "12 t")
        #expect(OSMHeightRestriction.parse(["maxheight:physical": "3.5"]) == nil)
        // Conditional-only restrictions may appear on the map, but cannot become unconditional route alerts.
        let tags = ["maxheight:conditional": "3.5 @ (Mo-Fr 08:00-18:00)"]
        #expect(OSMHeightRestriction.parse(tags) == nil)
        let conditional = try #require(OSMHeightRestriction.parse(tags, includeConditional: true))
        #expect(conditional.value == nil)
        #expect(conditional.condition == tags["maxheight:conditional"])
        #expect(OSMWeightRestriction.parse(["hgv:conditional": "no @ (Su)"]).isEmpty)
        let trucks = OSMWeightRestriction.parse(["hgv:conditional": "no @ (Su)"], includeConditional: true)
        #expect(trucks.first?.condition == "no @ (Su)")
        #expect(trucks.first?.value == nil)
        #expect(OSMWeightRestriction.parse(["hgv:conditional": "yes @ (Su)"], includeConditional: true).isEmpty)
    }

    @Test func remainingETAUsesSegmentTimesAndMeasuredTrafficWithoutDoubleCounting() throws {
        let coordinates = [Coordinate(latitude: 52, longitude: 21),
                           Coordinate(latitude: 52.01, longitude: 21),
                           Coordinate(latitude: 52.02, longitude: 21)]
        var route = NavigationRoute(coordinates: coordinates, distance: 2_224,
                                    expectedTravelTime: 1_000, maneuvers: [])
        let length = RouteProgressGeometry(route).length
        let half = length / 2
        route.travelSegments = [RouteTravelSegment(startDistance: 0, endDistance: half, duration: 100),
                                RouteTravelSegment(startDistance: half, endDistance: length, duration: 900)]
        #expect(abs(RoadRouteETA.estimate(route, from: half, traffic: nil) - 900) < 0.001)
        let segment = RouteTrafficSegment(id: "flow", routeID: route.id, startDistance: half,
            endDistance: length, coordinates: Array(coordinates.suffix(2)), colorHex: 0,
            isRoadClosure: false, currentSpeedKph: half / 1_800 * 3.6, freeFlowSpeedKph: 50)
        let incident = TrafficIncident(id: "jam", description: "Korek", coordinate: coordinates[2],
            delaySeconds: 600, category: .jam, severity: .major, distanceAlongRoute: length)
        let traffic = TrafficSnapshot(flow: nil, incidents: [incident], routeFlowSegments: [segment],
                                      updatedAt: Date(), partialError: nil, incidentDataAvailable: true)
        #expect(abs(RoadRouteETA.estimate(route, from: half, traffic: traffic) - 1_800) < 0.001)
        let stale = TrafficSnapshot(flow: nil, incidents: [incident], routeFlowSegments: [segment],
                                    updatedAt: Date().addingTimeInterval(-300), partialError: nil,
                                    incidentDataAvailable: true)
        #expect(abs(RoadRouteETA.estimate(route, from: half, traffic: stale) - 900) < 0.001)
        // The navigation cache must preserve the same decisions throughout a trip,
        // including stale measurements, closures, a replaced route, and a reset.
        var tracker = RouteProgressTracker()
        for distance in [0, half / 2, half, length - 10] {
            for snapshot in [nil, traffic, stale] {
                let expected = RoadRouteETA.estimate(route, from: distance, traffic: snapshot, paceMultiplier: 1.2)
                let cached = tracker.estimateRoadETA(route: route, from: distance,
                    traffic: snapshot, paceMultiplier: 1.2)
                #expect(abs(cached - expected) < 0.001)
            }
        }
        let closed = RouteTrafficSegment(id: "closed", routeID: route.id, startDistance: half,
            endDistance: length, coordinates: Array(coordinates.suffix(2)), colorHex: 0,
            isRoadClosure: true, currentSpeedKph: nil, freeFlowSpeedKph: nil)
        let closure = TrafficSnapshot(flow: nil, incidents: [], routeFlowSegments: [closed],
            updatedAt: .now, partialError: nil, incidentDataAvailable: true)
        #expect(!tracker.estimateRoadETA(route: route, from: 0, traffic: closure).isFinite)
        #expect(tracker.estimateRoadETA(route: route, from: 0, traffic: nil).isFinite)
        let replacement = NavigationRoute(coordinates: coordinates, distance: length,
            expectedTravelTime: 250, maneuvers: [])
        #expect(abs(tracker.estimateRoadETA(route: replacement, from: 0, traffic: nil) - 250) < 0.001)
        route.travelSegments = []
        tracker.invalidateRoadGeometry()
        #expect(abs(tracker.estimateRoadETA(route: route, from: half, traffic: nil) - 500) < 0.001)

        // Cropping colored geometry must keep the GPS boundary and every road bend.
        let geometry = RouteProgressGeometry(route)
        let parts = RouteTrafficMapGeometry.coloredLine(geometry, from: half / 2, through: length,
            segments: [segment], defaultColor: 0x123456)
        #expect(parts.map(\.colorHex) == [0x123456, segment.colorHex])
        #expect(parts.first?.coordinates.first == geometry.coordinate(at: half / 2))
        #expect(parts.first?.coordinates.last == parts.last?.coordinates.first)
        #expect(parts.last?.coordinates.last == coordinates.last)
        #expect(geometry.corridor(from: half, through: length) == Array(coordinates.suffix(2)))
        #expect(geometry.corridor(from: length, through: length).isEmpty)
        #expect(geometry.firstVertex(after: length) == coordinates.count)
        let reverse = RouteProjection(coordinate: coordinates[0], distanceFromRoute: 0, alongRoute: 0, segment: 0)
        #expect(!RoadRouteETA.canFollow(route, projection: reverse, heading: 180))
    }

    @Test func evPlansReachableStationsBeyondOldCutoffAndRetainsFallbacks() {
        func charger(_ id: String, _ position: Double, _ power: Double) -> NearbyPlaceCandidate {
            NearbyPlaceCandidate(id: id,
                destination: Destination(name: id, coordinate: Coordinate(latitude: 52, longitude: 21)),
                category: .charging, distanceFromRoute: position,
                chargingStation: ChargingStationCapabilities(connectorTypes: ["ccs"], maximumPowerKW: power,
                    chargingPointCount: 1, publicAccess: true, availability: .unknown))
        }
        let stations = [charger("early", 180_000, 50), charger("reachable", 220_000, 150)]
        let plans = EVStopPlanner.plans(chargers: stations, routeLength: 400_000,
                                       initialRange: 300_000, fullRange: 300_000,
                                       consumption: 18, maximumPower: 150)
        #expect(plans.contains { $0.map(\.id) == ["reachable"] })
        #expect(plans.contains { $0.map(\.id) == ["early"] })
        #expect(EVStopPlanner.plans(chargers: [charger("unreachable", 250_000, 150)],
            routeLength: 400_000, initialRange: 300_000, fullRange: 300_000,
            consumption: 18, maximumPower: 150).isEmpty)
        let lowSOC = EVStopPlanner.chargingTime(from: 0.2, to: 0.4, batteryKWh: 60, power: 100)
        let highSOC = EVStopPlanner.chargingTime(from: 0.8, to: 1, batteryKWh: 60, power: 100)
        #expect(highSOC > lowSOC)
        #expect(lowSOC > 12 / 100 * 3_600 + 300)
    }

    @Test func supersededRoadRequestsRejectResultsAndCancelTheirWork() async throws {
        let token = TransitPlanningCancellationToken()
        let child = Task { () throws -> Void in
            try await RoadRoutingContext.$cancellationToken.withValue(token) {
                token.cancel()
                // Even cancellation registered after a superseding request must fire immediately.
                let cancelledTask = Task { try await Task.sleep(for: .seconds(30)) }
                let handler = token.addCancellationHandler { cancelledTask.cancel() }
                defer { token.removeCancellationHandler(handler) }
                do { try await cancelledTask.value; Issue.record("Superseded work continued") }
                catch is CancellationError { }
                try RoadRoutingContext.checkCancellation()
            }
        }
        do { try await child.value; Issue.record("Cancelled result accepted") }
        catch is CancellationError { }
    }
    @Test func trafficDecisionsRejectAdjacentAndCrossingClosuresAcrossETAAndGuidance() {
        let road = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.01, longitude: 21)]
        let route = NavigationRoute(coordinates: road, distance: 1_112, expectedTravelTime: 100, maneuvers: [])
        let geometry = RouteProgressGeometry(route)
        let session = NavigationSession(dependencies: .live(
            routeEndpoint: URL(string: "https://routing.invalid")!, trafficAPIKey: nil))
        let neighboring = [Coordinate(latitude: 52.002, longitude: 21.0004),
                           Coordinate(latitude: 52.008, longitude: 21.0004)]
        let crossing = [Coordinate(latitude: 52.005, longitude: 20.999),
                        Coordinate(latitude: 52.005, longitude: 21.001)]
        let onRoad = [Coordinate(latitude: 52.002, longitude: 21), Coordinate(latitude: 52.008, longitude: 21)]
        for (index, points) in [neighboring, crossing, [onRoad[0]], onRoad].enumerated() {
            let incident = TrafficIncident(id: "closure-\(index)", description: "Zamknięcie",
                coordinate: points[0], delaySeconds: nil, category: .roadClosed, severity: .major,
                geometry: points)
            let accepted = index == 3
            #expect((RouteTrafficMonitor.incidentProjection(incident, geometry: geometry) != nil) == accepted)
            #expect((session.distanceToTrafficIncident(incident, on: route, after: 0) != nil) == accepted)
            let snapshot = TrafficSnapshot(flow: nil, incidents: [incident], updatedAt: .now,
                                           partialError: nil, incidentDataAvailable: true)
            #expect(RoadRouteETA.estimate(route, from: 0, traffic: snapshot).isFinite != accepted)
            #expect(RouteTrafficMonitor.matching([incident], to: route, from: 0, through: geometry.length,
                                                 routeGeometry: geometry).isEmpty != accepted)
        }
    }

    @Test func roadSignDecisionsRequireTheDriversRoadAndApproach() {
        let road = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.01, longitude: 21)]
        let position = Coordinate(latitude: 52.005, longitude: 21)
        let sideRoad = [Coordinate(latitude: 52.005, longitude: 20.999),
                        Coordinate(latitude: 52.005, longitude: 21.001)]
        let forward = RoadSignRouteContext(road: road, forward: true, travelBearing: nil)
        let reverse = RoadSignRouteContext(road: road, forward: false, travelBearing: nil)
        let side = RoadSignRouteContext(road: sideRoad, forward: nil, travelBearing: nil)
        let alerts = [forward, reverse, side].enumerated().map { index, context in
            RoadSafetyAlert(id: "stop-\(index)", type: .stopSign, coordinate: position,
                            source: .openStreetMap, signRouteContext: context)
        } + [RoadSafetyAlert(id: "ambiguous", type: .stopSign, coordinate: position, source: .openStreetMap)]
        let snapshot = RoadDataSnapshot(speedSegments: [], alerts: alerts, fetchedAt: .now)
        #expect(snapshot.matchedAlerts(on: road).map(\.id) == ["stop-0"])
        #expect(snapshot.matchedAlerts(on: Array(road.reversed())).map(\.id) == ["stop-1"])
    }

    @Test func carSelectionHonorsDistanceAndDoesNotInventDelays() {
        let points = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.01, longitude: 21)]
        let short = NavigationRoute(coordinates: points, distance: 1_112, expectedTravelTime: 1_000,
                                    maneuvers: [])
        let fast = NavigationRoute(coordinates: points, distance: 1_300, expectedTravelTime: 660,
                                   maneuvers: [])
        #expect(RouteScoringEngine.ranked([short, fast], preference: .fastest).first?.id == fast.id)
        #expect(RouteScoringEngine.ranked([fast, short], preference: .shortest).first?.id == short.id)
        #expect(RouteScoringEngine.score(short).travelTime == short.expectedTravelTime)
        #expect(RouteScoringEngine.score(short).tollCost == nil)
        #expect(RouteScoringEngine.score(short).reliabilityCost == nil)
    }

    @Test func enforcementRequiresTheMeasuredRoadAndTravelDirection() {
        let road = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.01, longitude: 21)]
        let device = Coordinate(latitude: 52.005, longitude: 21)
        let serviceRoad = road.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude + 0.00008) }
        let expressway = OSMRoadSpeedSegment(id: 1, coordinates: road, tags: ["oneway": "yes"])
        let service = OSMRoadSpeedSegment(id: 2, coordinates: serviceRoad, tags: ["highway": "service"])
        let context = RoadSignRouteContext(road: road, forward: true, travelBearing: nil, roadID: 1)
        let types: [RoadAlertType] = [.speedCamera, .redLightCamera, .averageSpeedStart, .stopSign]
        for type in types {
            let alert = RoadSafetyAlert(id: type.rawValue, type: type, coordinate: device,
                                        source: .openStreetMap, signRouteContext: context)
            let snapshot = RoadDataSnapshot(speedSegments: [], alerts: [alert], fetchedAt: .now,
                                            roadSegments: [expressway, service])
            #expect(snapshot.matchedAlerts(on: road).count == 1)
            #expect(snapshot.matchedAlerts(on: serviceRoad).isEmpty)
            #expect(snapshot.matchedAlerts(on: Array(road.reversed())).isEmpty)
        }
        let unknown = RoadSafetyAlert(id: "official", type: .speedCamera, coordinate: device, source: .canard)
        #expect(RoadDataSnapshot(speedSegments: [], alerts: [unknown], fetchedAt: .now).matchedAlerts(on: road).isEmpty)
        let bidirectional = OSMRoadSpeedSegment(id: 1, coordinates: road, tags: [:])
        #expect(RoadDataSnapshot(speedSegments: [], alerts: [unknown], fetchedAt: .now,
                                roadSegments: [bidirectional]).matchedAlerts(on: road).isEmpty)
        let official = RoadDataSnapshot(speedSegments: [], alerts: [unknown], fetchedAt: .now,
                                        roadSegments: [expressway, service])
        #expect(official.matchedAlerts(on: road).count == 1)
        #expect(official.matchedAlerts(on: serviceRoad).isEmpty)
        let sectionStart = Coordinate(latitude: 52.002, longitude: 21)
        let sectionEnd = Coordinate(latitude: 52.008, longitude: 21)
        let section = [RoadSafetyAlert(id: "section-a", type: .averageSpeedStart, coordinate: sectionStart,
                                       source: .canard, sectionOtherEnd: sectionEnd),
                       RoadSafetyAlert(id: "section-b", type: .averageSpeedEnd, coordinate: sectionEnd,
                                       source: .canard, sectionOtherEnd: sectionStart)]
        let snapshot = RoadDataSnapshot(speedSegments: [], alerts: section, fetchedAt: .now,
                                        roadSegments: [expressway, service])
        #expect(snapshot.matchedAlerts(on: road).map(\.type) == [.averageSpeedStart, .averageSpeedEnd])
        #expect(snapshot.matchedAlerts(on: serviceRoad).isEmpty)
        #expect(snapshot.matchedAlerts(on: [device, road[1]]).map(\.type) == [.averageSpeedEnd])
    }

    @Test func safetyPresentationRejectsUncertainGPSAndAppliesLimitsAfterTheSign() throws {
        let state = NavigationState()
        let road = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.01, longitude: 21)]
        let route = NavigationRoute(coordinates: road, distance: 1_112, expectedTravelTime: 100, maneuvers: [])
        let location = NavigationLocation(coordinate: Coordinate(latitude: 52.005, longitude: 21),
                                          speed: 15, course: 0, accuracy: 5, timestamp: .now)
        let projection = try #require(MapMatcher.project(location.coordinate, onto: road))
        state.route = route
        state.status = .navigating
        state.location = location
        state.routeMatch = NavigationRouteMatch(routeID: route.id, locationTimestamp: location.timestamp,
                                                match: RouteMatch(projection: projection, confidence: 0.95))
        let context = RoadSignRouteContext(road: road, forward: true, travelBearing: nil)
        state.roadSafetyAlerts = [RoadSafetyAlert(id: "limit", type: .speedLimitSign,
            coordinate: location.coordinate, source: .openStreetMap, speedLimitKph: 70,
            distanceAlongRoute: projection.alongRoute + 100, signRouteContext: context)]
        #expect(MapDisplayPriorityEngine.upcomingAlerts(in: state).count == 1)
        #expect(MapDisplayPriorityEngine.passedSpeedLimit(in: state) == nil)
        state.roadSafetyAlerts[0].distanceAlongRoute = projection.alongRoute - 10
        #expect(MapDisplayPriorityEngine.upcomingAlerts(in: state).isEmpty)
        #expect(MapDisplayPriorityEngine.passedSpeedLimit(in: state) == 70)
        state.roadSafetyAlerts[0].signCode = "B-34"
        #expect(MapDisplayPriorityEngine.passedSpeedLimit(in: state) == nil)
        let nearbyRoad = road.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude + 0.00008) }
        state.roadAlertRoadSegments = [OSMRoadSpeedSegment(id: 1, coordinates: road, tags: ["oneway": "yes"]),
                                       OSMRoadSpeedSegment(id: 2, coordinates: nearbyRoad, tags: [:])]
        #expect(MapDisplayPriorityEngine.canPresentRouteAlerts(state))
        state.location?.coordinate.longitude += 0.00008
        #expect(!MapDisplayPriorityEngine.canPresentRouteAlerts(state))
        state.location = location
        state.location?.course = 180
        #expect(!MapDisplayPriorityEngine.canPresentRouteAlerts(state))
        state.location = location
        for (ambiguous, confidence, age) in [(true, 0.95, 0.0), (false, 0.2, 0.0), (false, 0.95, 30.0)] {
            state.routeMatch = NavigationRouteMatch(routeID: route.id, locationTimestamp: location.timestamp,
                match: RouteMatch(projection: projection, confidence: confidence), isAmbiguous: ambiguous)
            state.location?.timestamp = location.timestamp.addingTimeInterval(-age)
            #expect(!MapDisplayPriorityEngine.canPresentRouteAlerts(state))
            #expect(MapDisplayPriorityEngine.upcomingAlerts(in: state).isEmpty)
        }
    }

    @Test func onlyHazardsAndLowerLimitsWarnTheDriver() {
        func presence(_ type: RoadAlertType, code: String? = nil, speed: Int? = nil, value: String? = nil,
                      limit: Int? = 70) -> MapDisplayPriorityEngine.DrivingPresence {
            MapDisplayPriorityEngine.drivingPresence(of: RoadSafetyAlert(id: "sign", type: type,
                coordinate: Coordinate(latitude: 52, longitude: 21), source: .openStreetMap,
                speedLimitKph: speed, signCode: code, signValue: value), currentLimit: limit)
        }
        for type in [RoadAlertType.speedCamera, .averageSpeedStart, .redLightCamera, .railwayCrossing,
                     .schoolZone, .dangerousCurve, .noEntrySign, .roadClosed] {
            #expect(presence(type) == .warning)
        }
        #expect(presence(.giveWaySign, code: "PL:A-7") == .hidden)
        #expect(presence(.noOvertakingSign, code: "PL:B-25") == .hidden)
        #expect(presence(.trafficSign, code: "PL:C-12") == .hidden)
        #expect(presence(.trafficSign, code: "PL:B-1") == .warning)
        #expect(presence(.stopSign, code: "PL:B-20") == .mapOnly)
        #expect(presence(.speedLimitSign, code: "PL:B-33[50]", speed: 50) == .warning)
        #expect(presence(.speedLimitSign, code: "PL:B-33[70]", speed: 70) == .hidden)
        #expect(presence(.speedLimitSign, code: "PL:B-34", speed: 50) == .hidden)
        #expect(presence(.speedLimitSign, code: "PL:B-33[90]", speed: 90, limit: nil) == .warning)
        #expect(presence(.trafficZoneSign, code: "PL:D-42") == .warning)
        #expect(presence(.trafficZoneSign, code: "PL:D-42", limit: 50) == .hidden)
        #expect(presence(.trafficZoneSign, code: "PL:D-43") == .hidden)
        #expect(presence(.heightLimitSign, code: "PL:B-16", value: "2,5 m") == .warning)
        #expect(presence(.heightLimitSign, code: "PL:B-16", value: "4 m") == .hidden)
        #expect(presence(.weightLimitSign, code: "PL:B-18", value: "2,5 t") == .warning)
        #expect(presence(.weightLimitSign, code: "PL:B-18", value: "15 t") == .hidden)
    }

    @Test func flowAndIncidentClosuresShareDetourEvidenceAndExpire() throws {
        let road = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.01, longitude: 21)]
        let route = NavigationRoute(coordinates: road, distance: 1_112, expectedTravelTime: 100, maneuvers: [])
        let flowRoad = [Coordinate(latitude: 52.001, longitude: 21), Coordinate(latitude: 52.004, longitude: 21)]
        let incidentRoad = [Coordinate(latitude: 52.006, longitude: 21), Coordinate(latitude: 52.008, longitude: 21)]
        let flow = RouteTrafficSegment(id: "closed-flow", routeID: route.id, startDistance: 110,
            endDistance: 445, coordinates: flowRoad, colorHex: 0, isRoadClosure: true, measuredAt: .now)
        let incident = TrafficIncident(id: "closed-incident", description: "Zamknięcie", coordinate: incidentRoad[0],
            delaySeconds: nil, category: .roadClosed, severity: .major, geometry: incidentRoad, observedAt: .now)
        let snapshot = TrafficSnapshot(flow: nil, incidents: [incident], routeFlowSegments: [flow],
            updatedAt: .now, partialError: nil, incidentDataAvailable: true)
        let closures = ConfirmedRoadClosure.evidence(in: snapshot, route: route)
        #expect(closures.count == 2)
        #expect(try closures.allSatisfy { try $0.avoidance().intersects(route) })
        #expect(closures.allSatisfy { !$0.isFresh(at: Date().addingTimeInterval(241)) })
        let session = NavigationSession(dependencies: .live(
            routeEndpoint: URL(string: "https://routing.invalid")!, trafficAPIKey: nil))
        let flowOnly = TrafficSnapshot(flow: nil, incidents: [], routeFlowSegments: [flow],
            updatedAt: .now, partialError: nil, incidentDataAvailable: false)
        #expect(session.confirmedClosureAhead(in: flowOnly, on: route, progress: nil) != nil)
        #expect(!RoadRouteETA.estimate(route, from: 220, traffic: flowOnly).isFinite)
        #expect(RouteReliability.evaluate(route: route, from: 220, traffic: flowOnly).hasConfirmedClosure)
        // The second closure remains part of the avoidance set, not just the closest one.
        _ = session.confirmedClosureAhead(in: snapshot, on: route, progress: nil)
        #expect(session.knownRoadClosures.count == 2)
    }

    enum SpeedLimitGapEnd: CaseIterable, Sendable { case newLimit, anotherRoad, reverse, ambiguous, offRoute, time, distance }

    @Test func distanceToTheNextKnownSpeedRuleContinuesAcrossEquivalentSections() {
        let first = RouteSpeedInterval(startMeters: 0, endMeters: 100, rule: .posted(50))
        let next = RouteSpeedInterval(startMeters: 100, endMeters: 350, rule: .posted(50))
        let faster = RouteSpeedInterval(startMeters: 350, endMeters: 500, rule: .posted(80))
        let end = RouteSpeedInterval(startMeters: 500, endMeters: 600, rule: .unrestricted)
        let profile = RouteSpeedLimitProfile(intervals: [first, next, faster, end])
        #expect(profile.remainingMeters(from: 25, limit: 50) == 325)
        #expect(profile.remainingMeters(from: 200, limit: 50) == 150)
        #expect(profile.remainingMeters(from: 350, limit: 50) == nil)
        #expect(profile.remainingMeters(from: 350, limit: 80) == 150)
        #expect(profile.remainingMeters(from: 501, limit: 80) == nil)
        #expect(RouteSpeedLimitProfile(intervals: [first, next]).remainingMeters(from: 25, limit: 50) == nil)
        #expect(RouteSpeedLimitProfile(intervals: [first, faster]).remainingMeters(from: 25, limit: 50) == nil)
        let unknown = RouteSpeedInterval(startMeters: 100, endMeters: 350, rule: .unknown)
        #expect(RouteSpeedLimitProfile(intervals: [first, unknown, faster]).remainingMeters(from: 25, limit: 50) == nil)
        let competing = RouteSpeedInterval(startMeters: 100, endMeters: 350, rule: .posted(70))
        #expect(RouteSpeedLimitProfile(intervals: [first, next, competing, faster]).remainingMeters(from: 25, limit: 50) == nil)
        #expect(DrivingSpeedInstrument.remainingDistanceLabel(149.7) == "150 m")
        #expect(DrivingSpeedInstrument.remainingDistanceLabel(1_500) == "1,5 km")
        #expect(DrivingSpeedInstrument.remainingDistanceLabel(2_000) == "2 km")
        let invalidDistances: [Double?] = [nil, 0, -1, .nan, .infinity]
        for invalid in invalidDistances {
            #expect(DrivingSpeedInstrument.remainingDistanceLabel(invalid) == nil)
        }
    }

    @Test func speedLimitLookaheadRequiresAnUnambiguousDirectedPostedLimit() async throws {
        let shape = "_oydbB_sv`g@_|B?"
        func edge(_ limit: Any, modeled: Int, way: Int = 1, conditional: Bool = false) -> [String: Any] {
            var info: [String: Any] = ["shape": shape, "way_id": way, "speed_limit": limit]
            if conditional { info["conditional_speed_limits"] = ["Mo-Fr 07:00-09:00": 30] }
            return ["edge_info": info, "heading": 180, "distance": 2, "edge": [
                "forward": false, "access": ["car": true], "speeds": ["type": "tagged", "default": modeled]]]
        }
        func read(_ edges: [[String: Any]], heading: Double = 180) async throws -> [RouteSpeedWay] {
            let data = try JSONSerialization.data(withJSONObject: [["edges": edges]])
            return try await ValhallaSpeedLimitProvider.speedLimitWays(from: data, headings: [heading])
        }
        let posted = edge(50, modeled: 50)
        let ways = try await read([posted])
        let way = try #require(ways.first)
        #expect(way.forward == .posted(50) && way.backward == .unknown)
        #expect(way.coordinates == Array(Polyline6.decode(shape).reversed()))
        let opposite = try await read([posted], heading: 0)
        #expect(opposite.isEmpty)
        let parallel = try await read([posted, edge(70, modeled: 70, way: 2)])
        #expect(parallel.isEmpty)
        for unproven in [edge(0, modeled: 50), edge(50, modeled: 30), edge(50, modeled: 50, conditional: true),
                         edge("unlimited", modeled: 90)] {
            let unclear = try await read([unproven])
            #expect(unclear.first?.forward == .unknown)
        }
    }

    @Test func speedLimitBoundaryUsesTheDrivenRoadAndDistanceAlongItsCurve() throws {
        let bends = [Coordinate(latitude: 52, longitude: 21),
                     Coordinate(latitude: 52.001, longitude: 21),
                     Coordinate(latitude: 52.001, longitude: 21.002),
                     Coordinate(latitude: 52.003, longitude: 21.002)]
        let geometry = RouteProgressGeometry(coordinates: bends)
        let roads = [50, 50, 30].enumerated().map { index, limit in
            RouteSpeedWay(coordinates: [bends[index], bends[index + 1]],
                          forward: .posted(limit), backward: .unknown)
        }
        let boundary = geometry.cumulativeDistances[2]
        let profile = RouteSpeedLimitProfile(geometry: geometry, from: 0, through: geometry.length, ways: roads, signs: [])
        let remaining = try #require(profile.remainingMeters(from: 30, limit: 50))
        #expect(abs(remaining - (boundary - 30)) <= 2)
        #expect(profile.remainingMeters(from: boundary + 5, limit: 50) == nil)
        let reverse = RouteProgressGeometry(coordinates: Array(bends.reversed()))
        let opposite = RouteSpeedLimitProfile(geometry: reverse, from: 0, through: reverse.length, ways: roads, signs: [])
        #expect(opposite.remainingMeters(from: 30, limit: 50) == nil)
        // A nearby parallel road with a different limit cannot terminate the current one.
        let parallel = bends.suffix(2).map { Coordinate(latitude: $0.latitude, longitude: $0.longitude + 0.0003) }
        let neighboringWays = Array(roads.prefix(2)) + [RouteSpeedWay(coordinates: parallel, forward: .posted(30), backward: .posted(30))]
        let neighbor = RouteSpeedLimitProfile(geometry: geometry, from: 0, through: geometry.length,
                                             ways: neighboringWays, signs: [])
        #expect(neighbor.remainingMeters(from: 30, limit: 50) == nil)

        let endPosition = boundary - 25
        let coordinate = try #require(geometry.coordinate(at: endPosition))
        let endSign = RoadSafetyAlert(id: "koniec", type: .speedLimitSign, coordinate: coordinate,
            source: .openStreetMap, speedLimitKph: 50, signCode: "B-34", distanceAlongRoute: endPosition,
            signRouteContext: RoadSignRouteContext(road: [bends[1], bends[2]], forward: true, travelBearing: nil))
        let signed = RouteSpeedLimitProfile(geometry: geometry, from: 0, through: geometry.length,
                                            ways: Array(roads.prefix(2)), signs: [endSign])
        let toSign = try #require(signed.remainingMeters(from: 30, limit: 50))
        #expect(abs(toSign - (endPosition - 30)) <= 2)
        #expect(signed.remainingMeters(from: endPosition + 1, limit: 50) == nil)
    }

    private func speedLimitSession(provider: SpeedLimitGapProvider) -> NavigationSession {
        let live = NavigationSessionDependencies.live(routeEndpoint: URL(string: "https://routing.invalid")!, trafficAPIKey: nil)
        return NavigationSession(dependencies: .init(routeProvider: live.routeProvider,
            transitProvider: live.transitProvider, transitDataProvider: live.transitDataProvider,
            speedLimitProvider: provider, roadDataProvider: provider, trafficProvider: nil,
            trafficProviderFactory: live.trafficProviderFactory, voiceGuidance: live.voiceGuidance))
    }

    @Test func matchedOSMSpeedBoundaryCountsDownAndIsClearedWhenTheRoadChanges() async throws {
        let road = [52.0, 52.005, 52.009, 52.02].map { Coordinate(latitude: $0, longitude: 21) }
        let ways = [50, 50, 30].enumerated().map { index, kph in
            OSMRoadSpeedSegment(id: Int64(index + 1), coordinates: [road[index], road[index + 1]],
                                tags: ["highway": "primary", "name": "Lipowa", "maxspeed": String(kph)])
        }
        let provider = SpeedLimitGapProvider()
        provider.snapshot = RoadDataSnapshot(speedSegments: ways, alerts: [], fetchedAt: .now)
        let session = speedLimitSession(provider: provider)
        defer { session.resetRoadSafetyData() }
        let route = NavigationRoute(coordinates: road, distance: 2_224, expectedTravelTime: 160,
            maneuvers: [Maneuver(shapeIndex: 0, instruction: "Jedź prosto", type: 8, streetNames: ["Lipowa"])])
        let geometry = RouteProgressGeometry(route)
        session.state.transportMode = .car
        session.state.status = .routePreview
        session.state.route = route
        session.loadRoadData(for: route)
        func waitFor(_ condition: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            try #require(condition())
        }
        try await waitFor { session.state.roadSafetyStatus == .available }
        session.state.status = .navigating
        func refresh(at latitude: Double, ambiguous: Bool = false) throws {
            let point = Coordinate(latitude: latitude, longitude: 21)
            let location = NavigationLocation(coordinate: point, speed: 14, course: 0, accuracy: 3,
                                              timestamp: .now, courseAccuracy: 5)
            let projection = try #require(geometry.project(point))
            let match = RouteMatch(projection: projection, confidence: ambiguous ? 0.2 : 0.98)
            session.state.location = location
            session.state.routeMatch = NavigationRouteMatch(routeID: route.id, locationTimestamp: location.timestamp,
                                                            match: match, isAmbiguous: ambiguous)
            session.state.mapMatchingResult = MapMatchingResult(match: match, roadBearing: 0, roadName: "Lipowa",
                                                               ambiguous: ambiguous, candidateCount: ambiguous ? 2 : 1)
            session.refreshSpeedLimit(for: location)
        }
        try refresh(at: 52.001)
        try await waitFor { session.state.speedLimitRemainingMeters != nil }
        let initial = try #require(session.state.speedLimitRemainingMeters)
        #expect(abs(initial - road[2].distance(to: Coordinate(latitude: 52.001, longitude: 21))) < 2)
        try refresh(at: 52.002)
        let later = try #require(session.state.speedLimitRemainingMeters)
        #expect(initial - later > 100 && initial - later < 120)
        try refresh(at: 52.002, ambiguous: true)
        #expect(session.state.speedLimitRemainingMeters == nil)
        try refresh(at: 52.0095)
        #expect(session.state.speedLimitKph == 30)
        #expect(session.state.speedLimitRemainingMeters == nil)
        try refresh(at: 52.002)
        try await waitFor { session.state.speedLimitRemainingMeters != nil }
        var replacement = route
        replacement.id = UUID()
        session.state.route = replacement
        try refresh(at: 52.002)
        #expect(session.state.speedLimitRemainingMeters == nil)
    }

    @Test(arguments: SpeedLimitGapEnd.allCases)
    func speedLimitSurvivesOnlyAShortGapOnTheSameRoad(_ end: SpeedLimitGapEnd) async throws {
        let provider = SpeedLimitGapProvider()
        let session = speedLimitSession(provider: provider)
        defer { session.invalidateSpeedLimit() }
        // Two consecutive named roads running north. A change of road can occur without a turn.
        let roadChange = end == .distance ? 52.015 : 52.003
        let road = [52.0, roadChange, 52.02].map { Coordinate(latitude: $0, longitude: 21) }
        let route = NavigationRoute(coordinates: road, distance: 2_224, expectedTravelTime: 160,
            maneuvers: [Maneuver(shapeIndex: 0, instruction: "Jedź prosto", type: 8, streetNames: ["Lipowa"]),
                        Maneuver(shapeIndex: 1, instruction: "Jedź prosto", type: 8, streetNames: ["Polna"])])
        session.state.route = route
        session.state.status = .navigating
        session.state.transportMode = .car
        let start = Date()
        func refresh(offset: Double, seconds: Double, course: Double = 0, ambiguous: Bool = false,
                     offRoute: Bool = false) async throws {
            let point = Coordinate(latitude: 52 + offset, longitude: offRoute ? 21.002 : 21)
            let location = NavigationLocation(coordinate: point, speed: 12, course: course, accuracy: 4,
                timestamp: start.addingTimeInterval(seconds), courseAccuracy: 5)
            let projection = try #require(MapMatcher.project(point, onto: road))
            let match = RouteMatch(projection: projection, confidence: ambiguous ? 0.2 : 0.95)
            session.state.location = location
            session.state.routeMatch = NavigationRouteMatch(routeID: route.id, locationTimestamp: location.timestamp,
                                                            match: match, isAmbiguous: ambiguous)
            session.state.mapMatchingResult = MapMatchingResult(match: match, roadBearing: 0,
                roadName: route.maneuvers[projection.segment].streetName, ambiguous: ambiguous, candidateCount: ambiguous ? 2 : 1)
            session.state.deviationState = offRoute ? .offRoute : .onRoute
            session.refreshSpeedLimit(for: location, force: true)
            await session.speedLimitTask?.value
        }
        provider.reading = SpeedLimitReading(speedKph: 50, road: road)
        try await refresh(offset: 0.0005, seconds: 0)
        #expect(session.state.speedLimitKph == 50 && session.state.speedLimitSource == .routingProvider)
        #expect(session.state.speedLimitRemainingMeters == nil)
        provider.reading = nil
        try await refresh(offset: 0.0006, seconds: 1)
        #expect(session.state.speedLimitKph == 50 && session.state.speedLimitSource == .lastKnown)
        #expect(session.state.speedLimitRemainingMeters == nil)
        provider.fails = true
        try await refresh(offset: 0.0007, seconds: 2)
        #expect(session.state.speedLimitKph == 50 && session.state.speedLimitSource == .lastKnown)
        provider.fails = false
        switch end {
        case .newLimit:
            provider.reading = SpeedLimitReading(speedKph: 30, road: road)
            try await refresh(offset: 0.0008, seconds: 3)
            #expect(session.state.speedLimitKph == 30 && session.state.speedLimitSource == .routingProvider)
            return
        case .anotherRoad: try await refresh(offset: 0.0032, seconds: 8)
        case .reverse: try await refresh(offset: 0.0008, seconds: 3, course: 180)
        case .ambiguous: try await refresh(offset: 0.0008, seconds: 3, ambiguous: true)
        case .offRoute: try await refresh(offset: 0.0008, seconds: 3, offRoute: true)
        case .time: try await refresh(offset: 0.0008, seconds: 40)
        case .distance: try await refresh(offset: 0.007, seconds: 8)
        }
        #expect(session.state.speedLimitKph == nil && session.state.speedLimitSource == nil)
        #expect(session.state.speedLimitRemainingMeters == nil)
    }

    @Test func wrongWayTravelRequiresSustainedPreciseReverseProgress() {
        let road = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.01, longitude: 21)]
        let route = NavigationRoute(coordinates: road, distance: 1_112, expectedTravelTime: 100, maneuvers: [])
        let now = Date()
        var detector = OffRouteDetector()
        for index in 0...5 {
            let location = NavigationLocation(coordinate: road[0], speed: 8, course: 180, accuracy: 5,
                timestamp: now.addingTimeInterval(Double(index)), courseAccuracy: 10)
            let projection = RouteProjection(coordinate: road[0], distanceFromRoute: 2,
                alongRoute: 200 - Double(index * 8), segment: 0)
            #expect(detector.shouldRequestReroute(location: location, route: route,
                projection: projection, matchConfidence: 0.05) == (index == 5))
        }
        detector.reset()
        for index in 0...8 {
            let location = NavigationLocation(coordinate: road[0], speed: 8, course: 180, accuracy: 5,
                timestamp: now.addingTimeInterval(Double(index)), courseAccuracy: 60)
            let projection = RouteProjection(coordinate: road[0], distanceFromRoute: 2,
                alongRoute: 200 - Double(index * 8), segment: 0)
            let requested = detector.shouldRequestReroute(location: location, route: route,
                projection: projection, matchConfidence: 0.05)
            #expect(!requested)
        }
    }

    @Test func paceComparesTheTraversedCitySegmentAndResetsAfterRouteReplacement() {
        let road = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.1, longitude: 21)]
        var route = NavigationRoute(coordinates: road, distance: 11_120, expectedTravelTime: 600, maneuvers: [])
        route.travelSegments = [RouteTravelSegment(startDistance: 0, endDistance: 1_000, duration: 200),
                               RouteTravelSegment(startDistance: 1_000, endDistance: 11_120, duration: 400)]
        let now = Date()
        var tracker = RoadETAPaceTracker()
        var multiplier = 1.0
        for index in 0...12 {
            let location = NavigationLocation(coordinate: road[0], speed: 5, course: 0, accuracy: 5,
                timestamp: now.addingTimeInterval(Double(index * 5)))
            multiplier = tracker.observe(route: route, distance: Double(index * 25), location: location,
                                         reliable: true, isNavigating: true)
        }
        #expect(abs(multiplier - 1) < 0.001)
        route.id = UUID()
        let location = NavigationLocation(coordinate: road[0], speed: 5, course: 0, accuracy: 5,
                                          timestamp: now.addingTimeInterval(65))
        #expect(tracker.observe(route: route, distance: 0, location: location,
                               reliable: true, isNavigating: true) == 1)
    }

    @Test func trafficRankingRejectsUnequalCoverage() {
        let road = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.01, longitude: 21)]
        let first = NavigationRoute(coordinates: road, distance: 1_112, expectedTravelTime: 100, maneuvers: [])
        let second = NavigationRoute(coordinates: road, distance: 1_112, expectedTravelTime: 120, maneuvers: [])
        func snapshot(_ route: NavigationRoute, fraction: Double) -> TrafficSnapshot {
            let segment = RouteTrafficSegment(id: "flow", routeID: route.id, startDistance: 0,
                endDistance: RouteProgressGeometry(route).length * fraction, coordinates: road,
                colorHex: 0, isRoadClosure: false, currentSpeedKph: 30, measuredAt: .now)
            return TrafficSnapshot(flow: nil, incidents: [], routeFlowSegments: [segment],
                updatedAt: .now, partialError: nil, incidentDataAvailable: true)
        }
        #expect(!TrafficRouteEvaluator.hasComparableCoverage(routes: [first, second],
            traffic: [first.id: snapshot(first, fraction: 0.9), second.id: snapshot(second, fraction: 0.5)]))
        #expect(TrafficRouteEvaluator.hasComparableCoverage(routes: [first, second],
            traffic: [first.id: snapshot(first, fraction: 0.9), second.id: snapshot(second, fraction: 0.85)]))

    }

    @Test(arguments: [false, true])
    func ordinaryRecalculationPreservesClosuresAndRejectsAnIntersectingResponse(exceedsRequestBudget: Bool) async throws {
        let road = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.02, longitude: 21)]
        let blocked = NavigationRoute(coordinates: road, distance: 2_224, expectedTravelTime: 200, maneuvers: [])
        let safeRoad = [road[0], Coordinate(latitude: 52.001, longitude: 21.003),
                        Coordinate(latitude: 52.019, longitude: 21.003), road[1]]
        let safe = NavigationRoute(coordinates: safeRoad, distance: 2_600, expectedTravelTime: 240, maneuvers: [])
        // Only the tail reaches the blocked route. Truncating the local evidence would open that road.
        let closedRoad = exceedsRequestBudget
            ? (0...300).map { Coordinate(latitude: 52.012, longitude: 20.97 + Double($0) * 0.0001) }
            : [Coordinate(latitude: 52.006, longitude: 21), Coordinate(latitude: 52.012, longitude: 21)]
        let incident = TrafficIncident(id: "known", description: "Zamknięcie", coordinate: closedRoad[0],
            delaySeconds: nil, category: .roadClosed, severity: .major, geometry: closedRoad, observedAt: .now)
        let session = NavigationSession(dependencies: .live(
            routeEndpoint: URL(string: "https://routing.invalid")!, trafficAPIKey: nil))
        session.state.transportMode = .car
        session.state.routingPreferences = RoutingPreferences()
        let provider = CapturingTrafficRouteProvider(routes: [blocked, safe])
        session.routeProvider = provider
        session.knownRoadClosures[incident.id] = ConfirmedRoadClosure(incident: incident, observedAt: .now, maximumAge: 120)
        let inherited = try RoadClosureAvoidance(geometry: [Coordinate(latitude: 53, longitude: 22),
                                                           Coordinate(latitude: 53.01, longitude: 22)])
        let routes = try await RoadRoutingContext.$closurePolygons.withValue(inherited.polygons) {
            try await session.calculateRoutes(from: road[0], to: road[1], commitEVStops: false)
        }
        #expect(routes.map(\.id) == [safe.id])
        if exceedsRequestBudget {
            #expect(provider.closurePolygons.reduce(0) { $0 + $1.count } <= 100)
        } else {
            #expect(provider.closurePolygons.count == inherited.polygons.count + 1)
            #expect(provider.closurePolygons.contains(inherited.polygons[0]))
        }
        #expect(RoadRoutingContext.closurePolygons.isEmpty)
    }

    @Test func congestionCandidateIsFreshMeasuredAndKeepsMandatoryStopsAccessible() throws {
        let road = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.02, longitude: 21)]
        let route = NavigationRoute(coordinates: road, distance: 2_224, expectedTravelTime: 200, maneuvers: [])
        let slowRoad = [Coordinate(latitude: 52.006, longitude: 21), Coordinate(latitude: 52.012, longitude: 21)]
        let segment = RouteTrafficSegment(id: "slow", routeID: route.id, startDistance: 667,
            endDistance: 1_334, coordinates: slowRoad, colorHex: 0, isRoadClosure: false,
            currentSpeedKph: 3, freeFlowSpeedKph: 50, measuredAt: .now)
        let traffic = TrafficSnapshot(flow: nil, incidents: [], routeFlowSegments: [segment],
            updatedAt: .now, partialError: nil, incidentDataAvailable: true)
        let candidate = try #require(CongestionDetourCandidate.largest(on: route, after: 0,
            traffic: traffic, mandatoryCoordinates: road))
        #expect(candidate.measuredDelay > 600)
        #expect(candidate.area.intersects(route))
        #expect(ConfirmedRoadClosure.evidence(in: traffic, route: route).isEmpty)
        #expect(CongestionDetourCandidate.largest(on: route, after: 0, traffic: traffic,
            mandatoryCoordinates: [Coordinate(latitude: 52.009, longitude: 21)]) == nil)
        #expect(CongestionDetourCandidate.largest(on: route, after: 600, traffic: traffic,
            mandatoryCoordinates: []) == nil)
        #expect(CongestionDetourCandidate.largest(on: route, after: 0, traffic: traffic,
            mandatoryCoordinates: [], now: Date().addingTimeInterval(241)) == nil)
    }

    @Test func optionalCongestionPlanUsesSeparateExclusionsWithoutMutatingTheActiveRoute() async throws {
        let road = [Coordinate(latitude: 52, longitude: 21), Coordinate(latitude: 52.02, longitude: 21)]
        let current = NavigationRoute(coordinates: road, distance: 2_224, expectedTravelTime: 200, maneuvers: [])
        let detour = NavigationRoute(coordinates: [road[0], Coordinate(latitude: 52.001, longitude: 21.003),
            Coordinate(latitude: 52.019, longitude: 21.003), road[1]], distance: 2_600,
            expectedTravelTime: 240, maneuvers: [])
        let congestion = CongestionDetourCandidate(area: try RoadClosureAvoidance(geometry: [
            Coordinate(latitude: 52.006, longitude: 21), Coordinate(latitude: 52.012, longitude: 21)]), measuredDelay: 300)
        let session = NavigationSession(dependencies: .live(
            routeEndpoint: URL(string: "https://routing.invalid")!, trafficAPIKey: nil))
        session.state.transportMode = .car
        session.state.routingPreferences = RoutingPreferences()
        session.state.route = current
        let provider = CapturingTrafficRouteProvider(routes: [current, detour])
        session.routeProvider = provider
        let result = try await session.congestionDetour(from: road[0], to: road[1], through: [], avoiding: congestion)
        #expect(result?.id == detour.id)
        #expect(provider.requestCount == 1)
        #expect(provider.closurePolygons.isEmpty)
        #expect(provider.congestionPolygons == congestion.area.polygons)
        #expect(session.state.route?.id == current.id)
        #expect(session.knownRoadClosures.isEmpty)
        provider.fail = true
        do {
            _ = try await session.congestionDetour(from: road[0], to: road[1], through: [], avoiding: congestion)
            Issue.record("Failed optional route was accepted")
        } catch { }
        #expect(session.state.route?.id == current.id)
        #expect(RoadRoutingContext.congestionAvoidancePolygons.isEmpty)
    }

    @Test func lateOptimizationCannotRewriteANewTrip() async throws {
        let session = NavigationSession(dependencies: .live(
            routeEndpoint: URL(string: "https://routing.invalid")!, trafficAPIKey: nil))
        let provider = SuspendedWaypointOptimizer()
        session.routeProvider = provider
        session.state.transportMode = .car
        let origin = Destination(name: "Start", coordinate: Coordinate(latitude: 52, longitude: 21))
        let oldDestination = Destination(name: "Old", coordinate: Coordinate(latitude: 52.03, longitude: 21))
        let newDestination = Destination(name: "New", coordinate: Coordinate(latitude: 53, longitude: 22))
        let stops = [Destination(name: "A", coordinate: Coordinate(latitude: 52.01, longitude: 21)),
                     Destination(name: "B", coordinate: Coordinate(latitude: 52.02, longitude: 21))]
        session.state.routeOrigin = RoutePoint(origin, source: .search)
        session.state.destination = oldDestination
        session.state.waypoints = stops
        session.state.status = .routePreview
        let optimization = Task { await session.optimizeWaypoints() }
        await provider.waitUntilRequested()
        session.selectDestination(newDestination, applyConfiguredMode: false)
        let replacement = [stops[1], stops[0]]
        session.state.waypoints = replacement
        provider.finish([1, 0])
        await optimization.value
        #expect(session.state.destination?.id == newDestination.id)
        #expect(session.state.waypoints == replacement)
        #expect(session.state.status == .destinationPreview)
        #expect(session.state.errorMessage == nil)
    }

}

@MainActor
private final class SpeedLimitGapProvider: SpeedLimitProvider, RoadDataProvider {
    var reading: SpeedLimitReading?
    var fails = false
    var snapshot: RoadDataSnapshot?

    func limit(at coordinate: Coordinate, heading: Double?) async throws -> SpeedLimitReading? {
        if fails { throw RoutingError.network }
        return reading
    }

    func load(for route: [Coordinate]) async throws -> RoadDataSnapshot {
        guard let snapshot else { throw RoutingError.network }
        return snapshot
    }
}

@MainActor
private final class CapturingTrafficRouteProvider: AdvancedRouteProvider {
    let routes: [NavigationRoute]
    var fail = false
    var requestCount = 0
    var closurePolygons: [[[Double]]] = []
    var congestionPolygons: [[[Double]]] = []
    init(routes: [NavigationRoute]) { self.routes = routes }

    func calculateRoutes(from: Coordinate, to: Coordinate, mode: TransportMode) async throws -> [NavigationRoute] {
        requestCount += 1
        closurePolygons = RoadRoutingContext.closurePolygons
        congestionPolygons = RoadRoutingContext.congestionAvoidancePolygons
        if fail { throw RoutingError.network }
        return routes
    }

    func calculateRoutes(from: Coordinate, to: Coordinate, through: [Coordinate], mode: TransportMode,
                         preferences: RoutingPreferences, avoiding: [Coordinate]) async throws -> [NavigationRoute] {
        try await calculateRoutes(from: from, to: to, mode: mode)
    }

    func optimizedWaypointOrder(from: Coordinate, to: Coordinate, waypoints: [Destination],
                                mode: TransportMode, preferences: RoutingPreferences) async throws -> [Int] {
        Array(waypoints.indices)
    }
}


@MainActor
private final class SuspendedWaypointOptimizer: AdvancedRouteProvider {
    private var result: CheckedContinuation<[Int], Error>?
    private var requested: CheckedContinuation<Void, Never>?

    func waitUntilRequested() async {
        if result != nil { return }
        await withCheckedContinuation { requested = $0 }
    }

    func finish(_ order: [Int]) { result?.resume(returning: order); result = nil }

    func optimizedWaypointOrder(from: Coordinate, to: Coordinate, waypoints: [Destination],
                                mode: TransportMode, preferences: RoutingPreferences) async throws -> [Int] {
        try await withCheckedThrowingContinuation {
            result = $0
            requested?.resume()
            requested = nil
        }
    }

    func calculateRoutes(from: Coordinate, to: Coordinate, mode: TransportMode) async throws -> [NavigationRoute] {
        Issue.record("A stale optimization started another route request")
        throw RoutingError.invalidResponse
    }

    func calculateRoutes(from: Coordinate, to: Coordinate, through: [Coordinate], mode: TransportMode,
                         preferences: RoutingPreferences, avoiding: [Coordinate]) async throws -> [NavigationRoute] {
        try await calculateRoutes(from: from, to: to, mode: mode)
    }
}
