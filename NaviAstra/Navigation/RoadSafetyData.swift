import Foundation

enum SpeedLimitSource: String, Codable, Equatable, Sendable {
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

struct SpeedLimitResult: Equatable, Sendable {
    let speedKph: Int
    let source: SpeedLimitSource
    let confidence: Double
}

enum RoadAlertType: String, Codable, Equatable, Sendable {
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

enum RoadAlertSource: String, Codable, Equatable, Sendable {
    case openStreetMap
    case canard
    case here
    case tomtom
}

struct RoadSafetyAlert: Identifiable, Codable, Equatable, Sendable {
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

    func distanceText(from routeDistance: Double) -> String {
        let remaining = max(0, (distanceAlongRoute ?? routeDistance) - routeDistance)
        return remaining >= 1_000
            ? String(format: "%.1f km", remaining / 1_000)
            : "\(Int(remaining.rounded())) m"
    }

    func mapSubtitle(from routeDistance: Double) -> String {
        let sign = signCode.map { "\($0) · " } ?? ""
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
        guard let position = MapMatcher.project(sign, onto: route), position.distanceFromRoute <= 20,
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
        let geometry = RouteProgressGeometry(coordinates: route)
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

    static func name(for raw: String) -> String? {
        let names: [String: String] = [
            "A-1": "Niebezpieczny zakręt w prawo", "A-2": "Niebezpieczny zakręt w lewo",
            "A-7": "Ustąp pierwszeństwa", "A-9": "Przejazd kolejowy z zaporami",
            "A-10": "Przejazd kolejowy bez zapór", "A-11": "Nierówna droga",
            "A-11A": "Próg zwalniający", "A-12A": "Zwężenie jezdni",
            "A-14": "Roboty na drodze", "A-16": "Przejście dla pieszych",
            "A-17": "Dzieci", "A-24": "Rowerzyści", "A-29": "Sygnalizacja świetlna",
            "B-1": "Zakaz ruchu w obu kierunkach", "B-2": "Zakaz wjazdu",
            "B-3": "Zakaz wjazdu pojazdów silnikowych", "B-5": "Zakaz wjazdu samochodów ciężarowych",
            "B-16": "Ograniczenie wysokości", "B-18": "Ograniczenie masy",
            "B-20": "STOP", "B-21": "Zakaz skrętu w lewo", "B-22": "Zakaz skrętu w prawo",
            "B-23": "Zakaz zawracania", "B-25": "Zakaz wyprzedzania",
            "B-27": "Koniec zakazu wyprzedzania", "B-33": "Ograniczenie prędkości",
            "B-34": "Koniec ograniczenia prędkości", "B-35": "Zakaz postoju",
            "B-36": "Zakaz zatrzymywania się", "B-42": "Koniec zakazów",
            "B-43": "Strefa ograniczonej prędkości", "B-44": "Koniec strefy ograniczonej prędkości",
            "C-12": "Ruch okrężny", "D-1": "Droga z pierwszeństwem",
            "D-2": "Koniec drogi z pierwszeństwem", "D-3": "Droga jednokierunkowa",
            "D-6": "Przejście dla pieszych", "D-7": "Droga ekspresowa", "D-9": "Autostrada",
            "D-18": "Parking", "D-40": "Strefa zamieszkania", "D-41": "Koniec strefy zamieszkania",
            "D-42": "Obszar zabudowany", "D-43": "Koniec obszaru zabudowanego",
            "D-51": "Kontrola prędkości", "D-51A": "Początek odcinkowego pomiaru prędkości",
            "D-51B": "Koniec odcinkowego pomiaru prędkości"
        ]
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

struct OSMRoadSpeedSegment: Codable, Equatable, Sendable {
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

    func matchedAlerts(on route: [Coordinate]) -> [RoadSafetyAlert] {
        guard route.count > 1 else { return [] }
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
               let startProjection = MapMatcher.project(alert.coordinate, onto: route),
               let endProjection = MapMatcher.project(end, onto: route),
               endProjection.distanceFromRoute <= 45,
               endProjection.alongRoute < startProjection.alongRoute {
                alert.coordinate = end
            }
            guard let projection = MapMatcher.project(alert.routeAnchor ?? alert.coordinate, onto: route),
                  projection.distanceFromRoute <= (alert.type.isTrafficSign ? 45 : 60) else { continue }
            if let approach = alert.enforcementApproach, let exit = alert.enforcementExit {
                guard let from = MapMatcher.project(approach, onto: route),
                      let to = MapMatcher.project(exit, onto: route),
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
               let other = MapMatcher.project(otherEnd, onto: route) {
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
            return ($0.distanceAlongRoute ?? .infinity) < ($1.distanceAlongRoute ?? .infinity)
        }
        var compacted: [RoadSafetyAlert] = []
        for alert in sorted {
            if compacted.contains(where: {
                $0.type == alert.type && $0.coordinate.distance(to: alert.coordinate) < 20
                    && (![RoadAlertType.heightLimitSign, .weightLimitSign, .trafficSign].contains(alert.type)
                        || ($0.signValue == alert.signValue && $0.signCode == alert.signCode))
            }) { continue }
            compacted.append(alert)
        }
        return compacted.sorted { ($0.distanceAlongRoute ?? .infinity) < ($1.distanceAlongRoute ?? .infinity) }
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
        let candidates = speedSegments.compactMap { segment -> (OSMRoadSpeedSegment, RouteProjection, Double)? in
            guard wayID == nil || segment.id == wayID, segment.coordinates.count > 1,
                  let projection = MapMatcher.project(location.coordinate, onto: segment.coordinates),
                  projection.distanceFromRoute <= max(12, min(35, location.accuracy)) else { return nil }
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
    func loadSpeedLimits(near coordinate: Coordinate) async throws -> RoadDataSnapshot?
    func loadSpeedLimits(near coordinate: Coordinate, along corridor: [Coordinate]) async throws -> RoadDataSnapshot?
}

extension RoadDataProvider {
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
                let data = try await Self.download(query: query, endpoint: candidate, priority: true)
                let snapshot = try await Self.speedLimitSnapshot(from: data)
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
        guard route.count > 1 else { throw RoadDataError.invalidRoute }
        let cacheKey = await Self.routeCacheKey(route)
        if let cached = await RoadDataLocalCache.shared.snapshot(for: cacheKey) { return cached }
        let query = await Self.routeQuery(route)
        let endpoints = [endpoint] + MapRoadPOIEndpoint.urls.filter { $0 != endpoint }
        var loaded: RoadDataSnapshot?
        var lastError: Error = RoadDataError.unavailable
        for endpoint in endpoints {
            do {
                let data = try await Self.download(query: query, endpoint: endpoint)
                loaded = try await Self.routeSnapshot(from: data)
                break
            } catch {
                try Task.checkCancellation()
                lastError = error
            }
        }
        guard let snapshot = loaded else { throw lastError }
        try Task.checkCancellation()
        await RoadDataLocalCache.shared.store(snapshot, for: cacheKey)
        return snapshot
    }

    // Responses for long routes hold thousands of roads and signs. Preparing and
    // parsing them on the main actor would stall the map while driving.
    @concurrent private static func routeCacheKey(_ route: [Coordinate]) async -> String { cacheKey(route) }

    @concurrent private static func routeQuery(_ route: [Coordinate]) async -> String { query(route: route) }

    @concurrent private static func speedLimitSnapshot(from data: Data) async throws -> RoadDataSnapshot {
        let elements = try OverpassRoadParser.decode(data)
        return RoadDataSnapshot(speedSegments: OverpassRoadParser.speedSegments(from: elements),
                                alerts: [], fetchedAt: .now)
    }

    @concurrent private static func routeSnapshot(from data: Data) async throws -> RoadDataSnapshot {
        let elements = try OverpassRoadParser.decode(data)
        try Task.checkCancellation()
        return RoadDataSnapshot(speedSegments: OverpassRoadParser.speedSegments(from: elements),
                                alerts: OverpassRoadParser.alerts(from: elements), fetchedAt: .now,
                                roadSegments: OverpassRoadParser.roadSegments(from: elements))
    }

    private static func download(query: String, endpoint: URL, priority: Bool = false) async throws -> Data {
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
            try Task.checkCancellation()
            return data
        } catch {
            try Task.checkCancellation()
            throw error
        }
    }

    nonisolated private static func cacheKey(_ route: [Coordinate]) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for coordinate in sampled(route, maxStep: 800) {
            for value in [coordinate.latitude, coordinate.longitude] {
                let quantized = Int64((value * 100_000).rounded())
                for byte in withUnsafeBytes(of: quantized.littleEndian, Array.init) {
                    hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
                }
            }
        }
        return "road-safety-v7-" + String(format: "%016llx", hash)
    }

    /// Every statement repeats the whole corridor, so one road statement and shared
    /// tag filters keep the request several times smaller than one per tag.
    nonisolated static func query(route: [Coordinate]) -> String {
        let centers = corridor(route).map {
            String(format: "%.5f,%.5f", locale: Locale(identifier: "en_US_POSIX"), arguments: [$0.latitude, $0.longitude])
        }.joined(separator: ",")
        let near = "(around:120,\(centers))"
        return """
        [out:json][timeout:25];
        (
          way\(near)[highway~"^(motorway|motorway_link|trunk|trunk_link|primary|primary_link|secondary|secondary_link|tertiary|tertiary_link|unclassified|residential|living_street|service|track|road)$"];
          node\(near)[~"^(maxweight|maxweightrating:hgv|maxheight|traffic_sign(:(forward|backward|maxspeed|maxweight|maxheight))?)$"~"."];
          node\(near)[hgv="no"];
          node\(near)[highway~"^(speed_camera|stop|give_way)$"];
          node\(near)[enforcement="traffic_signals"];
          node\(near)["camera:type"="red_light"];
          node\(near)[railway="level_crossing"];
          relation\(near)[type="enforcement"][enforcement~"^(maxspeed|average_speed|traffic_signals)$"];
        );
        out geom;
        """
    }

    /// Overpass joins these points into a line. Dropping points at equal index steps cut
    /// corners on long winding routes, so the shape is simplified within a known tolerance.
    nonisolated static func corridor(_ route: [Coordinate], limit: Int = 700) -> [Coordinate] {
        var tolerance = 25.0
        var points = simplified(route, tolerance: tolerance)
        // The query radius is 120 m; keep the simplified line safely inside it.
        while points.count > limit, tolerance < 90 {
            tolerance = min(90, tolerance * 1.5)
            points = simplified(route, tolerance: tolerance)
        }
        return sampled(points, maxStep: 10_000)
    }

    /// Iterative Douglas–Peucker; recursion could exhaust the stack on long routes.
    nonisolated static func simplified(_ route: [Coordinate], tolerance: Double) -> [Coordinate] {
        guard route.count > 2 else { return route }
        var keep = [Bool](repeating: false, count: route.count)
        keep[0] = true
        keep[route.count - 1] = true
        var ranges = [(0, route.count - 1)]
        while let (first, last) = ranges.popLast() {
            guard last - first > 1 else { continue }
            let start = route[first], end = route[last]
            let metersPerLongitude = 111_320.0 * cos(start.latitude * .pi / 180)
            let dx = (end.longitude - start.longitude) * metersPerLongitude
            let dy = (end.latitude - start.latitude) * 110_574
            let lengthSquared = dx * dx + dy * dy
            var farthest = first, distance = 0.0
            for index in (first + 1)..<last {
                let px = (route[index].longitude - start.longitude) * metersPerLongitude
                let py = (route[index].latitude - start.latitude) * 110_574
                let fraction = lengthSquared > 0 ? max(0, min(1, (px * dx + py * dy) / lengthSquared)) : 0
                let offset = hypot(px - fraction * dx, py - fraction * dy)
                if offset > distance { farthest = index; distance = offset }
            }
            guard distance > tolerance else { continue }
            keep[farthest] = true
            ranges.append((first, farthest))
            ranges.append((farthest, last))
        }
        return route.indices.filter { keep[$0] }.map { route[$0] }
    }

    nonisolated private static func sampled(_ route: [Coordinate], maxStep: Double) -> [Coordinate] {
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
}

private actor RoadDataLocalCache {
    static let shared = RoadDataLocalCache()
    private let expiration: TimeInterval = 86_400

    func snapshot(for key: String) -> RoadDataSnapshot? {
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

    private func fileURL(for key: String) -> URL? {
        guard let root = FileManager.default.urls(for: .applicationSupportDirectory,
                                                  in: .userDomainMask).first else { return nil }
        return root.appendingPathComponent("NaviAstra/RoadData", isDirectory: true)
            .appendingPathComponent("osm-\(key).json")
    }
}

nonisolated enum RoadDataError: LocalizedError {
    case invalidRoute
    case unavailable
    case invalidResponse
    case server(Int)

    var errorDescription: String? {
        switch self {
        case .invalidRoute: "Nie ma geometrii trasy do pobrania danych drogowych."
        case .unavailable: "Usługa OpenStreetMap jest chwilowo niedostępna."
        case .invalidResponse: "Usługa OpenStreetMap zwróciła nieprawidłowe dane."
        case .server(let status): "Usługa OpenStreetMap zwróciła błąd HTTP \(status)."
        }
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
