import Foundation

/// GPS traces live outside the trip list, one file per trip. The list stays small,
/// so finishing a trip never rewrites the traces of all the previous ones.
nonisolated struct TripTraceArchive: Sendable {
    let directory: URL
    /// The complete list from before the traces were moved out of it.
    let backup: URL

    init(directory: URL) {
        self.directory = directory.appendingPathComponent("trip-traces", isDirectory: true)
        backup = directory.appendingPathComponent("trips-before-trace-split.json")
    }

    struct LoadResult: Sendable {
        var traces: [UUID: [TripTracePoint]] = [:]
        var unreadable: Set<UUID> = []
        /// Trips whose trace has just been copied to its own file and read back.
        var separated: Set<UUID> = []
        var compactedSamples: [UUID: [TripDistanceSample]] = [:]
    }

    func write(_ trace: [TripTracePoint], for id: UUID) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(trace).write(to: file(for: id), options: .atomic)
    }

    func read(_ id: UUID) throws -> [TripTracePoint] {
        let trace = try JSONDecoder().decode([TripTracePoint].self, from: Data(contentsOf: file(for: id)))
        guard !trace.isEmpty, trace.allSatisfy(\.isValid) else { throw CocoaError(.fileReadCorruptFile) }
        return trace
    }

    func remove(_ id: UUID) throws {
        let url = file(for: id)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    /// Reads the separated traces and moves those still kept inside the list.
    @concurrent func load(for trips: [TripRecord], separating: Bool) async -> LoadResult {
        var result = LoadResult()
        for trip in trips {
            if trip.traceStoredSeparately, trip.trace.isEmpty {
                if let trace = try? read(trip.id) { result.traces[trip.id] = trace }
                else { result.unreadable.insert(trip.id) }
            } else if separating, !trip.traceStoredSeparately, !trip.trace.isEmpty {
                do {
                    try write(trip.trace, for: trip.id)
                    if try read(trip.id).count == trip.trace.count { result.separated.insert(trip.id) }
                } catch {
                    NSLog("[TripTraceArchive] %@", String(describing: error))
                }
            }
            if separating {
                let samples = trip.archivedDistanceSamples
                if samples.count != trip.distanceSamples.count { result.compactedSamples[trip.id] = samples }
            }
        }
        if !result.unreadable.isEmpty { restoreFromBackup(&result) }
        return result
    }

    private func restoreFromBackup(_ result: inout LoadResult) {
        guard let data = try? Data(contentsOf: backup),
              let trips = try? JSONDecoder().decode([TripRecord].self, from: data) else { return }
        for trip in trips where result.unreadable.contains(trip.id) && !trip.trace.isEmpty {
            guard (try? write(trip.trace, for: trip.id)) != nil else { continue }
            result.traces[trip.id] = trip.trace
            result.unreadable.remove(trip.id)
        }
    }

    private func file(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }
}

nonisolated extension Array where Element == TripDistanceSample {
    /// Joins consecutive measurements into intervals of at most 30 s, the longest one
    /// accepted when a trip is divided between two fuel purchases. A gap or a stop
    /// always starts a new interval.
    mutating func appendMeasurement(_ sample: TripDistanceSample) {
        if let last, last.endedAt == sample.startedAt {
            let seconds = sample.endedAt.timeIntervalSince(last.startedAt)
            let distance = last.distanceMeters + sample.distanceMeters
            if seconds <= 30, distance <= Swift.max(30, seconds * 60) {
                self[count - 1] = TripDistanceSample(startedAt: last.startedAt, endedAt: sample.endedAt,
                                                     distanceMeters: distance)
                return
            }
        }
        append(sample)
    }

    var joinedMeasurements: [TripDistanceSample] {
        reduce(into: []) { $0.appendMeasurement($1) }
    }
}

nonisolated extension TripRecord {
    /// Measured distances that must survive without the trace. Old trips have only the
    /// trace, so this mirrors how it was accepted for fuel consumption.
    var archivedDistanceSamples: [TripDistanceSample] {
        guard distanceSamples.isEmpty else { return distanceSamples.joinedMeasurements }
        return zip(trace, trace.dropFirst()).compactMap { left, right -> TripDistanceSample? in
            let seconds = right.timestamp.timeIntervalSince(left.timestamp)
            guard !right.startsSegment, seconds > 0, seconds <= 30,
                  left.timestamp >= startedAt, right.timestamp <= endedAt,
                  left.coordinate.isValidParkedCarCoordinate, right.coordinate.isValidParkedCarCoordinate else { return nil }
            let distance = left.coordinate.distance(to: right.coordinate)
            guard distance.isFinite, distance <= max(30, seconds * 60),
                  (right.speedKph.map { $0.isFinite && $0 >= 1.8 } ?? (distance / seconds >= 0.5)) else { return nil }
            return TripDistanceSample(startedAt: left.timestamp, endedAt: right.timestamp, distanceMeters: distance)
        }.joinedMeasurements
    }

    /// The record as written to the list.
    var listEntry: TripRecord {
        guard traceStoredSeparately else { return self }
        var entry = self
        entry.trace = []
        return entry
    }

    var isTraceLoading: Bool { traceStoredSeparately && trace.isEmpty && traceUnavailableReason != .unreadable }
}
