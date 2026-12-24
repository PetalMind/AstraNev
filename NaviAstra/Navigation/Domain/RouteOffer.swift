import Foundation

/// Wariant, na który kierowca może jeszcze skręcić, z etykietą obok rozjazdu.
nonisolated struct RouteAlternativeMarker: Equatable, Sendable {
    let routeID: UUID
    let coordinate: Coordinate
    /// Różnica całkowitego czasu względem prowadzonej trasy. `nil`, gdy nie ma porównywalnych danych.
    let minutesDifference: Int?
}

/// Pytanie o zmianę trasy. Bez odpowiedzi prowadzenie zostaje na dotychczasowej drodze.
nonisolated struct RouteOffer: Equatable, Sendable {
    let id = UUID()
    let routeID: UUID
    let currentRouteID: UUID
    /// Ujemna wartość oznacza szybszy wariant.
    let minutesDifference: Int?
    /// Główna droga wariantu, na przykład „S8”.
    let road: String?
    let requestedByDriver: Bool
    let startedAt: Date
    let expiresAt: Date

    var title: String {
        guard let minutesDifference else { return "Zmienić trasę?" }
        guard minutesDifference != 0 else { return "Podobny czas przejazdu" }
        let time = TravelDurationFormatter.string(minutes: abs(minutesDifference))
        return minutesDifference < 0 ? "\(time) szybciej" : "\(time) dłużej"
    }

    var message: String {
        [requestedByDriver ? "Wybrana trasa" : "Szybsza trasa", road].compactMap { $0 }
            .joined(separator: ": ") + ". Zmienić?"
    }
}
