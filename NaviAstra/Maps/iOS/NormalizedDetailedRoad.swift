import Foundation

nonisolated enum RoadDirectionality: String, Sendable {
    case twoWay, oneWayForward, oneWayBackward, reversible, unknown
}
nonisolated enum RoadGeometryConfidence: String, Sendable {
    /// Complete dimensional attributes, not a claim of survey-grade geometry.
    case exact, derived, estimated, invalid
}
nonisolated enum RoadLaneDirection: String, Sendable { case forward, backward, bothWays, unknown }
nonisolated enum RoadRenderLevel: String, Sendable { case underground, ground, elevated }

nonisolated struct NormalizedDetailedRoad: Sendable {
    struct Lane: Sendable {
        let direction: RoadLaneDirection
        let ordinal: Int
        var startWidth: Double
        var endWidth: Double
        var turns: [String]
        func width(at fraction: Double) -> Double { startWidth + (endWidth - startWidth) * fraction }
    }
    let id: Int64
    let points: [DetailedRoad.Point]
    let roadClass: String
    let directionality: RoadDirectionality
    let confidence: RoadGeometryConfidence
    let renderLevel: RoadRenderLevel
    let layer: Int
    let bridge: Bool
    let covered: Bool
    let marked: Bool
    /// Physical order from left to right when looking along the OSM geometry.
    let lanes: [Lane]
    let startWidth: Double
    let endWidth: Double
    let startCenterOffset: Double
    let endCenterOffset: Double
    let nodeIDs: [Int64]?
    let identity: String?
    let roundabout: Bool

    func width(at fraction: Double) -> Double { startWidth + (endWidth - startWidth) * fraction }
    func centerOffset(at fraction: Double) -> Double {
        startCenterOffset + (endCenterOffset - startCenterOffset) * fraction
    }
    func boundaryOffset(after lane: Int, at fraction: Double) -> Double {
        lanes.reduce(0) { $0 + $1.width(at: fraction) } / 2
            - lanes.prefix(lane).reduce(0) { $0 + $1.width(at: fraction) } + centerOffset(at: fraction)
    }
    /// Linia między sąsiednimi pasami. Oś z co najmniej dwoma pasami po obu stronach jest podwójna.
    func boundaryKind(after lane: Int) -> DetailedRoadGraphic.Kind {
        let a = lanes[lane - 1].direction, b = lanes[lane].direction
        if a == .bothWays || b == .bothWays { return .sharedBoundary }
        guard a != b, a != .unknown, b != .unknown else { return .separator }
        return min(lanes.filter { $0.direction == a }.count, lanes.filter { $0.direction == b }.count) >= 2 ? .divider : .center
    }
    func laneCenter(_ lane: Int, at fraction: Double) -> Double {
        boundaryOffset(after: lane, at: fraction) - lanes[lane].width(at: fraction) / 2
    }
}

