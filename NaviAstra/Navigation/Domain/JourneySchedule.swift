import Foundation

extension JourneyTimeMode {
    /// Godzina, która już minęła, nie nadaje się do planowania.
    nonisolated func isExpired(target: Date, at now: Date) -> Bool {
        self != .now && target <= now
    }
}

/// Godziny wyjazdu i dojazdu pokazywane przed startem.
nonisolated struct JourneySchedule: Equatable, Sendable {
    /// Najdalszy termin w wyborze godziny. Dalsze podróże mają osobny plan z przypomnieniem.
    static let horizonDays = 14

    let departure: Date
    let arrival: Date
    /// Wyjazd wypada już w przeszłości, więc wybrana godzina dojazdu jest nieosiągalna.
    let missesTarget: Bool

    init(mode: JourneyTimeMode, target: Date, travelTime: TimeInterval, now: Date) {
        let travel = travelTime.isFinite ? max(0, travelTime) : 0
        switch mode {
        case .now:
            departure = now
            missesTarget = false
        case .departAt:
            departure = max(target, now)
            missesTarget = false
        case .arriveBy:
            let latest = target.addingTimeInterval(-travel)
            // Przeliczenie co chwilę przesuwa czas o sekundy; to jeszcze nie jest spóźnienie.
            missesTarget = latest < now.addingTimeInterval(-60)
            departure = max(latest, now)
        }
        arrival = mode == .arriveBy && !missesTarget ? target : departure.addingTimeInterval(travel)
    }

    init(departure: Date, arrival: Date, missesTarget: Bool = false) {
        self.departure = departure
        self.arrival = arrival
        self.missesTarget = missesTarget
    }
}
