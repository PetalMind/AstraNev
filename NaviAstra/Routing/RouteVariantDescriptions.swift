import Foundation

/// Presentation only: compares the currently available options without changing their order or ETA.
enum RouteVariantDescriptions {
    enum Trait: String, Identifiable {
        case fastest, shortest, comfortable, balanced, leastWalking, fewestTransfers, earliestArrival

        var id: Self { self }

        var title: String {
            switch self {
            case .fastest: "Najszybszy"
            case .shortest: "Najkrótszy"
            case .comfortable: "Najwygodniejszy"
            case .balanced: "Zrównoważony"
            case .leastWalking: "Najmniej pieszo"
            case .fewestTransfers: "Najmniej przesiadek"
            case .earliestArrival: "Najwcześniej u celu"
            }
        }
    }

    struct Description {
        var traits: [Trait] = []
        /// Różnica względem najszybszego wariantu, na przykład „5 min dłużej · 5 km dalej”. Pusta, gdy nie ma czego porównać.
        var explanation = ""

        var title: String { traits.map(\.title).joined(separator: " · ") }

        var compactTitle: String {
            traits.prefix(2).map(\.title).joined(separator: " · ")
        }
    }

    static func describe(_ options: [NavigationRoute], mode: TransportMode, at date: Date = Date()) -> [UUID: Description] {
        var seen = Set<UUID>()
        let routes = options.filter { seen.insert($0.id).inserted }
        var result = Dictionary(uniqueKeysWithValues: routes.map { ($0.id, Description()) })
        guard routes.count > 1 else { return result }

        // Require comparable data for every option. Ties receive the same description;
        // neither provider order nor the selected route breaks a tie.
        func award(_ trait: Trait, values: [Double?], minimumSpread: Double,
                   allowsExcludedCandidates: Bool = false) {
            guard values.count == routes.count else { return }
            let present = values.compactMap { $0 }
            let known = present.filter { $0.isFinite && $0 >= 0 }
            let comparable = allowsExcludedCandidates
                ? present.count == routes.count && present.allSatisfy { !$0.isNaN && $0 >= 0 }
                : known.count == routes.count
            guard comparable, let best = known.min(), let worst = present.max(),
                  worst - best >= minimumSpread else { return }
            for index in routes.indices where abs((values[index] ?? .infinity) - best) <= 0.000_001 {
                result[routes[index].id]?.traits.append(trait)
            }
        }

        award(.fastest, values: routes.map { $0.previewTravelTime(at: date) }, minimumSpread: 1)
        award(.shortest, values: routes.map { $0.distance }, minimumSpread: 1)

        if mode == .transit {
            award(.fewestTransfers, values: routes.map { $0.journey.map { Double($0.transferCount) } },
                  minimumSpread: 1)
            let walking: [Double?] = routes.map { route in
                guard let journey = route.journey, !journey.legs.isEmpty else { return nil }
                let durations = journey.legs.filter { $0.mode.uppercased() == "WALK" }.map(\.plannedWalkingDuration)
                guard durations.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
                return durations.reduce(0, +)
            }
            award(.leastWalking, values: walking, minimumSpread: 60)
            award(.earliestArrival, values: routes.map { $0.journey?.arrival.timeIntervalSince1970 },
                  minimumSpread: 60)
            let comfort: [Double?] = routes.indices.map { index in
                guard let journey = routes[index].journey, let walk = walking[index],
                      journey.transferCount >= 0,
                      journey.waitingDuration.isFinite, journey.waitingDuration >= 0,
                      routes[index].previewTravelTime(at: date).isFinite, routes[index].previewTravelTime(at: date) >= 0 else { return nil }
                return Double(journey.transferCount) * 720 + walk * 1.9
                    + journey.waitingDuration * 0.15 + routes[index].previewTravelTime(at: date) * 0.45
            }
            award(.comfortable, values: comfort, minimumSpread: 1)
        } else if mode == .car {
            // Use the existing ranking weights with the same times shown on the cards.
            // No geometry reconstruction, selected-route traffic or personalized ordering is needed.
            let scores = routes.map { route in
                let surfaceKnown = !route.maneuvers.isEmpty && route.maneuvers.allSatisfy {
                    guard let rough = $0.information?.rough else { return false }
                    return !rough || ($0.information?.distanceMeters.map { $0.isFinite && $0 >= 0 } ?? false)
                }
                let surfaceCost = surfaceKnown ? route.maneuvers.reduce(0.0) {
                    $0 + ($1.information?.rough == true ? ($1.information?.distanceMeters ?? 0) / 1_000 * 30 : 0)
                } : nil
                return RouteScore(travelTime: route.previewTravelTime(at: date), distance: route.distance,
                    trafficDelay: nil,
                    maneuverCost: route.maneuvers.reduce(0) { $0 + RouteScoringEngine.maneuverCost($1.kind) },
                    roadQualityCost: surfaceCost, reliabilityCost: nil, tollCost: nil,
                    hasManeuverData: !route.maneuvers.isEmpty)
            }
            if scores.allSatisfy({ $0.hasManeuverData && $0.travelTime.isFinite && $0.travelTime >= 0
                && $0.distance.isFinite && $0.distance >= 0 }) {
                let surfaceKnown = scores.allSatisfy { $0.roadQualityCost != nil }
                let comfortCosts = scores.map { $0.maneuverCost + (surfaceKnown ? $0.roadQualityCost ?? 0 : 0) }
                if let best = comfortCosts.min(), let worst = comfortCosts.max(), worst > best {
                    award(.comfortable,
                          values: RouteScoringEngine.rankingValues(scores, preference: .comfortable).map { Optional($0) },
                          minimumSpread: 1,
                          allowsExcludedCandidates: true)
                }
                award(.balanced,
                      values: RouteScoringEngine.rankingValues(scores, preference: .balanced).map { Optional($0) },
                      minimumSpread: 1,
                      allowsExcludedCandidates: true)
            }
        }

        // Explain convenience first when a route also happens to be fastest/shortest.
        let displayOrder: [Trait] = [.fastest, .comfortable, .fewestTransfers, .leastWalking,
                                     .shortest, .earliestArrival, .balanced]
        let fastest = routes.filter { $0.previewTravelTime(at: date).isFinite && $0.previewTravelTime(at: date) >= 0 }
            .min { $0.previewTravelTime(at: date) == $1.previewTravelTime(at: date)
                ? $0.distance < $1.distance : $0.previewTravelTime(at: date) < $1.previewTravelTime(at: date) }
        for route in routes {
            guard var description = result[route.id] else { continue }
            description.traits = displayOrder.filter(description.traits.contains)
            if mode != .transit, let fastest { description.explanation = comparison(route, against: fastest, at: date, mode: mode) }
            result[route.id] = description
        }
        return result
    }

