import Foundation

nonisolated enum SpeedLimitSource: String, Codable, Equatable, Sendable {
    case explicitSign
    case openStreetMap
    case routingProvider
    case trafficZone
    case legalDefault
    case commercialProvider
    case lastKnown

    var shortTitle: String {
        switch self {
        case .explicitSign: "Znak"
        case .openStreetMap: "OSM"
        case .routingProvider: "Dane trasy"
        case .trafficZone: "Strefa"
        case .legalDefault: "Przepisy"
        case .commercialProvider: "Dostawca map"
        case .lastKnown: "Ostatni odczyt"
        }
    }
}

nonisolated struct SpeedLimitResult: Equatable, Sendable {
    let speedKph: Int
    let source: SpeedLimitSource
    let confidence: Double
}

nonisolated enum RoadAlertType: String, Codable, Equatable, Sendable {
    case speedCamera
    case averageSpeedStart
    case averageSpeedEnd
    case redLightCamera
    case stopSign
    case giveWaySign
    case noEntrySign
    case noOvertakingSign
    case speedLimitSign
    case weightLimitSign
    case heightLimitSign
    case trafficZoneSign
    case trafficSign
    case speedLimitChange
    case variableSpeedLimit
    case accident
    case roadworks
    case roadClosed
    case congestion
    case railwayCrossing
    case schoolZone
    case dangerousCurve

    nonisolated var title: String {
        switch self {
        case .speedCamera: "Fotoradar"
        case .averageSpeedStart: "Początek odcinkowego pomiaru"
        case .averageSpeedEnd: "Koniec odcinkowego pomiaru"
        case .redLightCamera: "Rejestracja przejazdu na czerwonym świetle"
        case .stopSign: "STOP"
        case .giveWaySign: "Ustąp pierwszeństwa"
        case .noEntrySign: "Zakaz wjazdu"
        case .noOvertakingSign: "Zakaz wyprzedzania"
        case .speedLimitSign: "Ograniczenie prędkości"
        case .weightLimitSign: "Ograniczenie tonażowe"
        case .heightLimitSign: "Ograniczenie wysokości"
        case .trafficZoneSign: "Znak strefy ruchu"
        case .trafficSign: "Znak drogowy"
        case .speedLimitChange: "Zmiana limitu prędkości"
        case .variableSpeedLimit: "Zmienny limit prędkości"
        case .accident: "Wypadek"
        case .roadworks: "Roboty drogowe"
        case .roadClosed: "Droga zamknięta"
        case .congestion: "Korek"
        case .railwayCrossing: "Przejazd kolejowy"
        case .schoolZone: "Strefa szkolna"
        case .dangerousCurve: "Niebezpieczny zakręt"
        }
    }

    var symbolName: String {
        switch self {
        case .speedCamera, .redLightCamera: "camera.fill"
        case .stopSign: "hand.raised.fill"
        case .giveWaySign: "arrowtriangle.down.fill"
        case .noEntrySign: "minus.circle.fill"
        case .noOvertakingSign: "car.2.fill"
        case .speedLimitSign, .speedLimitChange, .variableSpeedLimit: "speedometer"
        case .weightLimitSign: "scalemass.fill"
        case .heightLimitSign: "arrow.up.and.down"
        case .trafficZoneSign: "building.2.fill"
        case .trafficSign: "signpost.right.fill"
        case .averageSpeedStart, .averageSpeedEnd: "speedometer"
        case .accident: "car.side.front.open.fill"
        case .roadworks: "cone.fill"
        case .roadClosed: "road.lanes.curved.left"
        case .congestion: "car.2.fill"
        case .railwayCrossing: "tram.fill"
        case .schoolZone: "figure.and.child.holdinghands"
        case .dangerousCurve: "arrow.turn.up.right"
        }
    }

    nonisolated var isEnforcement: Bool {
        switch self {
        case .speedCamera, .averageSpeedStart, .averageSpeedEnd, .redLightCamera: true
        default: false
        }
    }

    nonisolated var isTrafficSign: Bool {
        switch self {
        case .stopSign, .giveWaySign, .noEntrySign, .noOvertakingSign,
             .speedLimitSign, .weightLimitSign, .heightLimitSign,
             .trafficZoneSign, .trafficSign: true
        default: false
        }
    }

    nonisolated var isVoiceAnnounceable: Bool {
        !isTrafficSign || [.stopSign, .giveWaySign, .noEntrySign, .speedLimitSign,
                          .heightLimitSign, .weightLimitSign, .trafficZoneSign].contains(self)
    }
}

nonisolated enum RoadAlertSource: String, Codable, Equatable, Sendable {
    case openStreetMap
    case canard
    case here
    case tomtom
}

nonisolated struct RoadSafetyAlert: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var type: RoadAlertType
    var coordinate: Coordinate
    let source: RoadAlertSource
    var speedLimitKph: Int?
    var signCode: String? = nil
    var signValue: String? = nil
    var signSource: RoadSignSource? = nil
    var restrictionEndCoordinate: Coordinate? = nil
    var hasDirectionalSignTag: Bool? = nil
    var distanceAlongRoute: Double?
    var distanceFromRoute: Double?
    var enforcementApproach: Coordinate? = nil
    var enforcementExit: Coordinate? = nil
    var mapPOIID: String? = nil
    var sectionOtherEnd: Coordinate? = nil
    var signRouteContext: RoadSignRouteContext? = nil
    // A roadside device can be displaced from the actual measurement point.
    var routeAnchor: Coordinate? = nil

    nonisolated var title: String {
        if sectionOtherEnd != nil, distanceAlongRoute == nil { return "Odcinkowy pomiar prędkości" }
        if type == .heightLimitSign, let signValue {
            return "Ograniczenie wysokości: \(signValue)"
        }
        if type == .weightLimitSign, let signValue { return "Ograniczenie masy: \(signValue)" }
        if type == .speedLimitSign, signCode?.hasSuffix("B-34") == true {
            return "Koniec ograniczenia prędkości"
        }
        if type == .speedLimitSign, let speedLimitKph {
            return "Ograniczenie prędkości: \(speedLimitKph) km/h"
        }
        if type == .speedLimitChange, let speedLimitKph {
            return "Limit zmienia się na \(speedLimitKph) km/h"
        }
        if type == .trafficSign, let signCode {
            if OSMWeightRestriction.isTruckSign(signCode) {
                return "Zakaz wjazdu samochodów ciężarowych" + (signValue.map { " powyżej \($0) DMC" } ?? "")
            }
            return PolishRoadSign.name(for: signCode) ?? "Znak drogowy"
        }
        if type == .trafficZoneSign, let signCode {
            let code = signCode.split(separator: ",").last
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .flatMap { value in value.split(separator: ":").last.map { String($0) } }
            switch code {
            case "D-40": return "Strefa zamieszkania"
            case "D-41": return "Koniec strefy zamieszkania"
            case "D-42": return "Początek obszaru zabudowanego"
            case "D-43": return "Koniec obszaru zabudowanego"
            case "B-43": return "Strefa ograniczonej prędkości\(speedLimitKph.map { ": \($0) km/h" } ?? "")"
            case "B-44": return "Koniec strefy ograniczonej prędkości\(speedLimitKph.map { ": \($0) km/h" } ?? "")"
            default: break
            }
        }
        return type.title
    }

    @MainActor func distanceText(from routeDistance: Double) -> String {
        PolishRegionalFormat.distance(max(0, (distanceAlongRoute ?? routeDistance) - routeDistance))
    }

    @MainActor func mapSubtitle(from routeDistance: Double) -> String {
        let sign = signCode.flatMap(PolishRoadSign.displayCodes).map { "\($0) · " } ?? ""
        let attribution = source == .canard ? CANARDRoadDataProvider.attribution : "© OpenStreetMap contributors"
        if type == .heightLimitSign {
            let detail = OSMHeightRestriction(value: signValue,
                                             source: signSource ?? .explicitTrafficSign).subtitle
            return "\(distanceText(from: routeDistance)) · B-16 · \(detail)"
        }
        if type == .weightLimitSign || (type == .trafficSign && OSMWeightRestriction.isTruckSign(signCode)) {
            let restriction = OSMWeightRestriction(kind: type == .weightLimitSign ? .actualMass : .trucks,
                                                   value: signValue, source: signSource ?? .explicitTrafficSign)
            return "\(distanceText(from: routeDistance)) · \(restriction.subtitle)"
        }
        return "\(distanceText(from: routeDistance)) · \(sign)\(attribution)"
    }
}

enum RoadSafetyStatus: Equatable {
    case idle
    case loading
    case available
    case partial(String)
    case unavailable(String)
}

