import Foundation

/// Converts an Overpass response into road data. A long route returns thousands of
/// roads and signs, so every caller has to run this outside the main actor.
nonisolated enum OverpassRoadParser {
    static func decode(_ data: Data) throws -> [OverpassRoadElement] {
        let response: OverpassRoadResponse
        do { response = try JSONDecoder().decode(OverpassRoadResponse.self, from: data) }
        catch { throw RoadDataError.invalidResponse }
        guard response.remark == nil else { throw RoadDataError.unavailable }
        return response.elements
    }

    static func speedSegments(from elements: [OverpassRoadElement]) -> [OSMRoadSpeedSegment] {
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

    static func roadSegments(from elements: [OverpassRoadElement]) -> [OSMRoadSpeedSegment] {
        elements.compactMap { element in
            guard element.type == "way", let tags = element.tags, tags["highway"] != nil,
                  let geometry = element.geometry, geometry.count > 1 else { return nil }
            return OSMRoadSpeedSegment(id: element.id, coordinates: geometry.map(\.coordinate), tags: tags)
        }
    }

    static func alerts(from elements: [OverpassRoadElement]) -> [RoadSafetyAlert] {
        var unique: [String: RoadSafetyAlert] = [:]
        let ways = OverpassRoadIndex(elements.filter { $0.type == "way" && $0.tags?["highway"] != nil })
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
                let directedNode = OverpassRoadElement(type: element.type, id: element.id, lat: element.lat,
                    lon: element.lon, tags: signTags, geometry: element.geometry, members: element.members,
                    nodes: element.nodes)
                let alert = RoadSafetyAlert(id: "osm-sign-\(direction)\(element.id)", type: sign.type,
                                            coordinate: coordinate, source: .openStreetMap,
                                            speedLimitKph: sign.speedLimit, signCode: sign.code,
                                            signValue: sign.value,
                                            hasDirectionalSignTag: tags["traffic_sign:forward"] != nil
                                                || tags["traffic_sign:backward"] != nil,
                                            signRouteContext: signContext(for: directedNode, ways: ways))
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
        let roads = roadSegments(from: elements)
        for (id, var alert) in unique {
            if (id.contains("-node-") || id.hasPrefix("osm-sign-") || id.hasPrefix("osm-node-")
                || id.hasPrefix("osm-crossing-")),
               let nodeID = Int64(id.split(separator: "-").last ?? ""), let node = nodes[nodeID] {
                if alert.type == .railwayCrossing {
                    alert.signRouteContext = RoadAlertRoadResolver.context(at: alert.coordinate, roads: roads,
                                                                          requireDirection: false)
                } else {
                    alert.signRouteContext = alert.signRouteContext ?? signContext(for: node, ways: ways)
                }
            } else if alert.type.isEnforcement, alert.enforcementApproach != nil,
                      alert.enforcementExit != nil {
                alert.signRouteContext = RoadAlertRoadResolver.context(at: alert.routeAnchor ?? alert.coordinate,
                                                                       roads: roads, requireDirection: false)
            } else if alert.signSource == .inferredFromRoadRestriction,
                      let wayID = Int64(id.split(separator: "-").last ?? ""),
                      let way = ways.way(wayID), let points = way.geometry {
                alert.signRouteContext = RoadSignRouteContext(road: points.map(\.coordinate),
                                                               forward: nil, travelBearing: nil, roadID: way.id)
            }
            unique[id] = alert
        }
        return Array(unique.values)
    }

    private static func signContext(for node: OverpassRoadElement, ways: OverpassRoadIndex) -> RoadSignRouteContext? {
        guard let lat = node.lat, let lon = node.lon, let tags = node.tags else { return nil }
        let point = Coordinate(latitude: lat, longitude: lon)
        let candidates = ways.candidates(for: node.id, near: point).compactMap { way -> (OverpassRoadElement, Double)? in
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

    private static func trafficSign(from tags: [String: String])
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

    private static func directionalSignTags(_ tags: [String: String]) -> [(String, [String: String])] {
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

    private static func metricSignValue(_ rawValue: String?, unit: String) -> String? {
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

/// Finds the roads next to a sign without scanning the whole corridor for every sign.
nonisolated struct OverpassRoadIndex {
    private nonisolated struct Bounds {
        var south = Double.infinity, west = Double.infinity
        var north = -Double.infinity, east = -Double.infinity

        init(_ points: [OverpassRoadPoint]) {
            for point in points {
                south = min(south, point.lat); north = max(north, point.lat)
                west = min(west, point.lon); east = max(east, point.lon)
            }
        }

        /// The margin exceeds the 10 m matching limit at every inhabited latitude.
        func contains(_ point: Coordinate, margin: Double = 0.001) -> Bool {
            point.latitude >= south - margin && point.latitude <= north + margin
                && point.longitude >= west - margin && point.longitude <= east + margin
        }
    }

    private let ways: [OverpassRoadElement]
    private let bounds: [Bounds]
    private let indicesByNode: [Int64: [Int]]
    private let indexByID: [Int64: Int]

    init(_ ways: [OverpassRoadElement]) {
        self.ways = ways
        bounds = ways.map { Bounds($0.geometry ?? []) }
        var indicesByNode: [Int64: [Int]] = [:]
        var indexByID: [Int64: Int] = [:]
        for (index, way) in ways.enumerated() {
            if indexByID[way.id] == nil { indexByID[way.id] = index }
            // A closed way repeats its first node; it is still a single candidate.
            for node in Set(way.nodes ?? []) { indicesByNode[node, default: []].append(index) }
        }
        self.indicesByNode = indicesByNode
        self.indexByID = indexByID
    }

    func way(_ id: Int64) -> OverpassRoadElement? { indexByID[id].map { ways[$0] } }

    /// Roads that contain the node, or every road close enough to be matched to it.
    func candidates(for node: Int64, near point: Coordinate) -> [OverpassRoadElement] {
        if let attached = indicesByNode[node] { return attached.map { ways[$0] } }
        return ways.indices.filter { bounds[$0].contains(point) }.map { ways[$0] }
    }
}

nonisolated struct OverpassRoadResponse: Decodable {
    let elements: [OverpassRoadElement]
    let remark: String?
}

nonisolated struct OverpassRoadElement: Decodable {
    let type: String
    let id: Int64
    let lat: Double?
    let lon: Double?
    let tags: [String: String]?
    let geometry: [OverpassRoadPoint]?
    let members: [OverpassRoadMember]?
    let nodes: [Int64]?
}

nonisolated struct OverpassRoadPoint: Decodable {
    let lat: Double
    let lon: Double

    var coordinate: Coordinate { Coordinate(latitude: lat, longitude: lon) }
}

nonisolated struct OverpassRoadMember: Decodable {
    let type: String?
    let ref: Int64?
    var osmID: String? {
        guard let type, let ref else { return nil }
        return "osm-\(type)-\(ref)"
    }
    let role: String
    let lat: Double?
    let lon: Double?
    let geometry: [OverpassRoadPoint]?

    var coordinate: Coordinate? {
        if let lat, let lon { return Coordinate(latitude: lat, longitude: lon) }
        return geometry?.first?.coordinate
    }
}