    private static func comparison(_ route: NavigationRoute, against reference: NavigationRoute,
                                   at date: Date, mode: TransportMode) -> String {
        guard route.id != reference.id else { return "" }
        var differences: [String] = []
        let extraTime = route.previewTravelTime(at: date) - reference.previewTravelTime(at: date)
        if extraTime.isFinite {
            let minutes = Int((extraTime / 60).rounded())
            differences.append(minutes > 0 ? TravelDurationFormatter.string(minutes: minutes) + " dłużej" : "podobny czas")
        }
        let extraDistance = route.distance - reference.distance
        if extraDistance.isFinite, abs(extraDistance) >= 100 {
            let kilometres = (abs(extraDistance) / 1_000).formatted(
                .number.locale(Locale(identifier: "pl_PL")).precision(.fractionLength(0...1)))
            differences.append(kilometres + " km " + (extraDistance > 0 ? "dalej" : "krócej"))
        }
        if mode == .car, !route.maneuvers.isEmpty, !reference.maneuvers.isEmpty {
            let turns = route.maneuvers.filter { RouteScoringEngine.maneuverCost($0.kind) > 0 }.count
            let referenceTurns = reference.maneuvers.filter { RouteScoringEngine.maneuverCost($0.kind) > 0 }.count
            // Jeden zakręt mniej lub więcej nie zmienia wyboru.
            if abs(turns - referenceTurns) >= 3 { differences.append(turns < referenceTurns ? "mniej skrętów" : "więcej skrętów") }
        }
        return differences.joined(separator: " · ")
    }
}