nonisolated struct RoadSignRouteContext: Codable, Equatable, Sendable {
    let road: [Coordinate]
    let forward: Bool?
    let travelBearing: Double?
    var roadID: Int64? = nil

    func applies(to route: [Coordinate], at sign: Coordinate) -> Bool {
        let geometry = RouteProgressGeometry(coordinates: route)
        guard let position = geometry.project(sign), position.distanceFromRoute <= 20,
              let roadPosition = MapMatcher.project(sign, onto: road),
              road.indices.contains(roadPosition.segment + 1),
              route.indices.contains(position.segment + 1) else { return false }
        let routeA = route[position.segment], routeB = route[position.segment + 1]
        let a = road[roadPosition.segment], b = road[roadPosition.segment + 1]
        guard RoadGeometryAlignment.isAligned(a, b, routeA, routeB),
              let routeOnRoad = MapMatcher.project(position.coordinate, onto: road),
              routeOnRoad.distanceFromRoute <= 8 else { return false }
        if let forward {
            guard RoadGeometryAlignment.isAligned(forward ? a : b, forward ? b : a,
                                                   routeA, routeB, directed: true) else { return false }
        }
        if let travelBearing {
            let radians = travelBearing * .pi / 180
            let end = Coordinate(latitude: sign.latitude + cos(radians) * 0.0001,
                                 longitude: sign.longitude + sin(radians) * 0.0001 / cos(sign.latitude * .pi / 180))
            guard RoadGeometryAlignment.isAligned(sign, end, routeA, routeB, directed: true) else { return false }
        }
        // A branch crossing the route must not borrow a sign from that branch.
        for offset in [-12.0, 12.0] {
            guard let point = geometry.coordinate(at: max(0, min(geometry.length, position.alongRoute + offset))),
                  let match = MapMatcher.project(point, onto: road), match.distanceFromRoute <= 8 else { return false }
        }
        return true
    }
}

nonisolated enum PolishRoadSign {
    static func codes(_ raw: String) -> [String] {
        raw.uppercased().split(whereSeparator: { $0 == ";" || $0 == "," }).map {
            String($0.split(separator: ":").last ?? $0).split(separator: "[").first
                .map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        }
    }

    private static let names: [String: String] = [
        "A-1": "Niebezpieczny zakręt w prawo", "A-2": "Niebezpieczny zakręt w lewo",
        "A-3": "Niebezpieczne zakręty, pierwszy w prawo", "A-4": "Niebezpieczne zakręty, pierwszy w lewo",
        "A-5": "Skrzyżowanie dróg", "A-6A": "Skrzyżowanie z drogą podporządkowaną",
        "A-6B": "Skrzyżowanie z drogą podporządkowaną z prawej",
        "A-6C": "Skrzyżowanie z drogą podporządkowaną z lewej",
        "A-7": "Ustąp pierwszeństwa", "A-8": "Skrzyżowanie o ruchu okrężnym", "A-9": "Przejazd kolejowy z zaporami",
        "A-10": "Przejazd kolejowy bez zapór", "A-11": "Nierówna droga",
        "A-11A": "Próg zwalniający", "A-12A": "Zwężenie jezdni",
        "A-12B": "Zwężenie jezdni z prawej", "A-12C": "Zwężenie jezdni z lewej", "A-13": "Ruchomy most",
        "A-14": "Roboty na drodze", "A-15": "Śliska jezdnia", "A-16": "Przejście dla pieszych",
        "A-17": "Dzieci", "A-18A": "Zwierzęta gospodarskie", "A-18B": "Zwierzęta dzikie",
        "A-19": "Boczny wiatr", "A-20": "Odcinek jezdni o ruchu dwukierunkowym", "A-21": "Tramwaj",
        "A-22": "Niebezpieczny zjazd", "A-23": "Stromy podjazd", "A-24": "Rowerzyści",
        "A-25": "Spadające odłamki skalne", "A-26": "Lotnisko", "A-27": "Nabrzeże lub brzeg rzeki",
        "A-28": "Sypki żwir", "A-29": "Sygnalizacja świetlna", "A-30": "Inne niebezpieczeństwo",
        "A-31": "Niebezpieczne pobocze", "A-32": "Oszronienie jezdni", "A-33": "Zator drogowy",
        "A-34": "Wypadek drogowy",
        "B-1": "Zakaz ruchu w obu kierunkach", "B-2": "Zakaz wjazdu",
        "B-3": "Zakaz wjazdu pojazdów silnikowych", "B-5": "Zakaz wjazdu samochodów ciężarowych",
        "B-16": "Ograniczenie wysokości", "B-18": "Ograniczenie masy",
        "B-20": "STOP", "B-21": "Zakaz skrętu w lewo", "B-22": "Zakaz skrętu w prawo",
        "B-23": "Zakaz zawracania", "B-25": "Zakaz wyprzedzania",
        "B-27": "Koniec zakazu wyprzedzania", "B-33": "Ograniczenie prędkości",
        "B-34": "Koniec ograniczenia prędkości", "B-35": "Zakaz postoju",
        "B-36": "Zakaz zatrzymywania się", "B-42": "Koniec zakazów",
        "B-43": "Strefa ograniczonej prędkości", "B-44": "Koniec strefy ograniczonej prędkości",
        "C-1": "Nakaz jazdy w prawo", "C-2": "Nakaz jazdy w prawo", "C-3": "Nakaz jazdy w lewo",
        "C-4": "Nakaz jazdy w lewo", "C-5": "Nakaz jazdy prosto",
        "C-9": "Nakaz jazdy z prawej strony znaku", "C-10": "Nakaz jazdy z lewej strony znaku",
        "C-12": "Ruch okrężny", "C-13": "Droga dla rowerów", "C-16": "Droga dla pieszych", "D-1": "Droga z pierwszeństwem",
        "D-2": "Koniec drogi z pierwszeństwem", "D-3": "Droga jednokierunkowa",
        "D-4A": "Droga bez przejazdu", "D-15": "Przystanek autobusowy", "D-17": "Przystanek tramwajowy",
        "D-6": "Przejście dla pieszych", "D-7": "Droga ekspresowa", "D-9": "Autostrada",
        "D-18": "Parking", "D-40": "Strefa zamieszkania", "D-41": "Koniec strefy zamieszkania",
        "D-42": "Obszar zabudowany", "D-43": "Koniec obszaru zabudowanego",
        "D-51": "Kontrola prędkości", "D-51A": "Początek odcinkowego pomiaru prędkości",
        "D-51B": "Koniec odcinkowego pomiaru prędkości"
    ]

    /// Kody czytelne dla kierowcy, bez kraju, parametrów i technicznych pól OSM.
    static func displayCodes(_ raw: String) -> String? {
        let known = codes(raw).filter { $0.range(of: "^[A-Z]{1,2}-[0-9]+[A-Z]?$", options: .regularExpression) != nil }
        guard !known.isEmpty else { return nil }
        return known.map { code in
            code.last?.isLetter == true ? String(code.dropLast()) + code.suffix(1).lowercased() : code
        }.joined(separator: ", ")
    }

    static func name(for raw: String) -> String? {
        let resolved = codes(raw).compactMap { names[$0] }
        return resolved.isEmpty ? nil : resolved.joined(separator: " · ")
    }

    static func isNavigationRelevant(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let relevant: Set<String> = ["B-1", "B-3", "B-5", "B-21", "B-22", "B-23", "B-27", "B-42",
                                     "C-12", "D-7", "D-9", "D-51"]
        return codes(raw).contains { relevant.contains($0) }
    }
}

nonisolated struct OSMRoadSpeedSegment: Codable, Equatable, Sendable {
    let id: Int64
    let coordinates: [Coordinate]
    let tags: [String: String]
}

