import Foundation

/// A part of the route whose signs and roads are downloaded with one request.
nonisolated struct RoadDataSection: Sendable {
    let coordinates: [Coordinate]
    let endDistance: Double
}

/// Loads road data piece by piece. One request for a whole long route exceeded the
/// server's time limit, and then the driver had no signs anywhere on it.
nonisolated enum RoadDataSections {
    static let sectionLength = 40_000.0
    /// Farther sections are shown together at the end. Matching every sign again after each
    /// of them kept the phone busy for a long time after a route change.
    static let publishedDistance = 60_000.0
    /// Small next to the 120 m corridor, so no road beside the route is lost.
    static let simplificationTolerance = 10.0

    /// Sections are measured from the destination. After a route change the unchanged
    /// remainder keeps the same sections and comes from the cache.
    static func split(_ route: [Coordinate], length sectionLength: Double = sectionLength) -> [RoadDataSection] {
        guard route.count > 1 else { return [] }
        var cuts = [route.count - 1]
        var remaining = [0.0]
        var covered = 0.0
        var total = 0.0
        for index in stride(from: route.count - 2, through: 0, by: -1) {
            let step = route[index].distance(to: route[index + 1])
            covered += step
            total += step
            if index == 0 || covered >= sectionLength {
                cuts.append(index)
                remaining.append(total)
                covered = 0
            }
        }
        return (1..<cuts.count).reversed().map { part in
            RoadDataSection(coordinates: Array(route[cuts[part]...cuts[part - 1]]),
                            endDistance: total - remaining[part - 1])
        }
    }

    /// The same line with fewer points (Douglas-Peucker). Every bend above the tolerance stays.
    static func simplified(_ line: [Coordinate], tolerance: Double = simplificationTolerance) -> [Coordinate] {
        guard line.count > 2 else { return line }
        var kept = Array(repeating: false, count: line.count)
        kept[0] = true
        // The server follows the Earth's curvature, so keep each straight part short.
        var ranges: [(Int, Int)] = []
        var start = 0
        var covered = 0.0
        for index in 1..<line.count {
            covered += line[index - 1].distance(to: line[index])
            guard covered >= 5_000 || index == line.count - 1 else { continue }
            kept[index] = true
            ranges.append((start, index))
            (start, covered) = (index, 0)
        }
        while let (first, last) = ranges.popLast() {
            guard last - first > 1 else { continue }
            let chord = [line[first], line[last]]
            var farthest = first
            var distance = tolerance
            for index in (first + 1)..<last {
                // A closed loop has no chord; measure from its common end instead.
                let offset = MapMatcher.project(line[index], onto: chord)?.distanceFromRoute
                    ?? line[index].distance(to: line[first])
                if offset > distance { (farthest, distance) = (index, offset) }
            }
            guard farthest != first else { continue }
            kept[farthest] = true
            ranges.append((first, farthest))
            ranges.append((farthest, last))
        }
        return zip(line, kept).filter(\.1).map(\.0)
    }

    static func merged(_ parts: [(section: RoadDataSection, snapshot: RoadDataSnapshot)]) -> RoadDataSnapshot {
        if parts.count == 1 { return parts[0].snapshot }
        func unique(_ segments: [OSMRoadSpeedSegment]) -> [OSMRoadSpeedSegment] {
            var seen = Set<Int64>()
            return segments.filter { seen.insert($0.id).inserted }
        }
        // A sign near a boundary is in both sections. Only the section it lies on
        // is sure to contain all the roads around it.
        var alerts: [String: (alert: RoadSafetyAlert, distance: Double)] = [:]
        for part in parts {
            let geometry = RouteProgressGeometry(coordinates: part.section.coordinates)
            for alert in part.snapshot.alerts {
                let distance = geometry.nearestProjection(to: alert.coordinate)?.distanceFromRoute ?? .infinity
                if let known = alerts[alert.id], known.distance <= distance { continue }
                alerts[alert.id] = (alert, distance)
            }
        }
        return RoadDataSnapshot(speedSegments: unique(parts.flatMap(\.snapshot.speedSegments)),
                                alerts: alerts.values.map(\.alert),
                                fetchedAt: parts.map(\.snapshot.fetchedAt).min() ?? .now,
                                roadSegments: unique(parts.flatMap { $0.snapshot.roadSegments ?? $0.snapshot.speedSegments }))
    }

    /// Saved sections first, then the missing ones, starting with the road ahead of the driver.
    /// A failed section does not discard the others; it is reported as an unavailable source.
    @concurrent static func load(for route: [Coordinate], from position: Double,
                                 cached: @Sendable (RoadDataSection) async -> RoadDataSnapshot?,
                                 download: @Sendable (RoadDataSection) async throws -> RoadDataSnapshot,
                                 onPartial: @Sendable (RoadDataSnapshot) async -> Void) async throws -> RoadDataSnapshot {
        let sections = split(route)
        var loaded: [Int: RoadDataSnapshot] = [:]
        func current() -> RoadDataSnapshot {
            merged(loaded.sorted { $0.key < $1.key }.map { (sections[$0.key], $0.value) })
        }
        for index in sections.indices {
            try Task.checkCancellation()
            if let snapshot = await cached(sections[index]) { loaded[index] = snapshot }
        }
        let missing = sections.indices.filter { loaded[$0] == nil }
        if !missing.isEmpty, !loaded.isEmpty { await onPartial(current()) }
        let ordered = missing.filter { sections[$0].endDistance > position }
            + missing.filter { sections[$0].endDistance <= position }
        var lastError: Error = RoadDataError.unavailable
        var failuresInRow = 0
        for index in ordered {
            try Task.checkCancellation()
            do {
                loaded[index] = try await download(sections[index])
                failuresInRow = 0
                let start = index == 0 ? 0 : sections[index - 1].endDistance
                let isNear = sections[index].endDistance > position && start <= position + publishedDistance
                if index != ordered.last, isNear { await onPartial(current()) }
            } catch {
                try Task.checkCancellation()
                lastError = error
                failuresInRow += 1
                // The server is down or limits requests; the caller retries later.
                if failuresInRow == 2 { break }
            }
        }
        guard !loaded.isEmpty else { throw lastError }
        var result = current()
        if loaded.count < sections.count { result.unavailableSources = ["OpenStreetMap"] }
        return result
    }
}
