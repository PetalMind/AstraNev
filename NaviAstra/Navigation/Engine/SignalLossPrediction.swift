import Foundation

/// Ruch po trasie, gdy GPS milczy, na przykład w tunelu. Znacznik na mapie i manewry
/// liczą pozycję tym samym wzorem, więc nie rozchodzą się w czasie przerwy.
nonisolated struct SignalLossPrediction: Equatable, Sendable {
    /// Czas jazdy z ostatnią zmierzoną prędkością. Zero wyłącza przewidywanie.
    var duration: TimeInterval = 0
    /// Najdalsze miejsce na trasie, na przykład wylot tunelu.
    var limit: Double?

    static let none = Self()
    /// Bez potwierdzonego tunelu brak sygnału może mieć inną przyczynę, więc przewidujemy krócej.
    static let open = Self(duration: 60)
    /// Wolna jazda przed utratą sygnału to zwykle garaż, parking albo korek.
    static let minimumSpeed = 5.0
    private static let tunnelDuration: TimeInterval = 300

    /// Przewidywanie jest dozwolone tylko po pewnym odczycie na trasie.
    static func available(match: RouteMatch?, isAmbiguous: Bool, location: NavigationLocation,
                          deviation: RouteDeviationState) -> Bool {
        guard let match, !isAmbiguous, match.confidence >= 0.5, match.projection.distanceFromRoute <= 35,
              deviation == .onRoute, location.speed.isFinite, location.speed >= minimumSpeed,
              location.speedAccuracy < 0 || location.speedAccuracy <= 8 else { return false }
        return true
    }

    func distance(from start: Double, speed: Double, elapsed: TimeInterval, length: Double) -> Double {
        let traveled = start + min(85, max(0, speed)) * min(duration, max(0, elapsed))
        return max(start, min(traveled, limit ?? length, length))
    }

    /// Znany tunel przed ostatnią pozycją: dłuższa jazda, lecz nie dalej niż tuż za wylot.
    static func tunnel(in roads: [OSMRoadSpeedSegment], on geometry: RouteProgressGeometry,
                       after start: Double, speed: Double) -> Self? {
        let sections = roads.compactMap { road -> (start: Double, end: Double)? in
            guard isTunnel(road), road.coordinates.count > 1 else { return nil }
            let points = [road.coordinates[0], road.coordinates[road.coordinates.count / 2],
                          road.coordinates[road.coordinates.count - 1]]
            let positions = points.compactMap { point in
                geometry.project(point, within: 20).flatMap { $0.distanceFromRoute <= 20 ? $0.alongRoute : nil }
            }
            guard positions.count == points.count, let first = positions.min(), let last = positions.max(),
                  last - first >= 20 else { return nil }
            return (first, last)
        }.sorted { $0.start < $1.start }
        // Sygnał zanika zwykle tuż przed wjazdem, a ostatni odczyt bywa sprzed kilku sekund.
        let reach = start + max(300, speed * 15)
        guard let entry = sections.firstIndex(where: { $0.start <= reach && $0.end > start }) else { return nil }
        var end = sections[entry].end
        for section in sections[entry...] where section.start <= end + 150 { end = max(end, section.end) }
        // Krótki przejazd pod drogą nie tłumaczy dłuższej ciszy.
        guard end - sections[entry].start >= 100 else { return nil }
        return Self(duration: tunnelDuration, limit: min(geometry.length, end + 60))
    }

    private static func isTunnel(_ road: OSMRoadSpeedSegment) -> Bool {
        guard road.tags["highway"] != nil, let value = road.tags["tunnel"] else { return false }
        return !["no", "0", "false", "culvert", "building_passage"].contains(value)
    }
}
