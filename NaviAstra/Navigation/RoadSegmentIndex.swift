import Foundation

/// Finds mapped roads close to a point without measuring every road of a long corridor.
/// The result keeps the original order and only skips roads that are certainly farther away.
nonisolated final class RoadSegmentIndex: Sendable {
    private nonisolated struct Cell: Hashable, Sendable {
        let latitude: Int
        let longitude: Int
    }

    private static let cellSize = 0.003
    private static let maximumRadius = 60.0
    // Slightly more than the radius: distances are measured with a flat local scale.
    private static let padding = 75.0
    private static let cache = ArrayIdentityCache<OSMRoadSpeedSegment, RoadSegmentIndex>(capacity: 4, minimumCount: 24)

    private let roadIndicesByCell: [Cell: [Int]]
    private let unindexedRoads: [Int]

    private init(_ roads: [OSMRoadSpeedSegment]) {
        var cells: [Cell: [Int]] = [:]
        var unindexed: [Int] = []
        for (index, road) in roads.enumerated() where !Self.add(road.coordinates, index: index, to: &cells) {
            unindexed.append(index)
        }
        roadIndicesByCell = cells
        unindexedRoads = unindexed
    }

    static func roads(_ roads: [OSMRoadSpeedSegment], near point: Coordinate,
                      within radius: Double) -> [OSMRoadSpeedSegment] {
        guard radius <= maximumRadius, roads.count >= 24, let cell = cell(for: point) else { return roads }
        let index = cache.value(for: roads) { RoadSegmentIndex($0) }
        let nearby = index.roadIndicesByCell[cell] ?? []
        guard !index.unindexedRoads.isEmpty else { return nearby.map { roads[$0] } }
        return Set(nearby + index.unindexedRoads).sorted().map { roads[$0] }
    }

    /// Builds the index away from the main actor, before the first GPS update needs it.
    static func prepare(_ roads: [OSMRoadSpeedSegment]) {
        guard roads.count >= 24 else { return }
        _ = cache.value(for: roads) { RoadSegmentIndex($0) }
    }

    /// False when the road cannot be placed safely; it is then always checked.
    private static func add(_ points: [Coordinate], index: Int, to cells: inout [Cell: [Int]]) -> Bool {
        var covered = Set<Cell>()
        for (start, end) in zip(points, points.dropFirst()) {
            guard cell(for: start) != nil, cell(for: end) != nil else { return false }
            let scale = max(11_132, 111_320 * min(cos(start.latitude * .pi / 180), cos(end.latitude * .pi / 180)))
            let latitudePadding = padding / 110_574, longitudePadding = padding / scale
            let south = Int(floor((min(start.latitude, end.latitude) - latitudePadding) / cellSize))
            let north = Int(floor((max(start.latitude, end.latitude) + latitudePadding) / cellSize))
            let west = Int(floor((min(start.longitude, end.longitude) - longitudePadding) / cellSize))
            let east = Int(floor((max(start.longitude, end.longitude) + longitudePadding) / cellSize))
            guard (north - south + 1) * (east - west + 1) <= 1_024 else { return false }
            for latitude in south...north {
                for longitude in west...east { covered.insert(Cell(latitude: latitude, longitude: longitude)) }
            }
        }
        for cell in covered { cells[cell, default: []].append(index) }
        return true
    }

    private static func cell(for coordinate: Coordinate) -> Cell? {
        guard coordinate.latitude.isFinite, coordinate.longitude.isFinite,
              (-85...85).contains(coordinate.latitude), (-180...180).contains(coordinate.longitude) else { return nil }
        return Cell(latitude: Int(floor(coordinate.latitude / cellSize)),
                    longitude: Int(floor(coordinate.longitude / cellSize)))
    }
}
