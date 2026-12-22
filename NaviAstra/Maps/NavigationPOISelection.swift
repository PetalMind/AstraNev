import Foundation

/// Driving situation used to decide which places deserve the driver's attention.
struct NavigationPOIFocus: Sendable {
    struct Turn: Sendable {
        let id: Int
        let coordinate: Coordinate
        let distance: Double
    }

    /// Missing only after arrival, when the finished route is already released.
    var geometry: RouteProgressGeometry?
    var traveled: Double
    var speed: Double
    /// Motorway or one-way trunk road: places across the median cannot be reached.
    var separatedCarriageway: Bool
    var turn: Turn?
    var destination: Coordinate?
    var arrived: Bool
    /// The driver moved the map or opened the route overview.
    var exploring: Bool
    var energyCategories: Set<MapPOICategory>

    var remaining: Double {
        if arrived { return 0 }
        return geometry.map { max(0, $0.length - traveled) } ?? .infinity
    }
}

struct NavigationPOICandidate: Sendable {
    let id: String
    let coordinate: Coordinate
    let category: MapPOICategory
    /// Lower is easier to recognize from the road; nil is not a landmark.
    let landmarkTier: Int?
    var hasRestrictedAccess = false
}

enum NavigationPOIRole: Sendable { case landmark, arrival, service }

/// Chooses a few places for active driving instead of every tile POI in the route corridor.
/// Selection never proves access; the router resolves the entrance when a stop is added.
struct NavigationPOISelector: Sendable {
    static let landmarkCategories: Set<MapPOICategory> = [.fuel, .food, .shopping, .health, .attractions, .lodging]
    static let arrivalDistance = 1_500.0
    static let arrivalRadius = 400.0

    private var shown: Set<String> = []

    mutating func reset() { shown.removeAll() }

    mutating func select(_ candidates: [NavigationPOICandidate],
                         focus: NavigationPOIFocus) -> [(id: String, role: NavigationPOIRole)] {
        var result: [(id: String, role: NavigationPOIRole)] = []
        var accepted: [NavigationPOICandidate] = []
        let limit = focus.exploring ? 12 : (focus.separatedCarriageway || focus.speed >= 25 ? 3 : 4)
        let nearbyTurn = focus.turn.flatMap { turn in
            !focus.exploring && !focus.arrived && turn.distance <= max(300, focus.speed * 12) ? turn : nil
        }

        func accept(_ candidate: NavigationPOICandidate, as role: NavigationPOIRole,
                    categoryLimit: Int, spacing: Double) {
            guard result.count < limit, !accepted.contains(where: { $0.id == candidate.id }) else { return }
            let peers = accepted.filter { $0.category == candidate.category }
            guard peers.count < categoryLimit,
                  !peers.contains(where: { $0.coordinate.distance(to: candidate.coordinate) < spacing }) else { return }
            accepted.append(candidate)
            result.append((candidate.id, role))
        }

        // The destination marker already occupies this place.
        let available = candidates.filter { candidate in
            focus.destination.map { $0.distance(to: candidate.coordinate) >= 25 } ?? true
        }

        if let turn = nearbyTurn, !focus.separatedCarriageway {
            var landmarks: [(candidate: NavigationPOICandidate, tier: Int, distance: Double)] = []
            for candidate in available {
                let distance = candidate.coordinate.distance(to: turn.coordinate)
                if let tier = candidate.landmarkTier, distance <= 60 { landmarks.append((candidate, tier, distance)) }
            }
            let landmark = landmarks.min {
                // Late tiles must not replace a reference point the driver already uses.
                let left = shown.contains(Self.landmarkKey($0.candidate.id, turn: turn.id))
                let right = shown.contains(Self.landmarkKey($1.candidate.id, turn: turn.id))
                if left != right { return left }
                if $0.tier != $1.tier { return $0.tier < $1.tier }
                if $0.distance != $1.distance { return $0.distance < $1.distance }
                return $0.candidate.id < $1.candidate.id
            }
            if let landmark { accept(landmark.candidate, as: .landmark, categoryLimit: 1, spacing: 0) }
        }

        if let destination = focus.destination, focus.remaining <= Self.arrivalDistance || focus.exploring {
            let wantsCharging = focus.energyCategories.contains(.charging)
            var arrival: [(candidate: NavigationPOICandidate, distance: Double)] = []
            for candidate in available where !candidate.hasRestrictedAccess {
                guard candidate.category == .parking || (candidate.category == .charging && wantsCharging) else { continue }
                let distance = candidate.coordinate.distance(to: destination)
                if distance <= Self.arrivalRadius { arrival.append((candidate, distance)) }
            }
            arrival.sort { $0.distance == $1.distance ? $0.candidate.id < $1.candidate.id : $0.distance < $1.distance }
            for item in arrival {
                accept(item.candidate, as: .arrival,
                       categoryLimit: item.candidate.category == .parking ? 3 : 1, spacing: 40)
            }
        }

        if let geometry = focus.geometry, !focus.arrived {
            // City parking matters at the destination; along a motorway it marks a rest area.
            let categories = focus.energyCategories.union(focus.separatedCarriageway ? [.parking] : [])
            let horizon = focus.exploring ? 20_000 : min(4_000, max(1_000, focus.speed * 90))
            let corridor = focus.separatedCarriageway ? 200.0 : 80.0
            var services: [(candidate: NavigationPOICandidate, distance: Double)] = []
            for candidate in available where categories.contains(candidate.category) && !candidate.hasRestrictedAccess {
                // Leave the junction itself readable; its reference point was selected above.
                if let turn = nearbyTurn, candidate.coordinate.distance(to: turn.coordinate) < 35 { continue }
                // Slowing down shortens the horizon without removing a place already in view.
                let reach = focus.traveled + (shown.contains(candidate.id) ? max(horizon, 4_000) : horizon)
                let positions = geometry.projections(near: candidate.coordinate, within: corridor)
                    .filter { $0.alongRoute >= focus.traveled && $0.alongRoute <= reach }
                guard let position = positions.min(by: { $0.distanceFromRoute < $1.distanceFromRoute }) else { continue }
                if focus.separatedCarriageway,
                   !Self.isOnDrivingSide(candidate.coordinate, of: position, route: geometry.coordinates) { continue }
                services.append((candidate, position.alongRoute - focus.traveled))
            }
            services.sort {
                // A passed place must not let its neighbor push out another one already in view.
                let left = shown.contains($0.candidate.id), right = shown.contains($1.candidate.id)
                if left != right { return left }
                if $0.distance != $1.distance { return $0.distance < $1.distance }
                return $0.candidate.id < $1.candidate.id
            }
            for service in services {
                accept(service.candidate, as: .service, categoryLimit: focus.exploring ? 6 : 2, spacing: 120)
            }
        }

        shown = Set(result.map { item in
            item.role == .landmark ? Self.landmarkKey(item.id, turn: focus.turn?.id ?? 0) : item.id
        })
        return result
    }