nonisolated struct RoadDataSnapshot: Codable, Sendable {
    let speedSegments: [OSMRoadSpeedSegment]
    let alerts: [RoadSafetyAlert]
    let fetchedAt: Date
    var unavailableSources: [String]? = nil
    // Keep roads without a speed tag too: they can separate a service road from an expressway.
    var roadSegments: [OSMRoadSpeedSegment]? = nil

    func speedLimit(at location: NavigationLocation, onWay wayID: Int64? = nil, date: Date = .now,
                    timeZone: TimeZone = .autoupdatingCurrent) -> SpeedLimitResult? {
        guard let selected = matchedSpeedSegment(at: location, onWay: wayID),
              let speed = ConditionalSpeedLimitResolver.speedLimit(tags: selected.segment.tags,
                                                                   heading: location.course,
                                                                   segment: selected.segment,
                                                                   projection: selected.projection,
                                                                   date: date,
                                                                   timeZone: timeZone) else { return nil }
        let source: SpeedLimitSource
        if selected.segment.tags["source:maxspeed"] == "sign"
            || selected.segment.tags["maxspeed:type"] == "sign" {
            source = .explicitSign
        } else if ["maxspeed", "maxspeed:forward", "maxspeed:backward"]
            .compactMap({ selected.segment.tags[$0] })
            .contains(where: { SpeedLimitParser.parse($0) != nil })
            || ["maxspeed:conditional", "maxspeed:forward:conditional", "maxspeed:backward:conditional"]
                .contains(where: { selected.segment.tags[$0] != nil }) {
            source = .openStreetMap
        } else if selected.segment.tags["zone:traffic"] != nil {
            source = .trafficZone
        } else if SpeedLimitParser.hasPolishLegalDefault(selected.segment.tags) {
            source = .legalDefault
        } else {
            source = .openStreetMap
        }
        let confidence: Double
        switch source {
        case .explicitSign: confidence = 0.96
        case .legalDefault, .trafficZone: confidence = 0.74
        default: confidence = 0.84
        }
        return SpeedLimitResult(speedKph: speed, source: source, confidence: confidence)
    }

    func shouldSuppressRoutingFallback(at location: NavigationLocation, onWay wayID: Int64? = nil,
                                       date: Date = .now,
                                       timeZone: TimeZone = .autoupdatingCurrent) -> Bool {
        guard let selected = matchedSpeedSegment(at: location, onWay: wayID) else { return false }
        let tags = selected.segment.tags
        guard let forward = ConditionalSpeedLimitResolver.isForward(heading: location.course,
                                                                    segment: selected.segment,
                                                                    projection: selected.projection) else {
            return ConditionalSpeedLimitResolver.hasDirectionalRules(tags)
        }
        let directionalLimitKey = forward ? "maxspeed:forward" : "maxspeed:backward"
        let directionalConditionalKey = forward ? "maxspeed:forward:conditional" : "maxspeed:backward:conditional"
        let baseLimit = tags[directionalLimitKey] ?? tags["maxspeed"]
        let conditionalLimit = tags[directionalConditionalKey] ?? tags["maxspeed:conditional"]
        if conditionalLimit != nil {
            return ConditionalSpeedLimitResolver.speedLimit(tags: tags, heading: location.course,
                                                            segment: selected.segment,
                                                            projection: selected.projection,
                                                            date: date, timeZone: timeZone) == nil
        }
        return ["none", "signals", "walk"].contains(baseLimit?.lowercased() ?? "")
    }

    /// Radius of the data kept after a route change; new sections arrive long before it ends.
    static let retainedRadius = 6_000.0

    /// The same roads, whose index is already built, with only the alerts around the car.
    func keepingAlerts(near point: Coordinate) -> RoadDataSnapshot {
        RoadDataSnapshot(speedSegments: speedSegments,
                         alerts: alerts.filter { $0.coordinate.distance(to: point) <= Self.retainedRadius },
                         fetchedAt: fetchedAt, unavailableSources: unavailableSources, roadSegments: roadSegments)
    }

    /// The part worth adding to the data of the next route. Without a point, all of it.
    @concurrent func retained(near point: Coordinate?) async -> RoadDataSnapshot {
        guard let point else { return self }
        func nearby(_ roads: [OSMRoadSpeedSegment]) -> [OSMRoadSpeedSegment] {
            let latitude = Self.retainedRadius / 111_195
            let longitude = latitude / max(0.1, cos(point.latitude * .pi / 180))
            return roads.filter { road in
                road.coordinates.contains {
                    abs($0.latitude - point.latitude) <= latitude && abs($0.longitude - point.longitude) <= longitude
                }
            }
        }
        return RoadDataSnapshot(speedSegments: nearby(speedSegments), alerts: keepingAlerts(near: point).alerts,
                                fetchedAt: fetchedAt, unavailableSources: unavailableSources,
                                roadSegments: roadSegments.map(nearby))
    }

    /// New data wins; the known data only fills the places that have not been downloaded yet.
    @concurrent func completed(with known: RoadDataSnapshot?) async -> RoadDataSnapshot {
        guard let known else { return self }
        func joined(_ new: [OSMRoadSpeedSegment], _ old: [OSMRoadSpeedSegment]) -> [OSMRoadSpeedSegment] {
            let ids = Set(new.map(\.id))
            return new + old.filter { !ids.contains($0.id) }
        }
        let ids = Set(alerts.map(\.id))
        let missing = known.alerts.filter { !ids.contains($0.id) }
        return RoadDataSnapshot(
            speedSegments: joined(speedSegments, known.speedSegments),
            alerts: CombinedRoadDataProvider.merge(alerts, missing),
            fetchedAt: min(fetchedAt, known.fetchedAt), unavailableSources: unavailableSources,
            roadSegments: joined(roadSegments ?? speedSegments, known.roadSegments ?? known.speedSegments))
    }

    func matchedAlerts(on route: [Coordinate]) -> [RoadSafetyAlert] {
        guard route.count > 1 else { return [] }
        // The same measurement as driving progress. The flat approximation differs by
        // about 0.5%, which moved signs by hundreds of metres on a long route.
        let geometry = RouteProgressGeometry(coordinates: route)
        var unique: [String: RoadSafetyAlert] = [:]
        for original in alerts {
            var alert = original
            let roads = roadSegments ?? speedSegments
            if alert.type.isEnforcement || alert.type == .railwayCrossing {
                let anchor = alert.routeAnchor ?? alert.coordinate
                let context = alert.signRouteContext ?? RoadAlertRoadResolver.context(
                    at: anchor, roads: roads, requireDirection: alert.type.isEnforcement)
                guard let context, let onRoad = MapMatcher.project(anchor, onto: context.road),
                      onRoad.distanceFromRoute <= 25,
                      context.applies(to: route, at: onRoad.coordinate),
                      RoadAlertRoadResolver.belongsToRoute(context, at: onRoad.coordinate, route: route, roads: roads)
                else { continue }
                alert.signRouteContext = context
                alert.routeAnchor = onRoad.coordinate
            }
            if alert.type.isTrafficSign || alert.id.hasPrefix("osm-sign-") {
                guard alert.type != .trafficSign || PolishRoadSign.isNavigationRelevant(alert.signCode),
                      let context = alert.signRouteContext,
                      context.applies(to: route, at: alert.coordinate),
                      RoadAlertRoadResolver.belongsToRoute(context, at: alert.coordinate,
                                                          route: route, roads: roads) else { continue }
            }
            // OSM way direction is unrelated to the user's travel direction.
            if let end = alert.restrictionEndCoordinate,
               let startProjection = geometry.nearestProjection(to: alert.coordinate),
               let endProjection = geometry.nearestProjection(to: end),
               endProjection.distanceFromRoute <= 45,
               endProjection.alongRoute < startProjection.alongRoute {
                alert.coordinate = end
            }
            guard let projection = geometry.nearestProjection(to: alert.routeAnchor ?? alert.coordinate),
                  projection.distanceFromRoute <= (alert.type.isTrafficSign ? 45 : 60) else { continue }
            if let approach = alert.enforcementApproach, let exit = alert.enforcementExit {
                guard let from = geometry.nearestProjection(to: approach),
                      let to = geometry.nearestProjection(to: exit),
                      to.alongRoute > from.alongRoute + 3 else { continue }
                if alert.type == .averageSpeedStart || alert.type == .averageSpeedEnd {
                    // A trip may begin inside a measured section; retain its upcoming end.
                    let fullSection = from.distanceFromRoute <= 8 && to.distanceFromRoute <= 8
                    let partialSection = alert.type == .averageSpeedEnd && to.distanceFromRoute <= 8
                        && alert.signRouteContext.flatMap { context in
                            RoadAlertRoadResolver.sectionType(at: alert.coordinate, otherEnd: approach,
                                                               context: context)
                        } == .averageSpeedEnd
                    guard fullSection || partialSection else { continue }
                } else {
                    guard from.distanceFromRoute <= 8, to.distanceFromRoute <= 8 else { continue }
                }
            }
            var matched = alert
            if let otherEnd = alert.sectionOtherEnd,
               let other = geometry.nearestProjection(to: otherEnd) {
                guard let otherContext = RoadAlertRoadResolver.context(at: otherEnd, roads: roads,
                                                                       requireDirection: true) else { continue }
                if other.distanceFromRoute <= 8, otherContext.applies(to: route, at: otherEnd),
                   RoadAlertRoadResolver.belongsToRoute(otherContext, at: otherEnd, route: route, roads: roads),
                   abs(other.alongRoute - projection.alongRoute) > 3 {
                    matched.type = projection.alongRoute < other.alongRoute ? .averageSpeedStart : .averageSpeedEnd
                } else {
                    guard let context = alert.signRouteContext,
                          context.roadID == otherContext.roadID,
                          RoadAlertRoadResolver.sectionType(at: alert.coordinate, otherEnd: otherEnd,
                                                             context: context) == .averageSpeedEnd else { continue }
                    matched.type = .averageSpeedEnd
                }
            }
            matched.distanceAlongRoute = projection.alongRoute
            matched.distanceFromRoute = projection.distanceFromRoute
            unique[matched.id] = matched
        }
        let sorted = unique.values.sorted {
            let leftInferred = $0.signSource == .inferredFromRoadRestriction
            let rightInferred = $1.signSource == .inferredFromRoadRestriction
            if leftInferred != rightInferred { return !leftInferred }
            return Self.isEarlier($0, $1)
        }
        var compacted: [RoadSafetyAlert] = []
        // Duplicates lie at most 20 m apart, so only neighbouring cells of about 200 m are compared.
        var compactedByCell: [[Int]: [Int]] = [:]
        for alert in sorted {
            let row = Int((alert.coordinate.latitude / 0.002).rounded(.down))
            let column = Int((alert.coordinate.longitude / 0.002).rounded(.down))
            let isDuplicate = (row - 1...row + 1).contains { row in
                (column - 1...column + 1).contains { column in
                    (compactedByCell[[row, column]] ?? []).contains {
                        let other = compacted[$0]
                        return other.type == alert.type && other.coordinate.distance(to: alert.coordinate) < 20
                            && (![RoadAlertType.heightLimitSign, .weightLimitSign, .trafficSign].contains(alert.type)
                                || (other.signValue == alert.signValue && other.signCode == alert.signCode))
                    }
                }
            }
            if isDuplicate { continue }
            compactedByCell[[row, column], default: []].append(compacted.count)
            compacted.append(alert)
        }
        return compacted.sorted(by: Self.isEarlier)
    }

    /// Two signs often share one post. Without the identifier their order was random, so each
    /// new part of the data could keep a different one and replace its marker.
    private static func isEarlier(_ first: RoadSafetyAlert, _ second: RoadSafetyAlert) -> Bool {
        let left = first.distanceAlongRoute ?? .infinity, right = second.distanceAlongRoute ?? .infinity
        return left == right ? first.id < second.id : left < right
    }

    /// The same result away from the main actor, together with the road indexes
    /// that the next GPS updates will use.
    @concurrent func matchedAlertsInBackground(on route: [Coordinate]) async -> [RoadSafetyAlert] {
        RoadSegmentIndex.prepare(roadSegments ?? speedSegments)
        RoadSegmentIndex.prepare(speedSegments)
        return matchedAlerts(on: route)
    }

    private static func headingPenalty(_ heading: Double, segment: OSMRoadSpeedSegment,
                                       projection: RouteProjection, oneWay: Bool) -> Double {
        guard heading >= 0, heading <= 360,
              segment.coordinates.indices.contains(projection.segment + 1) else { return 0 }
        let start = segment.coordinates[projection.segment]
        let end = segment.coordinates[projection.segment + 1]
        let dx = (end.longitude - start.longitude) * cos(start.latitude * .pi / 180)
        let dy = end.latitude - start.latitude
        let bearing = (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        let difference = abs(heading - bearing)
        let directed = min(difference, 360 - difference)
        let hasDirectionalRules = segment.tags["maxspeed:forward"] != nil
            || segment.tags["maxspeed:backward"] != nil
            || segment.tags["maxspeed:forward:conditional"] != nil
            || segment.tags["maxspeed:backward:conditional"] != nil
        let usable = oneWay || hasDirectionalRules ? directed : min(directed, 180 - directed)
        return min(150, usable * (oneWay ? 1.1 : 0.35))
    }

    private func matchedSpeedSegment(at location: NavigationLocation, onWay wayID: Int64?)
        -> (segment: OSMRoadSpeedSegment, projection: RouteProjection)? {
        let tolerance = max(12, min(35, location.accuracy))
        let nearby = RoadSegmentIndex.roads(speedSegments, near: location.coordinate, within: tolerance)
        let candidates = nearby.compactMap { segment -> (OSMRoadSpeedSegment, RouteProjection, Double)? in
            guard wayID == nil || segment.id == wayID, segment.coordinates.count > 1,
                  let projection = MapMatcher.project(location.coordinate, onto: segment.coordinates),
                  projection.distanceFromRoute <= tolerance else { return nil }
            let headingPenalty = Self.headingPenalty(location.course, segment: segment, projection: projection,
                                                     oneWay: segment.tags["oneway"] == "yes")
            return (segment, projection, projection.distanceFromRoute + headingPenalty)
        }
        guard let selected = candidates.min(by: { $0.2 < $1.2 }) else { return nil }
        return (selected.0, selected.1)
    }
}

protocol RoadDataProvider: Sendable {
    func load(for route: [Coordinate]) async throws -> RoadDataSnapshot
    /// Delivers the road ahead of `position` first; `onPartial` gets everything loaded so far.
    func load(for route: [Coordinate], from position: Double,
              onPartial: @escaping @Sendable (RoadDataSnapshot) async -> Void) async throws -> RoadDataSnapshot
    func loadSpeedLimits(near coordinate: Coordinate) async throws -> RoadDataSnapshot?
    func loadSpeedLimits(near coordinate: Coordinate, along corridor: [Coordinate]) async throws -> RoadDataSnapshot?
}

extension RoadDataProvider {
    func load(for route: [Coordinate], from position: Double,
              onPartial: @escaping @Sendable (RoadDataSnapshot) async -> Void) async throws -> RoadDataSnapshot {
        try await load(for: route)
    }
    func loadSpeedLimits(near coordinate: Coordinate) async throws -> RoadDataSnapshot? { nil }
    func loadSpeedLimits(near coordinate: Coordinate, along corridor: [Coordinate]) async throws -> RoadDataSnapshot? {
        try await loadSpeedLimits(near: coordinate)
    }
}

struct OpenStreetMapRoadDataProvider: RoadDataProvider {
    private let endpoint: URL

    init(endpoint: URL? = nil) {
        self.endpoint = endpoint ?? MapRoadPOIEndpoint.url
    }

    func loadSpeedLimits(near coordinate: Coordinate) async throws -> RoadDataSnapshot? {
        try await loadSpeedLimits(near: coordinate, along: [])
    }

    func loadSpeedLimits(near coordinate: Coordinate, along corridor: [Coordinate]) async throws -> RoadDataSnapshot? {
        let center = String(format: "%.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"),
                            arguments: [coordinate.latitude, coordinate.longitude])
        let cacheKey = "speed-corridor-v1-" + Self.cacheKey([coordinate] + corridor)
        let cached = await RoadDataLocalCache.shared.snapshot(for: cacheKey)
        if let cached, Date().timeIntervalSince(cached.fetchedAt) < 300 { return cached }
        // The last corridor remains useful offline even when GPS or speed changes
        // the exact request key. Its roads still have to match the current fix.
        let latestCache = await RoadDataLocalCache.shared.snapshot(for: "speed-limits-latest-v1")
        let offlineCache = cached ?? latestCache
        let corridorCenters = Self.sampled(corridor, maxStep: 150).map {
            String(format: "%.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"),
                   arguments: [$0.latitude, $0.longitude])
        }.joined(separator: ",")
        let speedTags = "[highway][~\"^(maxspeed(:.*)?|source:maxspeed|maxspeed:type|zone:traffic)$\"~\".\"]"
        let corridorQuery = corridorCenters.isEmpty ? "" : "way(around:120,\(corridorCenters))\(speedTags);"
        // Query the road ahead in a narrow corridor, with a smaller local area
        // to cover departures from the planned route. Do not wait for alerts.
        let query = """
        [out:json][timeout:8];
        (
          way(around:\(corridor.isEmpty ? 1500 : 350),\(center))\(speedTags);
          \(corridorQuery)
        );
        out tags geom;
        """
        var lastError: Error = RoadDataError.unavailable
        for candidate in [endpoint] + MapRoadPOIEndpoint.urls.filter({ $0 != endpoint }) {
            do {
                let decoded = try await Self.download(query: query, endpoint: candidate, priority: true)
                let snapshot = await Self.speedLimitSnapshot(from: decoded)
                await RoadDataLocalCache.shared.store(snapshot, for: cacheKey)
                await RoadDataLocalCache.shared.store(snapshot, for: "speed-limits-latest-v1")
                return snapshot
            } catch {
                try Task.checkCancellation()
                lastError = error
            }
        }
        if let offlineCache { return offlineCache }
        throw lastError
    }

    func load(for route: [Coordinate]) async throws -> RoadDataSnapshot {
        try await load(for: route, from: 0) { _ in }
    }

    func load(for route: [Coordinate], from position: Double,
              onPartial: @escaping @Sendable (RoadDataSnapshot) async -> Void) async throws -> RoadDataSnapshot {
        guard route.count > 1 else { throw RoadDataError.invalidRoute }
        let endpoint = endpoint
        return try await RoadDataSections.load(for: route, from: position, cached: { section in
            await RoadDataLocalCache.shared.snapshot(for: Self.sectionCacheKey(section.coordinates))
        }, download: { section in
            // The transport itself falls back to the second server.
            let response = try await Self.download(query: Self.query(route: section.coordinates), endpoint: endpoint)
            let snapshot = await Self.roadSnapshot(from: response)
            await RoadDataLocalCache.shared.store(snapshot, for: Self.sectionCacheKey(section.coordinates))
            return snapshot
        }, onPartial: onPartial)
    }

    private static func download(query: String, endpoint: URL, priority: Bool = false) async throws -> OverpassResponse {
        var components = URLComponents()
        components.queryItems = [URLQueryItem(name: "data", value: query)]
        var request = URLRequest(url: endpoint, timeoutInterval: priority ? 12 : 30)
        if priority { request.networkServiceType = .responsiveData }
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("NaviAstra/1.0 (OpenStreetMap road-safety data)", forHTTPHeaderField: "User-Agent")
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        do {
            try Task.checkCancellation()
            let (data, response) = try await OSMRequestTransport.shared.data(for: request, priority: priority)
            guard let http = response as? HTTPURLResponse else { throw RoadDataError.invalidResponse }
            guard (200...299).contains(http.statusCode) else { throw RoadDataError.server(http.statusCode) }
            let decoded: OverpassResponse
            do { decoded = try await Self.decode(data) }
            catch { throw RoadDataError.invalidResponse }
            guard decoded.remark == nil else { throw RoadDataError.unavailable }
            try Task.checkCancellation()
            return decoded
        } catch {
            try Task.checkCancellation()
            throw error
        }
    }

    // A corridor of a long route has thousands of roads and signs. Decoding and
    // matching them must not run on the main actor, where they stop the map.
    @concurrent private static func decode(_ data: Data) async throws -> OverpassResponse {
        try JSONDecoder().decode(OverpassResponse.self, from: data)
    }

    @concurrent private static func speedLimitSnapshot(from response: OverpassResponse) async -> RoadDataSnapshot {
        let segments = speedSegments(from: response.elements)
        RoadSegmentIndex.prepare(segments)
        return RoadDataSnapshot(speedSegments: segments, alerts: [], fetchedAt: .now)
    }

    @concurrent private static func roadSnapshot(from response: OverpassResponse) async -> RoadDataSnapshot {
        let roads = roadSegments(from: response.elements)
        return RoadDataSnapshot(speedSegments: speedSegments(from: response.elements),
                                alerts: alerts(from: response.elements, roads: roads), fetchedAt: .now,
                                roadSegments: roads)
    }

    private static func cacheKey(_ route: [Coordinate]) -> String {
        "road-safety-v7-" + hash(sampled(route, maxStep: 800))
    }

    nonisolated private static func sectionCacheKey(_ section: [Coordinate]) -> String {
        "road-section-v1-" + hash(section)
    }

    nonisolated private static func hash(_ coordinates: [Coordinate]) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for coordinate in coordinates {
            for value in [coordinate.latitude, coordinate.longitude] {
                let quantized = Int64((value * 100_000).rounded())
                for byte in withUnsafeBytes(of: quantized.littleEndian, Array.init) {
                    hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
                }
            }
        }
        return String(format: "%016llx", hash)
    }

    nonisolated private static func query(route: [Coordinate]) -> String {
        // Overpass measures `around` from the line joining these points.
        let centers = RoadDataSections.simplified(route).map {
            String(format: "%.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"), arguments: [$0.latitude, $0.longitude])
        }.joined(separator: ",")
        let roads = "way(around:120,\(centers))[highway~\"^(motorway|motorway_link|trunk|trunk_link|primary|primary_link|secondary|secondary_link|tertiary|tertiary_link|unclassified|residential|living_street|service|track|road)$\"]"
        return """
        [out:json][timeout:25];
        (
          \(roads);
          node(around:120,\(centers))[maxweight];
          node(around:120,\(centers))["maxweightrating:hgv"];
          node(around:120,\(centers))[hgv="no"];
          node(around:120,\(centers))[maxheight];
          node(around:120,\(centers))[highway=\"speed_camera\"];
          node(around:120,\(centers))[enforcement=\"traffic_signals\"];
          node(around:120,\(centers))[\"camera:type\"=\"red_light\"];
          node(around:120,\(centers))[traffic_sign];
          node(around:120,\(centers))[\"traffic_sign:forward\"];
          node(around:120,\(centers))[\"traffic_sign:backward\"];
          node(around:120,\(centers))[\"traffic_sign:maxspeed\"];
          node(around:120,\(centers))[\"traffic_sign:maxweight\"];
          node(around:120,\(centers))[\"traffic_sign:maxheight\"];
          node(around:120,\(centers))[highway~\"^(stop|give_way)$\"];
          node(around:120,\(centers))[railway=\"level_crossing\"];
          relation(around:120,\(centers))[type=\"enforcement\"][enforcement~\"^(maxspeed|average_speed|traffic_signals)$\"];
        );
        out geom;
        """
    }

    private static func sampled(_ route: [Coordinate], maxStep: Double) -> [Coordinate] {
        guard let first = route.first else { return [] }
        var result = [first]
        for index in route.indices.dropFirst() {
            let start = route[index - 1]
            let end = route[index]
            let length = start.distance(to: end)
            let pieces = max(1, Int(ceil(length / maxStep)))
            for piece in 1...pieces {
                let fraction = Double(piece) / Double(pieces)
                result.append(Coordinate(latitude: start.latitude + (end.latitude - start.latitude) * fraction,
                                         longitude: start.longitude + (end.longitude - start.longitude) * fraction))
            }
        }
        let cap = 750
        guard result.count > cap else { return result }
        return (0..<cap).map { index in
            result[index * (result.count - 1) / (cap - 1)]
        }
    }

    nonisolated private static func speedSegments(from elements: [OverpassElement]) -> [OSMRoadSpeedSegment] {
        var unique: [Int64: OSMRoadSpeedSegment] = [:]
        for element in elements where element.type == "way" {
            guard let tags = element.tags,
                  ["maxspeed", "maxspeed:forward", "maxspeed:backward", "maxspeed:conditional",
                   "maxspeed:forward:conditional", "maxspeed:backward:conditional"]
                    .contains(where: { tags[$0] != nil })
                    || SpeedLimitParser.hasPolishLegalDefault(tags),
                  let points = element.geometry, points.count > 1 else { continue }
            unique[element.id] = OSMRoadSpeedSegment(
                id: element.id,
                coordinates: points.map { Coordinate(latitude: $0.lat, longitude: $0.lon) },
                tags: tags)
        }
        return Array(unique.values)
    }

    nonisolated private static func roadSegments(from elements: [OverpassElement]) -> [OSMRoadSpeedSegment] {
        elements.compactMap { element in
            guard element.type == "way", let tags = element.tags, tags["highway"] != nil,
                  let geometry = element.geometry, geometry.count > 1 else { return nil }
            return OSMRoadSpeedSegment(id: element.id, coordinates: geometry.map(\.coordinate), tags: tags)
        }
    }

    nonisolated private static func alerts(from elements: [OverpassElement],
                                           roads: [OSMRoadSpeedSegment]) -> [RoadSafetyAlert] {
        var unique: [String: RoadSafetyAlert] = [:]
        let ways = elements.filter { $0.type == "way" && $0.tags?["highway"] != nil }
        var waysByNode: [Int64: [OverpassElement]] = [:]
        for way in ways {
            for node in Set(way.nodes ?? []) { waysByNode[node, default: []].append(way) }
        }
        let waysByID = Dictionary(ways.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let relations = elements.filter {
            $0.type == "relation" && $0.tags?["type"] == "enforcement" &&
                ["maxspeed", "average_speed", "traffic_signals"].contains($0.tags?["enforcement"] ?? "")
        }
        let relatedDeviceIDs = Set(relations.flatMap { element in
            (element.members ?? []).filter { $0.role == "device" && $0.coordinate != nil }
                .compactMap(\.osmID)
        })
        for element in elements {
            guard element.type == "node", let latitude = element.lat, let longitude = element.lon,
                  latitude.isFinite, longitude.isFinite,
                  (-90...90).contains(latitude), (-180...180).contains(longitude),
                  let tags = element.tags else { continue }
            let coordinate = Coordinate(latitude: latitude, longitude: longitude)
            if let type = OSMSafetyTags.enforcementType(tags),
               !relatedDeviceIDs.contains("osm-node-\(element.id)") {
                let alert = RoadSafetyAlert(id: "osm-node-\(element.id)", type: type,
                                            coordinate: coordinate, source: .openStreetMap,
                                            speedLimitKph: SpeedLimitParser.parse(tags["maxspeed"]))
                unique[alert.id] = alert
            }
            if tags["railway"] == "level_crossing" {
                let alert = RoadSafetyAlert(id: "osm-crossing-\(element.id)", type: .railwayCrossing,
                                            coordinate: coordinate, source: .openStreetMap,
                                            signCode: "railway=level_crossing")
                unique[alert.id] = alert
            }
            if let restriction = OSMHeightRestriction.parse(tags) {
                let alert = RoadSafetyAlert(id: "osm-height-node-\(element.id)", type: .heightLimitSign,
                                            coordinate: coordinate, source: .openStreetMap,
                                            signCode: "B-16", signValue: restriction.value,
                                            signSource: restriction.source,
                                            hasDirectionalSignTag: tags["traffic_sign:forward"] != nil
                                                || tags["traffic_sign:backward"] != nil)
                unique[alert.id] = alert
            }
            for restriction in OSMWeightRestriction.parse(tags) {
                let alert = RoadSafetyAlert(id: "osm-\(restriction.idPrefix)-node-\(element.id)",
                                            type: restriction.kind == .actualMass ? .weightLimitSign : .trafficSign,
                                            coordinate: coordinate, source: .openStreetMap,
                                            signCode: restriction.code, signValue: restriction.value,
                                            signSource: restriction.source,
                                            hasDirectionalSignTag: tags["traffic_sign:forward"] != nil
                                                || tags["traffic_sign:backward"] != nil)
                unique[alert.id] = alert
            }
            for (direction, signTags) in directionalSignTags(tags) {
            if let sign = trafficSign(from: signTags), sign.type != .heightLimitSign,
               sign.type != .weightLimitSign, !OSMWeightRestriction.isTruckSign(sign.code) {
                let directedNode = OverpassElement(type: element.type, id: element.id, lat: element.lat,
                    lon: element.lon, tags: signTags, geometry: element.geometry, members: element.members,
                    nodes: element.nodes)
                let alert = RoadSafetyAlert(id: "osm-sign-\(direction)\(element.id)", type: sign.type,
                                            coordinate: coordinate, source: .openStreetMap,
                                            speedLimitKph: sign.speedLimit, signCode: sign.code,
                                            signValue: sign.value,
                                            hasDirectionalSignTag: tags["traffic_sign:forward"] != nil
                                                || tags["traffic_sign:backward"] != nil,
                                            signRouteContext: signContext(for: directedNode, ways: ways,
                                                                          attached: waysByNode[element.id] ?? []))
                unique[alert.id] = alert
            }
            }
        }

        for element in elements where element.type == "way" {
            guard let tags = element.tags, tags["highway"] != nil,
                  let restriction = OSMHeightRestriction.parse(tags),
                  let points = element.geometry, points.count > 1 else { continue }
            let start = Coordinate(latitude: points[0].lat, longitude: points[0].lon)
            let end = Coordinate(latitude: points[points.count - 1].lat, longitude: points[points.count - 1].lon)
            let alert = RoadSafetyAlert(id: "osm-height-way-\(element.id)", type: .heightLimitSign,
                                        coordinate: start, source: .openStreetMap,
                                        signCode: "B-16", signValue: restriction.value,
                                        signSource: .inferredFromRoadRestriction,
                                        restrictionEndCoordinate: end)
            unique[alert.id] = alert
        }

        for element in elements where element.type == "way" {
            guard let tags = element.tags, tags["highway"] != nil,
                  let points = element.geometry, points.count > 1 else { continue }
            let start = Coordinate(latitude: points[0].lat, longitude: points[0].lon)
            let end = Coordinate(latitude: points[points.count - 1].lat, longitude: points[points.count - 1].lon)
            for restriction in OSMWeightRestriction.parse(tags) {
                let alert = RoadSafetyAlert(id: "osm-\(restriction.idPrefix)-way-\(element.id)",
                                            type: restriction.kind == .actualMass ? .weightLimitSign : .trafficSign,
                                            coordinate: start, source: .openStreetMap,
                                            signCode: restriction.code, signValue: restriction.value,
                                            signSource: .inferredFromRoadRestriction,
                                            restrictionEndCoordinate: end)
                unique[alert.id] = alert
            }
        }

        for element in elements where element.type == "relation" {
            guard element.tags?["type"] == "enforcement",
                  let enforcement = element.tags?["enforcement"] else { continue }
            let members = element.members ?? []
            if enforcement == "average_speed" {
                let sections = members.filter { $0.role == "section" }
                let from = members.first(where: { $0.role == "from" })?.coordinate
                    ?? sections.first?.geometry?.first?.coordinate
                let to = members.first(where: { $0.role == "to" })?.coordinate
                    ?? sections.last?.geometry?.last?.coordinate
                if let from {
                    let alert = RoadSafetyAlert(id: "osm-relation-\(element.id)-start", type: .averageSpeedStart,
                                                coordinate: from, source: .openStreetMap,
                                                speedLimitKph: SpeedLimitParser.parse(element.tags?["maxspeed"]),
                                                enforcementApproach: from, enforcementExit: to)
                    unique[alert.id] = alert
                }
                if let to {
                    let alert = RoadSafetyAlert(id: "osm-relation-\(element.id)-end", type: .averageSpeedEnd,
                                                coordinate: to, source: .openStreetMap,
                                                speedLimitKph: SpeedLimitParser.parse(element.tags?["maxspeed"]),
                                                enforcementApproach: from, enforcementExit: to)
                    unique[alert.id] = alert
                }
            } else if enforcement == "traffic_signals" || enforcement == "maxspeed" {
                let devices = members.filter { $0.role == "device" }
                let approaches = members.filter { $0.role == "from" }.compactMap(\.coordinate)
                let exit = members.first(where: { $0.role == "to" })?.coordinate
                for (index, device) in devices.enumerated() {
                    guard let coordinate = device.coordinate else { continue }
                    // Keep relation IDs per approach: one physical device can control multiple directions.
                    let origins: [Coordinate?] = approaches.isEmpty ? [nil] : approaches.map { Optional($0) }
                    for (approachIndex, approach) in origins.enumerated() {
                        let alert = RoadSafetyAlert(
                            id: "osm-relation-\(element.id)-camera-\(index)-approach-\(approachIndex)",
                            type: enforcement == "traffic_signals" ? .redLightCamera : .speedCamera,
                            coordinate: coordinate, source: .openStreetMap,
                            speedLimitKph: SpeedLimitParser.parse(element.tags?["maxspeed"]),
                            enforcementApproach: approach, enforcementExit: exit ?? coordinate,
                            mapPOIID: device.osmID ?? "osm-relation-\(element.id)-camera-\(index)",
                            routeAnchor: exit ?? approach)
                        unique[alert.id] = alert
                    }
                }
            }
        }
        let nodes = Dictionary(elements.filter { $0.type == "node" }.map { ($0.id, $0) },
                               uniquingKeysWith: { first, _ in first })
        for (id, var alert) in unique {
            if (id.contains("-node-") || id.hasPrefix("osm-sign-") || id.hasPrefix("osm-node-")
                || id.hasPrefix("osm-crossing-")),
               let nodeID = Int64(id.split(separator: "-").last ?? ""), let node = nodes[nodeID] {
                if alert.type == .railwayCrossing {
                    alert.signRouteContext = RoadAlertRoadResolver.context(at: alert.coordinate, roads: roads,
                                                                          requireDirection: false)
                } else {
                    alert.signRouteContext = alert.signRouteContext
                        ?? signContext(for: node, ways: ways, attached: waysByNode[node.id] ?? [])
                }
            } else if alert.type.isEnforcement, alert.enforcementApproach != nil,
                      alert.enforcementExit != nil {
                alert.signRouteContext = RoadAlertRoadResolver.context(at: alert.routeAnchor ?? alert.coordinate,
                                                                       roads: roads, requireDirection: false)
            } else if alert.signSource == .inferredFromRoadRestriction,
                      let wayID = Int64(id.split(separator: "-").last ?? ""),
                      let way = waysByID[wayID], let points = way.geometry {
                alert.signRouteContext = RoadSignRouteContext(road: points.map(\.coordinate),
                                                               forward: nil, travelBearing: nil, roadID: way.id)
            }
            unique[id] = alert
        }
        return Array(unique.values)
    }

    nonisolated private static func signContext(for node: OverpassElement, ways: [OverpassElement],
                                                attached: [OverpassElement]) -> RoadSignRouteContext? {
        guard let lat = node.lat, let lon = node.lon, let tags = node.tags else { return nil }
        let point = Coordinate(latitude: lat, longitude: lon)
        let candidates = (attached.isEmpty ? ways : attached).compactMap { way -> (OverpassElement, Double)? in
            guard let points = way.geometry, let projection = MapMatcher.project(point, onto: points.map(\.coordinate)),
                  projection.distanceFromRoute <= 10 else { return nil }
            return (way, projection.distanceFromRoute)
        }.sorted { $0.1 < $1.1 }
        guard let selected = candidates.first,
              candidates.count == 1 || candidates[1].1 - selected.1 > 3,
              let points = selected.0.geometry else { return nil }
        let rawDirection = tags["stop:direction"] ?? tags["traffic_sign:direction"]
            ?? tags["enforcement:direction"] ?? tags["direction"]
        let forward: Bool?
        var bearing: Double?
        if rawDirection == "forward" { forward = true }
        else if rawDirection == "backward" { forward = false }
        else if rawDirection == "both" { forward = nil }
        else if tags["traffic_sign:forward"] != nil && tags["traffic_sign:backward"] == nil { forward = true }
        else if tags["traffic_sign:backward"] != nil && tags["traffic_sign:forward"] == nil { forward = false }
        else if let rawDirection, let value = Double(rawDirection), value.isFinite, (0..<360).contains(value) {
            // Independent traffic signs face the approaching driver.
            forward = nil
            bearing = (value + 180).truncatingRemainder(dividingBy: 360)
        } else if selected.0.tags?["oneway"] == "yes" { forward = true }
        else if selected.0.tags?["oneway"] == "-1" { forward = false }
        else { return nil } // Unknown approach must not warn the other driver.
        return RoadSignRouteContext(road: points.map(\.coordinate), forward: forward,
                                    travelBearing: bearing, roadID: selected.0.id)
    }

    nonisolated private static func trafficSign(from tags: [String: String])
        -> (type: RoadAlertType, code: String?, speedLimit: Int?, value: String?)? {
        if tags["highway"] == "stop" { return (.stopSign, "B-20", nil, nil) }
        if tags["highway"] == "give_way" { return (.giveWaySign, "A-7", nil, nil) }

        let rawCodes = [tags["traffic_sign"], tags["traffic_sign:forward"], tags["traffic_sign:backward"]]
            .compactMap { $0 }
        guard !rawCodes.isEmpty else {
            if let rawSpeed = tags["traffic_sign:maxspeed"] {
                return (.speedLimitSign, "B-33", SpeedLimitParser.parse(rawSpeed), nil)
            }
            if let rawWeight = tags["traffic_sign:maxweight"] {
                return (.weightLimitSign, "B-18", nil, metricSignValue(rawWeight, unit: "t"))
            }
            if let rawHeight = tags["traffic_sign:maxheight"] {
                return (.heightLimitSign, "B-16", nil, metricSignValue(rawHeight, unit: "m"))
            }
            return nil
        }
        let codes = rawCodes.flatMap { $0.split(separator: ";") }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !codes.isEmpty else { return nil }
        let normalizedCodes = codes.flatMap { PolishRoadSign.codes($0) }
        let displayCode = codes.joined(separator: ", ")
        let signedSpeed = codes.first(where: {
            let base = PolishRoadSign.codes($0)
            return base.contains("B-33") || base.contains("B-43")
        }).flatMap { code -> Int? in
            guard let start = code.firstIndex(of: "["), let end = code[start...].firstIndex(of: "]") else { return nil }
            return SpeedLimitParser.parse(String(code[code.index(after: start)..<end]))
        }
        let speed = signedSpeed ?? SpeedLimitParser.parse(tags["maxspeed"] ?? tags["traffic_sign:maxspeed"])
        let knownTypes: [(Set<String>, RoadAlertType)] = [
            (["D-51"], .trafficSign),
            (["D-51A"], .averageSpeedStart),
            (["D-51B"], .averageSpeedEnd),
            (["B-20"], .stopSign),
            (["A-7"], .giveWaySign),
            (["B-2"], .noEntrySign),
            (["B-25"], .noOvertakingSign),
            (["B-33", "B-34", "MAXSPEED"], .speedLimitSign),
            (["B-16", "MAXHEIGHT"], .heightLimitSign),
            (["B-18"], .weightLimitSign),
            (["B-5"], .trafficSign),
            (["D-40", "D-41", "D-42", "D-43", "B-43", "B-44"], .trafficZoneSign)
        ]
        let type = knownTypes.first { entry in
            normalizedCodes.contains(where: { entry.0.contains($0) })
        }?.1
            ?? .trafficSign
        let signValue: String?
        if normalizedCodes.contains("B-18") {
            signValue = metricSignValue(tags["traffic_sign:maxweight"] ?? tags["maxweight"], unit: "t")
        } else if normalizedCodes.contains("B-16") {
            signValue = metricSignValue(tags["traffic_sign:maxheight"] ?? tags["maxheight"], unit: "m")
        } else {
            signValue = nil
        }
        return (type, displayCode, speed, signValue)
    }

    nonisolated private static func directionalSignTags(_ tags: [String: String]) -> [(String, [String: String])] {
        let directions = ["forward", "backward"].compactMap { direction -> (String, [String: String])? in
            guard let raw = tags["traffic_sign:\(direction)"] else { return nil }
            var directed = tags
            directed.removeValue(forKey: "traffic_sign:forward")
            directed.removeValue(forKey: "traffic_sign:backward")
            directed.removeValue(forKey: "stop:direction")
            directed["traffic_sign"] = raw
            directed["traffic_sign:direction"] = direction
            if let speed = tags["maxspeed:\(direction)"] { directed["maxspeed"] = speed }
            return (direction + "-", directed)
        }
        return directions.isEmpty ? [("", tags)] : directions
    }

    nonisolated private static func metricSignValue(_ rawValue: String?, unit: String) -> String? {
        guard let rawValue else { return nil }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let number = trimmed.prefix { $0.isNumber || $0 == "." || $0 == "," }
            .replacingOccurrences(of: ".", with: ",")
        guard !number.isEmpty,
              Double(number.replacingOccurrences(of: ",", with: ".")) != nil else { return nil }
        let suffix = trimmed.dropFirst(trimmed.prefix { $0.isNumber || $0 == "." || $0 == "," }.count)
            .trimmingCharacters(in: .whitespaces)
        if unit == "t", suffix == "kg" {
            guard let kilograms = Double(number.replacingOccurrences(of: ",", with: ".")) else { return nil }
            let tonnes = kilograms / 1_000
            let formatted = tonnes.rounded() == tonnes
                ? String(Int(tonnes)) : String(format: "%.2f", tonnes).replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
            return "\(formatted.replacingOccurrences(of: ".", with: ",")) t"
        }
        guard suffix.isEmpty || suffix == unit || (unit == "m" && suffix == "meter")
                || (unit == "t" && (suffix == "ton" || suffix == "tonne" || suffix == "tons")) else {
            return nil
        }
        return "\(number) \(unit)"
    }
}

