import Foundation

/// Porównanie czasu wariantu z prowadzoną trasą. Ujemna liczba minut oznacza szybszy wariant.
nonisolated struct RouteTimeDifference: Equatable, Sendable {
    let minutes: Int
    /// `false`, gdy brakuje świeżych danych o ruchu i liczba pochodzi z samych czasów trasy.
    let isMeasured: Bool

    init(seconds: Double, isMeasured: Bool) {
        minutes = Int((seconds / 60).rounded())
        self.isMeasured = isMeasured
    }

    var isFaster: Bool { minutes < 0 }

    /// Na przykład „3 min szybciej”, a bez danych o ruchu „ok. 3 min szybciej”.
    var text: String {
        guard minutes != 0 else { return "podobny czas" }
        let time = TravelDurationFormatter.string(minutes: abs(minutes))
        return (isMeasured ? "" : "ok. ") + time + (isFaster ? " szybciej" : " dłużej")
    }

    var spokenText: String { text.replacingOccurrences(of: "ok. ", with: "około ") }
}

/// Wariant, na który kierowca może jeszcze skręcić, z etykietą obok rozjazdu.
nonisolated struct RouteAlternativeMarker: Equatable, Sendable {
    let routeID: UUID
    let coordinate: Coordinate
    let labelPath: RouteLabelPath
    /// `nil` tylko wtedy, gdy trasa nie ma żadnych poprawnych czasów.
    let difference: RouteTimeDifference?
}

/// Pytanie o zmianę trasy. Bez odpowiedzi prowadzenie zostaje na dotychczasowej drodze.
nonisolated struct RouteOffer: Equatable, Sendable {
    let id = UUID()
    let routeID: UUID
    let currentRouteID: UUID
    let difference: RouteTimeDifference?
    /// O ile metrów wariant jest dłuższy. Ujemna wartość oznacza krótszą drogę.
    let extraDistance: Double?
    /// Główna droga wariantu, na przykład „S8”.
    let road: String?
    let requestedByDriver: Bool
    let startedAt: Date
    let expiresAt: Date

    var title: String {
        guard let difference else { return "Zmienić trasę?" }
        guard difference.minutes != 0 else { return "Podobny czas przejazdu" }
        return difference.text.prefix(1).uppercased() + difference.text.dropFirst()
    }

    var message: String {
        [requestedByDriver ? "Wybrana trasa" : "Szybsza trasa", road].compactMap { $0 }
            .joined(separator: ": ") + ". Zmienić?"
    }

    /// Długość i pewność porównania, na przykład „4,2 km krócej · bez danych o ruchu”.
    @MainActor var details: String? {
        let length = extraDistance.flatMap { extra -> String? in
            guard abs(extra) >= 100 else { return "podobna długość" }
            return PolishRegionalFormat.distance(abs(extra)) + (extra < 0 ? " krócej" : " dalej")
        }
        let parts = [length, difference?.isMeasured == false ? "bez danych o ruchu" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