/// Liczba pasów i ich kierunki z tagów OSM, w kolejności od najpewniejszego źródła:
/// `lanes:forward/backward`, `lanes`, liczba pól `turn:lanes` i `width:lanes`, na końcu klasa drogi.
/// Dane sprzeczne albo nieczytelne dają samą nawierzchnię, a nie zgadywany podział.
nonisolated struct RoadLaneCounts: Equatable, Sendable {
    var forward = 0
    var backward = 0
    var shared = 0
    /// Znana liczba pasów bez pewnego podziału na kierunki.
    var undirected = 0
    /// Szerokość pasa dla podziału przyjętego z klasy drogi, żeby nie poszerzać jezdni.
    var assumedLaneWidth: Double?

    private static let countKeys = ["lanes", "lanes:forward", "lanes:backward", "lanes:both_ways"]
    /// Drogi, na których brak tagu niemal zawsze oznacza po jednym pasie w każdą stronę i linię w osi.
    private static let markedClasses: Set<String> = ["trunk", "primary", "secondary"]
    private static let unpaved: Set<String> = ["unpaved", "gravel", "fine_gravel", "compacted", "dirt", "earth",
                                               "ground", "grass", "mud", "sand", "pebblestone", "wood"]

    init(tags: [String: String], roadClass: String, directionality: RoadDirectionality) {
        func number(_ key: String) -> Int? {
            tags[key].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }.flatMap { (0...12).contains($0) ? $0 : nil }
        }
        guard Self.countKeys.allSatisfy({ tags[$0] == nil || number($0) != nil }), number("lanes") != 0 else { return }
        /// Pasy opisane pojedynczo też mówią, ile ich jest. Rozbieżne opisy nie dają liczby.
        func described(_ suffix: String) -> Int? {
            let found = Set(["turn:lanes", "width:lanes"].compactMap { tags[$0 + suffix] }
                .map { $0.components(separatedBy: "|").count })
            return found.count == 1 ? found.first.flatMap { (1...12).contains($0) ? $0 : nil } : nil
        }
        let total = number("lanes"), both = number("lanes:both_ways") ?? 0

        switch directionality {
        case .oneWayForward, .oneWayBackward:
            let isForward = directionality == .oneWayForward
            let along = number(isForward ? "lanes:forward" : "lanes:backward")
            // Pas pod prąd, na przykład dla autobusów.
            let against = number(isForward ? "lanes:backward" : "lanes:forward") ?? 0
            guard both == 0 else { return }
            let count: Int
            if let along {
                guard total == nil || total == along + against else { return }
                count = along
            } else if let total {
                count = total - against
            } else if let described = described("") ?? described(isForward ? ":forward" : ":backward") {
                count = described
            } else if roadClass == "motorway" {
                count = 2
                assumedLaneWidth = 3.5
            } else { return }
            guard count > 0, count + against <= 12 else { assumedLaneWidth = nil; return }
            forward = isForward ? count : against
            backward = isForward ? against : count
        case .reversible, .unknown:
            undirected = total ?? 0
        case .twoWay:
            var ahead = number("lanes:forward"), opposite = number("lanes:backward")
            if ahead == nil, opposite == nil {
                ahead = described(":forward")
                opposite = described(":backward")
                if let total, let first = ahead, let second = opposite, first + second + both != total {
                    ahead = nil
                    opposite = nil
                }
            }
            if let total {
                // Znany jeden kierunek i suma wyznaczają drugi.
                if let known = ahead, opposite == nil { opposite = total - both - known }
                else if let known = opposite, ahead == nil { ahead = total - both - known }
                else if ahead == nil, opposite == nil, total - both >= 2, (total - both).isMultiple(of: 2) {
                    ahead = (total - both) / 2
                    opposite = ahead
                }
            }
            if let ahead, let opposite {
                let sum = ahead + opposite + both
                guard ahead >= 0, opposite >= 0, (1...12).contains(sum), total == nil || total == sum else { return }
                (forward, backward, shared) = (ahead, opposite, both)
            } else if let total {
                // Trzy pasy bez podziału mogą oznaczać 2+1 albo 1+2.
                undirected = total
            } else if ahead == nil, opposite == nil, both == 0, Self.markedClasses.contains(roadClass),
                      !Self.unpaved.contains(tags["surface"] ?? "") {
                (forward, backward) = (1, 1)
                assumedLaneWidth = roadClass == "trunk" ? 3.5 : 3.1
            }
        }
    }
}