private actor RoadDataLocalCache {
    static let shared = RoadDataLocalCache()
    private let expiration: TimeInterval = 86_400
    private var removedExpiredFiles = false

    func snapshot(for key: String) -> RoadDataSnapshot? {
        removeExpiredFiles()
        guard let url = fileURL(for: key), let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(RoadDataSnapshot.self, from: data),
              Date().timeIntervalSince(snapshot.fetchedAt) >= 0,
              Date().timeIntervalSince(snapshot.fetchedAt) < expiration else { return nil }
        return snapshot
    }

    func store(_ snapshot: RoadDataSnapshot, for key: String) {
        guard let url = fileURL(for: key),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// Expired data is never read again; without this every route driven stays on the device.
    private func removeExpiredFiles() {
        guard !removedExpiredFiles, let folder else { return }
        removedExpiredFiles = true
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where file.lastPathComponent.hasPrefix("osm-") && file.pathExtension == "json" {
            guard let saved = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  Date().timeIntervalSince(saved) >= expiration else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    private var folder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("NaviAstra/RoadData", isDirectory: true)
    }

    private func fileURL(for key: String) -> URL? {
        folder?.appendingPathComponent("osm-\(key).json")
    }
}

enum RoadDataError: LocalizedError {
    case invalidRoute
    case unavailable
    case invalidResponse
    case server(Int)

    var errorDescription: String? {
        switch self {
        case .invalidRoute: "Nie ma geometrii trasy do pobrania danych drogowych."
        case .unavailable: "Usługa OpenStreetMap jest chwilowo niedostępna."
        case .invalidResponse: "Usługa OpenStreetMap zwróciła nieprawidłowe dane."
        case .server(let status): status == 429
            ? "Usługa OpenStreetMap ograniczyła liczbę zapytań. Dane drogowe pojawią się później."
            : "Usługa OpenStreetMap jest chwilowo niedostępna."
        }
    }
}

private nonisolated struct OverpassResponse: Decodable, Sendable {
    let elements: [OverpassElement]
    let remark: String?
}

private nonisolated struct OverpassElement: Decodable, Sendable {
    let type: String
    let id: Int64
    let lat: Double?
    let lon: Double?
    let tags: [String: String]?
    let geometry: [OverpassPoint]?
    let members: [OverpassMember]?
    let nodes: [Int64]?
}

private nonisolated struct OverpassPoint: Decodable, Sendable {
    let lat: Double
    let lon: Double

    var coordinate: Coordinate { Coordinate(latitude: lat, longitude: lon) }
}

private nonisolated struct OverpassMember: Decodable, Sendable {
    let type: String?
    let ref: Int64?
    var osmID: String? {
        guard let type, let ref else { return nil }
        return "osm-\(type)-\(ref)"
    }
    let role: String
    let lat: Double?
    let lon: Double?
    let geometry: [OverpassPoint]?

    var coordinate: Coordinate? {
        if let lat, let lon { return Coordinate(latitude: lat, longitude: lon) }
        return geometry?.first?.coordinate
    }
}

nonisolated enum SpeedLimitParser {
    nonisolated static func parse(_ rawValue: String?, tags: [String: String] = [:]) -> Int? {
        guard let rawValue else { return polishLegalDefault(tags) }
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("pl:") { return polishDefault(for: String(value.dropFirst(3)), tags: tags) }
        guard let match = value.range(of: #"\d+(?:[.,]\d+)?"#, options: .regularExpression),
              let number = Double(value[match].replacingOccurrences(of: ",", with: ".")) else { return nil }
        let kmh = value.contains("mph") ? number * 1.609344 : number
        guard kmh >= 5, kmh <= 250 else { return nil }
        return Int(kmh.rounded())
    }

    nonisolated static func hasPolishLegalDefault(_ tags: [String: String]) -> Bool {
        let contexts = [tags["source:maxspeed"], tags["maxspeed:type"], tags["zone:traffic"]]
            .compactMap { $0 }
        return contexts.contains { $0.lowercased().hasPrefix("pl:") }
            || tags["maxspeed"]?.lowercased().hasPrefix("pl:") == true
    }

    nonisolated private static func polishLegalDefault(_ tags: [String: String]) -> Int? {
        let context = [tags["source:maxspeed"], tags["maxspeed:type"], tags["zone:traffic"]]
            .compactMap { $0 }.first { $0.lowercased().hasPrefix("pl:") }
        guard let context else { return nil }
        return polishDefault(for: String(context.dropFirst(3)).lowercased(), tags: tags)
    }

    nonisolated private static func polishDefault(for context: String, tags: [String: String]) -> Int? {
        switch context {
        case "urban": return 50
        case "living_street": return 20
        case "motorway": return 140
        case "rural":
            if tags["highway"] == "motorway" { return 140 }
            switch (isDualCarriageway(tags), hasTwoLanesEachDirection(tags)) {
            case (true, true): return 100
            case (true, false), (false, _): return 90
            case (true, nil), (nil, _): return nil
            }
        case "expressway":
            switch isDualCarriageway(tags) {
            case true: return 120
            case false: return 100
            case nil: return nil
            }
        default: return nil
        }
    }

    nonisolated private static func isDualCarriageway(_ tags: [String: String]) -> Bool? {
        if tags["dual_carriageway"] == "yes" { return true }
        if tags["dual_carriageway"] == "no" { return false }
        guard ["yes", "-1"].contains(tags["oneway"] ?? ""),
              !["roundabout", "circular"].contains(tags["junction"] ?? ""),
              ["motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link"]
                .contains(tags["highway"] ?? "") else { return nil }
        return true
    }

    nonisolated private static func hasTwoLanesEachDirection(_ tags: [String: String]) -> Bool? {
        if let forward = Int(tags["lanes:forward"] ?? ""),
           let backward = Int(tags["lanes:backward"] ?? "") {
            return forward >= 2 && backward >= 2
        }
        guard let lanes = Int(tags["lanes"] ?? "") else { return nil }
        if ["yes", "-1"].contains(tags["oneway"] ?? "") {
            return lanes >= 2
        }
        if tags["dual_carriageway"] == "yes" {
            if lanes >= 4 { return true }
            if lanes <= 2 { return false }
        }
        return nil
    }
}

nonisolated enum ConditionalSpeedLimitResolver {
    nonisolated static func speedLimit(tags: [String: String], heading: Double,
                                      segment: OSMRoadSpeedSegment, projection: RouteProjection,
                                      date: Date, timeZone: TimeZone) -> Int? {
        let forward: Bool
        if let direction = isForward(heading: heading, segment: segment, projection: projection) {
            forward = direction
        } else {
            let forwardBase = tags["maxspeed:forward"] ?? tags["maxspeed"]
            let backwardBase = tags["maxspeed:backward"] ?? tags["maxspeed"]
            let forwardConditional = tags["maxspeed:forward:conditional"] ?? tags["maxspeed:conditional"]
            let backwardConditional = tags["maxspeed:backward:conditional"] ?? tags["maxspeed:conditional"]
            guard forwardBase == backwardBase, forwardConditional == backwardConditional else { return nil }
            forward = true
        }
        let directionalKey = forward ? "maxspeed:forward" : "maxspeed:backward"
        let conditionalKey = forward ? "maxspeed:forward:conditional" : "maxspeed:backward:conditional"
        let baseValue = tags[directionalKey] ?? tags["maxspeed"]
        let conditionalValue = tags[conditionalKey] ?? tags["maxspeed:conditional"]
        guard let conditionalValue else { return SpeedLimitParser.parse(baseValue, tags: tags) }

        let rules = conditionalValue.split(separator: ";", omittingEmptySubsequences: true)
        guard !rules.isEmpty else { return nil }
        var matchedLimit: Int?
        for rawRule in rules {
            let rule = String(rawRule).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let at = rule.firstIndex(of: "@"),
                  let limit = SpeedLimitParser.parse(String(rule[..<at]), tags: tags) else { return nil }
            let conditionText = rule[rule.index(after: at)...]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard conditionText.first == "(", conditionText.last == ")" else { return nil }
            let condition = String(conditionText.dropFirst().dropLast())
            guard let applies = conditionApplies(condition, date: date, timeZone: timeZone) else { return nil }
            if applies { matchedLimit = limit; break }
        }
        return matchedLimit ?? SpeedLimitParser.parse(baseValue, tags: tags)
    }

    nonisolated fileprivate static func isForward(heading: Double, segment: OSMRoadSpeedSegment,
                                                  projection: RouteProjection) -> Bool? {
        guard heading >= 0, heading <= 360,
              segment.coordinates.indices.contains(projection.segment + 1) else { return nil }
        let start = segment.coordinates[projection.segment]
        let end = segment.coordinates[projection.segment + 1]
        let dx = (end.longitude - start.longitude) * cos(start.latitude * .pi / 180)
        let dy = end.latitude - start.latitude
        let bearing = (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        let difference = abs(heading - bearing)
        return min(difference, 360 - difference) <= 90
    }

    nonisolated fileprivate static func hasDirectionalRules(_ tags: [String: String]) -> Bool {
        let forwardBase = tags["maxspeed:forward"] ?? tags["maxspeed"]
        let backwardBase = tags["maxspeed:backward"] ?? tags["maxspeed"]
        let forwardConditional = tags["maxspeed:forward:conditional"] ?? tags["maxspeed:conditional"]
        let backwardConditional = tags["maxspeed:backward:conditional"] ?? tags["maxspeed:conditional"]
        return forwardBase != backwardBase || forwardConditional != backwardConditional
    }

    nonisolated private static func conditionApplies(_ rawCondition: String, date: Date,
                                                     timeZone: TimeZone) -> Bool? {
        let condition = rawCondition.trimmingCharacters(in: .whitespacesAndNewlines)
        let dayNames = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
        let tokens = condition.split(whereSeparator: \.isWhitespace).map(String.init)
        var selectedDays: Set<Int>?
        var timeRange: (Int, Int)?
        for token in tokens {
            if token.contains(":") {
                guard timeRange == nil, let range = parseTimeRange(token) else { return nil }
                timeRange = range
            } else if token.range(of: #"^(Mo|Tu|We|Th|Fr|Sa|Su)(-(Mo|Tu|We|Th|Fr|Sa|Su))?(,(Mo|Tu|We|Th|Fr|Sa|Su)(-(Mo|Tu|We|Th|Fr|Sa|Su))?)*$"#,
                                  options: .regularExpression) != nil {
                guard selectedDays == nil, let parsed = parseDays(token, dayNames: dayNames) else { return nil }
                selectedDays = parsed
            } else {
                return nil
            }
        }
        guard !tokens.isEmpty else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = components.weekday, let hour = components.hour, let minute = components.minute else { return nil }
        let day = (weekday + 5) % 7 // Calendar: Sunday=1; OSM: Monday=0.
        guard let timeRange else { return selectedDays.map { $0.contains(day) } ?? true }
        let now = hour * 60 + minute
        let appliesToday: Bool
        if timeRange.0 <= timeRange.1 {
            appliesToday = now >= timeRange.0 && now < timeRange.1
            guard appliesToday else { return false }
            return selectedDays.map { $0.contains(day) } ?? true
        }
        if now >= timeRange.0 {
            appliesToday = true
            return appliesToday && (selectedDays.map { $0.contains(day) } ?? true)
        }
        if now < timeRange.1 {
            let previousDay = (day + 6) % 7
            return selectedDays.map { $0.contains(previousDay) } ?? true
        }
        return false
    }

    nonisolated private static func parseTimeRange(_ value: String) -> (Int, Int)? {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let start = parseMinute(String(parts[0])),
              let end = parseMinute(String(parts[1])) else { return nil }
        return (start, end)
    }

    nonisolated private static func parseMinute(_ value: String) -> Int? {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...24).contains(hour), (0...59).contains(minute),
              hour != 24 || minute == 0 else { return nil }
        return hour * 60 + minute
    }

    nonisolated private static func parseDays(_ value: String, dayNames: [String]) -> Set<Int>? {
        var days: Set<Int> = []
        for part in value.split(separator: ",") {
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
            guard let first = dayNames.firstIndex(of: bounds[0]) else { return nil }
            if bounds.count == 1 { days.insert(first); continue }
            guard bounds.count == 2, let last = dayNames.firstIndex(of: bounds[1]) else { return nil }
            var current = first
            days.insert(current)
            while current != last {
                current = (current + 1) % 7
                days.insert(current)
            }
        }
        return days
    }
}
