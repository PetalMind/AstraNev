import Foundation

/// Odcinki, na których wariant biegnie inaczej niż prowadzona trasa. Położenie jest liczone
/// wzdłuż prowadzonej trasy, więc od razu wiadomo, czy do rozjazdu można jeszcze dojechać.
nonisolated struct RouteFork: Equatable, Sendable {
    let start: Double
    let end: Double
    /// Miejsce etykiety, gdy na ekranie nie widać jeszcze wariantu.
    let labelCoordinate: Coordinate
    let labelPath: RouteLabelPath
    /// Różnica czasu do celu według silnika trasowania, liczona od rozjazdu. Bez danych o ruchu.
    var routerSeconds: Double?
    /// Różnica długości drogi do celu, liczona od rozjazdu. Ujemna, gdy wariant jest krótszy.
    var extraDistance: Double?
}

nonisolated enum RouteAlternativeForks {
    private static let step = 40.0
    private static let sharedDistance = 40.0
    /// Krótsze odstępstwo to zwykle druga jezdnia albo wysepka, a nie inna trasa.
    private static let minimumLength = 200.0
    /// Tyle kolejnych próbek na trasie oznacza powrót na nią, a nie samo skrzyżowanie.
    private static let rejoinSamples = 4

    static func forks(of alternative: NavigationRoute, from route: NavigationRoute) -> [RouteFork] {
        let base = RouteProgressGeometry(route)
        let other = RouteProgressGeometry(alternative)
        guard base.length > 0, other.length > 0 else { return [] }
        let preparedBase = RoadRouteETA.PreparedRoute(route, geometry: base)
        let preparedOther = RoadRouteETA.PreparedRoute(alternative, geometry: other)

        var forks: [RouteFork] = []
        var shared: Double?
        var forkStart: Double?
        var forkDistance = 0.0
        var returning: [Double] = []
        var distance = 0.0

        func close(at end: Double, through otherDistance: Double) {
            guard let start = forkStart, otherDistance - forkDistance >= minimumLength,
                  let label = other.coordinate(at: forkDistance + min(250, (otherDistance - forkDistance) / 2))
            else { return }
            let seconds = RoadRouteETA.estimate(alternative, prepared: preparedOther, from: forkDistance, traffic: nil)
                - RoadRouteETA.estimate(route, prepared: preparedBase, from: start, traffic: nil)
            let extra = (other.length - forkDistance) - (base.length - start)
            forks.append(RouteFork(start: start, end: max(start, end), labelCoordinate: label,
                                   labelPath: labelPath(on: other, from: forkDistance, through: otherDistance,
                                                        beside: base, from: start, through: end),
                                   routerSeconds: seconds.isFinite ? seconds : nil,
                                   extraDistance: extra.isFinite ? extra : nil))
        }

        while distance <= other.length {
            guard let point = other.coordinate(at: distance) else { break }
            let after = returning.last ?? shared
            // Na pętli wybieramy przejazd leżący dalej niż ostatnie wspólne miejsce.
            let position = base.projections(near: point, within: sharedDistance)
                .filter { projection in
                    projection.distanceFromRoute <= sharedDistance
                        && (after.map { projection.alongRoute >= $0 - 5 } ?? true)
                }
                .map(\.alongRoute).min()

            if forkStart == nil {
                if let position, position - (shared ?? position) <= step * 4 {
                    shared = position
                } else {
                    forkStart = shared ?? 0
                    forkDistance = max(0, distance - step)
                    returning = []
                }
            } else if let position {
                // Przecięcie trasy nie przesuwa się wzdłuż niej, a wspólna droga tak.
                if let last = returning.last, position - last < step * 0.4 || position - last > step * 2.5 {
                    returning = [position]
                } else {
                    returning.append(position)
                }
                if returning.count >= rejoinSamples, let first = returning.first {
                    close(at: first, through: distance - step * Double(rejoinSamples - 1))
                    shared = position
                    forkStart = nil
                    returning = []
                }
            } else {
                returning = []
            }
            distance += step
        }
        if forkStart != nil { close(at: base.length, through: other.length) }
        return forks
    }

    /// Rozjazd jest wykrywany z dokładnością do kilkudziesięciu metrów. Etykieta potrzebuje miejsca,
    /// w którym drogi naprawdę się rozchodzą, bo w mieście tyle zajmuje pół ekranu.
    private static func labelPath(on other: RouteProgressGeometry, from forkDistance: Double, through otherEnd: Double,
                                  beside base: RouteProgressGeometry, from start: Double,
                                  through end: Double) -> RouteLabelPath {
        var origin = max(0, forkDistance - step * 2)
        while origin < forkDistance, let point = other.coordinate(at: origin),
              let projection = base.project(point, within: sharedDistance), projection.distanceFromRoute <= 8 {
            origin += 5
        }
        let drivenOrigin = max(0, start - step * 2)
        let approach = [200.0, 100, 50, 0].map { max(0, drivenOrigin - $0) }
        let ahead = RouteLabelPlacement.offsets(through: end - drivenOrigin).map { drivenOrigin + $0 } + [end]
        return RouteLabelPath(
            branch: RouteLabelPlacement.offsets(through: otherEnd - origin).compactMap { other.coordinate(at: origin + $0) },
            driven: (approach + ahead).compactMap { base.coordinate(at: $0) })
    }

    /// Najbliższy rozjazd, do którego kierowca jeszcze zdąży dojechać. `nil`, gdy wariant biegnie
    /// już inną drogą.
    static func next(in forks: [RouteFork], after traveled: Double, speed: Double) -> RouteFork? {
        guard !forks.contains(where: { $0.start <= traveled && traveled < $0.end }) else { return nil }
        let margin = max(60, max(0, speed.isFinite ? speed : 0) * 4)
        return forks.first { $0.start >= traveled + margin }
    }
}