/// Strict normalization is shared by the Overpass path and the future tile-generation contract.
nonisolated enum DetailedRoadNormalizer {
    private enum Invalid: Error { case attributes }
    private static let supportedTurns = DetailedRoadArrowGeometry.supportedTurns

    static func normalize(_ road: DetailedRoad) -> NormalizedDetailedRoad? {
        try? make(road)
    }

    private static func make(_ road: DetailedRoad) throws -> NormalizedDetailedRoad {
        let tags = road.tags
        guard road.points.count >= 2 else { throw Invalid.attributes }
        let roadClass = tags["highway"] ?? ""
        let directionality: RoadDirectionality
        if tags["oneway:conditional"] != nil { directionality = .reversible }
        else {
            switch tags["oneway"] {
            case "yes", "1", "true": directionality = .oneWayForward
            case "-1": directionality = .oneWayBackward
            case "no", "0", "false": directionality = .twoWay
            case "reversible", "alternating": directionality = .reversible
            case nil:
                directionality = roadClass == "motorway"
                    || ["roundabout", "circular"].contains(tags["junction"] ?? "") ? .oneWayForward : .twoWay
            default: directionality = .unknown
            }
        }
        let counts = RoadLaneCounts(tags: tags, roadClass: roadClass, directionality: directionality)
        let laneWidth = counts.assumedLaneWidth ?? (roadClass.hasPrefix("motorway") || roadClass.hasPrefix("trunk") ? 3.5 : 3.1)
        func group(_ count: Int, _ direction: RoadLaneDirection) -> [NormalizedDetailedRoad.Lane] {
            (0..<count).map { .init(direction: direction, ordinal: $0 + 1,
                                  startWidth: laneWidth, endWidth: laneWidth, turns: []) }
        }
        var lanes: [NormalizedDetailedRoad.Lane]
        if counts.undirected > 0 {
            lanes = group(counts.undirected, .unknown)
        } else {
            let f = group(counts.forward, .forward), b = Array(group(counts.backward, .backward).reversed())
            let s = group(counts.shared, .bothWays)
            lanes = tags["driving_side"] == "left" ? f + s + b : b + s + f
        }
        let completeDirections = !lanes.isEmpty && lanes.allSatisfy { $0.direction != .unknown }
        let uncertainExtras = tags.contains { key, value in
            (key.hasPrefix("cycleway") && (value.contains("lane") || value.contains("shared")))
                || key.hasPrefix("parking:") || (key.hasPrefix("shoulder") && value != "no")
        }

        // Per-lane widths retain physical ordering and may taper to zero at a way endpoint.
        var explicitWidths = !lanes.isEmpty
        for endpoint in ["start", "end"] where !lanes.isEmpty {
            let generic = try widths(tags["width:lanes:\(endpoint)"] ?? tags["width:lanes"], count: lanes.count, taper: true)
            if generic != nil && (tags.keys.contains { $0.hasPrefix("width:lanes:forward") || $0.hasPrefix("width:lanes:backward") || $0.hasPrefix("width:lanes:both_ways") }) {
                throw Invalid.attributes // Competing definitions are not silently repaired.
            }
            for index in lanes.indices {
                let lane = lanes[index]
                let suffix: String?
                switch lane.direction {
                case .forward: suffix = "forward"
                case .backward: suffix = "backward"
                case .bothWays: suffix = "both_ways"
                case .unknown: suffix = nil
                }
                var value: Double?
                if let generic {
                    // Unsuffixed lane attributes on a reverse one-way are ordered in the travel direction.
                    let ordinal = directionality == .oneWayBackward ? lanes.count - index - 1 : index
                    value = generic[ordinal]
                } else if let suffix {
                    let groupCount = lanes.filter { $0.direction == lane.direction }.count
                    let raw = tags["width:lanes:\(suffix):\(endpoint)"] ?? tags["width:lanes:\(suffix)"]
                    value = try widths(raw, count: groupCount, taper: true)?[lane.ordinal - 1]
                }
                if let value {
                    if endpoint == "start" { lanes[index].startWidth = value }
                    else { lanes[index].endWidth = value }
                } else { explicitWidths = false }
            }
        }
        for lane in lanes where lane.startWidth == 0 && lane.endWidth == 0 { _ = lane; throw Invalid.attributes }
        let measuredWidth = try dimension(tags["width"], range: 2...60)
        let estimatedWidth: Double
        switch roadClass {
        case "motorway": estimatedWidth = 7.4
        case "trunk": estimatedWidth = 7.1
        case "primary", "secondary": estimatedWidth = 6.5
        case "tertiary", "unclassified": estimatedWidth = 5.5
        case "residential", "living_street": estimatedWidth = 5
        default: estimatedWidth = 3.5
        }
        var confidence: RoadGeometryConfidence = lanes.isEmpty ? .estimated : .derived
        if !explicitWidths, let measuredWidth, completeDirections, !uncertainExtras,
           measuredWidth / Double(lanes.count) >= 2.2, measuredWidth / Double(lanes.count) <= 4.5,
           !tags.keys.contains(where: { $0.hasPrefix("width:lanes") }) {
            for index in lanes.indices {
                lanes[index].startWidth = measuredWidth / Double(lanes.count)
                lanes[index].endWidth = measuredWidth / Double(lanes.count)
            }
            explicitWidths = true
        }
        var startWidth = measuredWidth ?? (lanes.isEmpty ? estimatedWidth : lanes.reduce(0) { $0 + $1.startWidth } + (explicitWidths ? 0 : 0.4))
        var endWidth = measuredWidth ?? (lanes.isEmpty ? estimatedWidth : lanes.reduce(0) { $0 + $1.endWidth } + (explicitWidths ? 0 : 0.4))
        if explicitWidths, !lanes.isEmpty {
            guard startWidth + 0.05 >= lanes.reduce(0, { $0 + $1.startWidth }),
                  endWidth + 0.05 >= lanes.reduce(0, { $0 + $1.endWidth }) else { throw Invalid.attributes }
        } else if lanes.reduce(0, { $0 + $1.startWidth }) > startWidth + 0.05
                    || lanes.reduce(0, { $0 + $1.endWidth }) > endWidth + 0.05 {
            // A measured carriageway narrower than the heuristic lane stack cannot be divided reliably.
            lanes = []
            confidence = .estimated
        }
        if lanes.isEmpty { startWidth = measuredWidth ?? estimatedWidth; endWidth = startWidth }
        guard startWidth >= 0, endWidth >= 0, max(startWidth, endWidth) > 0,
              startWidth <= 60, endWidth <= 60 else { throw Invalid.attributes }
        if explicitWidths, completeDirections, !uncertainExtras { confidence = .exact }
        if directionality == .reversible || directionality == .unknown || tags["lanes:conditional"] != nil {
            confidence = .estimated
        }
        // A bad turn string removes arrows for the complete directional group, never just its bad token.
        for direction in [RoadLaneDirection.forward, .backward, .bothWays] {
            let indices = lanes.indices.filter { lanes[$0].direction == direction }
            guard !indices.isEmpty else { continue }
            let suffix = direction == .bothWays ? "both_ways" : direction.rawValue
            let specific = tags["turn:lanes:\(suffix)"]
            let oneWay = directionality == .oneWayForward || directionality == .oneWayBackward
            let generic = oneWay ? tags["turn:lanes"] : nil
            guard generic == nil || specific == nil || generic == specific,
                  let turns = turns(specific ?? generic, count: indices.count) else { continue }
            for index in indices { lanes[index].turns = turns[lanes[index].ordinal - 1] }
        }

        let placement = try placementOffsets(tags, lanes: lanes, directionality: directionality)
        let tunnel = tags["tunnel"].map { !["no", "0", "false"].contains($0) } ?? false
        let underground = tunnel || tags["location"] == "underground"
        let bridge = tags["bridge"].map { !["no", "0", "false"].contains($0) } ?? false
        let covered = tags["covered"].map { !["no", "0", "false"].contains($0) } ?? false
        let layer: Int
        if let raw = tags["layer"] {
            guard let value = Int(raw), (-3...5).contains(value) else { throw Invalid.attributes }
            layer = value
        } else { layer = bridge ? 1 : (underground ? -1 : 0) }
        // Layer controls order; it never implies a bridge or tunnel by itself.
        let renderLevel: RoadRenderLevel = underground ? .underground : (bridge ? .elevated : .ground)
        return NormalizedDetailedRoad(id: road.id, points: road.points, roadClass: roadClass,
            directionality: directionality, confidence: confidence, renderLevel: renderLevel,
            layer: layer, bridge: bridge, covered: covered, marked: tags["lane_markings"] != "no",
            lanes: lanes, startWidth: startWidth, endWidth: endWidth,
            startCenterOffset: placement.0, endCenterOffset: placement.1,
            nodeIDs: road.nodeIDs, identity: tags["ref"] ?? tags["name"],
            roundabout: tags["junction"] == "roundabout" || tags["junction"] == "circular")
    }

    private static func dimension(_ raw: String?, range: ClosedRange<Double>) throws -> Double? {
        guard let raw else { return nil }
        var text = raw.trimmingCharacters(in: .whitespaces).lowercased()
        let factor: Double
        if text.hasSuffix(" ft") { factor = 0.3048; text = String(text.dropLast(3)) }
        else { factor = 1; if text.hasSuffix(" m") { text = String(text.dropLast(2)) } }
        guard let number = Double(text.replacingOccurrences(of: ",", with: ".")), number.isFinite,
              range.contains(number * factor) else { throw Invalid.attributes }
        return number * factor
    }
    private static func widths(_ raw: String?, count: Int, taper: Bool) throws -> [Double?]? {
        guard let raw else { return nil }
        let fields = raw.components(separatedBy: "|")
        guard count > 0, fields.count == count else { throw Invalid.attributes }
        return try fields.map { $0.isEmpty ? nil : try dimension($0, range: (taper ? 0 : 1.5)...6) }
    }
    private static func turns(_ raw: String?, count: Int) -> [[String]]? {
        guard let raw else { return nil }
        let fields = raw.components(separatedBy: "|")
        guard fields.count == count else { return nil }
        var result: [[String]] = []
        for field in fields {
            if field.isEmpty || field == "none" { result.append([]); continue }
            let values = field.components(separatedBy: ";")
            guard values.allSatisfy({ supportedTurns.contains($0) }), Set(values).count == values.count else { return nil }
            result.append(values.sorted())
        }
        return result
    }

    private static func placementOffsets(_ tags: [String: String], lanes: [NormalizedDetailedRoad.Lane],
                                         directionality: RoadDirectionality) throws -> (Double, Double) {
        let keys = ["placement", "placement:forward", "placement:backward"]
        var offsets: [Double] = []
        for endpoint in ["start", "end"] {
            var candidates: [Double] = []
            let widths = lanes.map { endpoint == "start" ? $0.startWidth : $0.endWidth }
            for key in keys {
                let raw = tags["\(key):\(endpoint)"] ?? tags[key]
                guard let raw else { continue }
                if raw == "transition" { throw Invalid.attributes } // No safe neighbor topology is available yet.
                if raw == "center" { candidates.append(0); continue }
                let parts = raw.components(separatedBy: ":")
                guard parts.count == 2, let number = Int(parts[1]), number >= 1,
                      ["middle_of", "left_of", "right_of"].contains(parts[0]) else { throw Invalid.attributes }
                let index: Int
                let sign: Double
                if key == "placement" {
                    guard directionality == .oneWayForward || directionality == .oneWayBackward,
                          number <= lanes.count else { throw Invalid.attributes }
                    index = number - 1 // Generic placement numbers lanes along the OSM way, also for oneway=-1.
                    sign = 1
                } else {
                    let direction: RoadLaneDirection = key.hasSuffix("backward") ? .backward : .forward
                    guard let found = lanes.indices.first(where: { lanes[$0].direction == direction && lanes[$0].ordinal == number }) else {
                        throw Invalid.attributes
                    }
                    index = found; sign = direction == .backward ? -1 : 1
                }
                var offset = widths.reduce(0, +) / 2 - widths.prefix(index).reduce(0, +) - widths[index] / 2
                if parts[0] == "left_of" { offset += sign * widths[index] / 2 }
                if parts[0] == "right_of" { offset -= sign * widths[index] / 2 }
                candidates.append(-offset)
            }
            if let first = candidates.first {
                guard candidates.allSatisfy({ abs($0 - first) < 0.1 }) else { throw Invalid.attributes }
                offsets.append(first)
            } else { offsets.append(0) }
        }
        return (offsets[0], offsets[1])
    }
}