    private static func landmarkKey(_ id: String, turn: Int) -> String { "\(turn)|\(id)" }

    static func hasSeparatedCarriageway(tags: [String: String]?, speedLimitKph: Int?) -> Bool {
        guard let tags, let highway = tags["highway"] else { return (speedLimitKph ?? 0) >= 120 }
        return highway == "motorway"
            || (tags["oneway"] == "yes" && (highway == "trunk" || tags["motorroad"] == "yes"))
    }

    /// Lower values are large or widely recognized objects visible from a car.
    static func landmarkTier(category: String, isNamed: Bool, isBranded: Bool) -> Int? {
        guard isNamed || isBranded else { return nil }
        switch category {
        case "fuel", "supermarket", "mall", "department_store", "hospital", "castle", "palace",
             "museum", "stadium", "cathedral": return 0
        case "fast_food", "hotel", "theatre", "theater", "monument", "doityourself": return isBranded ? 0 : 1
        case "restaurant", "cafe", "convenience": return isBranded ? 1 : 2
        default: return nil
        }
    }

    private static func isOnDrivingSide(_ coordinate: Coordinate, of position: RouteProjection,
                                        route: [Coordinate]) -> Bool {
        guard position.distanceFromRoute > 15, route.indices.contains(position.segment + 1) else { return true }
        // Skip the rule around left-driving Great Britain and Ireland.
        if (49.8...61).contains(coordinate.latitude), (-11...1.8).contains(coordinate.longitude) { return true }
        let start = route[position.segment], end = route[position.segment + 1]
        let scale = cos(coordinate.latitude * .pi / 180)
        let cross = (end.longitude - start.longitude) * scale * (coordinate.latitude - start.latitude)
            - (end.latitude - start.latitude) * (coordinate.longitude - start.longitude) * scale
        return cross <= 0
    }
}

extension MapSettings {
    /// A disabled category stays hidden even when the place could describe a turn.
    var presentedPOICategories: Set<MapPOICategory> {
        guard overlays.poi, context == .driving else { return visiblePOICategories }
        return visiblePOICategories.union(poiCategories.intersection(NavigationPOISelector.landmarkCategories))
    }
}
