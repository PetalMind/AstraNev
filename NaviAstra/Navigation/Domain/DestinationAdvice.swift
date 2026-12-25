import Foundation

/// Uwaga o godzinach otwarcia celu w chwili przyjazdu. Niepewne godziny nie dają żadnej uwagi.
struct ArrivalHoursNotice: Equatable, Sendable {
    enum Kind: String, Sendable { case closed, closingSoon }

    static let closingMargin: TimeInterval = 15 * 60
    let placeID: UUID
    let kind: Kind
    let visit: Date
    let change: String?
    let timeZone: TimeZone

    init?(placeID: UUID, visit: Date, presentation: OpeningHoursPresentation, timeZone: TimeZone) {
        switch presentation.isOpen {
        case false?:
            kind = .closed
        case true?:
            guard let closes = presentation.nextChange,
                  closes.timeIntervalSince(visit) <= Self.closingMargin else { return nil }
            kind = .closingSoon
        case nil:
            return nil
        }
        self.placeID = placeID
        self.visit = visit
        self.timeZone = timeZone
        change = presentation.nextChangeText
    }

    var title: String { kind == .closed ? "Zamknięte o przyjeździe" : "Zamyka się tuż po przyjeździe" }
    var message: String {
        let arrival = "Będziesz około \(PolishRegionalFormat.time(visit, timeZone: timeZone))."
        guard let change else { return arrival }
        return arrival + (kind == .closed ? " Otwiera \(change)." : " Zamyka \(change).")
    }
}

struct DestinationParkingSuggestions: Equatable, Sendable {
    let destinationID: UUID
    /// Od najkrótszego dojścia.
    let options: [DestinationParkingOption]
    /// Trasa prowadzi już na plac tego miejsca, więc podpowiedź jest zbędna.
    let leadsToOwnLot: Bool
    var shortlist: [DestinationParkingOption] { DestinationParkingRules.suggestions(from: options) }
}

/// Kierowca wybrał parking, ale jedzie do innego miejsca.
struct DestinationParkingChoice: Equatable, Sendable {
    let parkingID: UUID
    let place: Destination
    let walkingTime: TimeInterval?

    var walkingText: String? {
        walkingTime.map { "\(max(1, Int(($0 / 60).rounded(.up)))) min pieszo" }
    }
}

enum DestinationCard: Equatable, Sendable { case hours, parking }

@MainActor
final class DestinationAdviceTracker {
    static let parkingHintsKey = "destinationParkingHints"

    var parkingID: UUID?
    var parkingArea: DestinationParkingArea?
    var parkingTask: Task<Void, Never>?
    var parkingEvaluatedFor: Date?
    var parkingRetryAt = Date.distantPast
    var parkingAttempts = 0
    var parkingCardShownFor: UUID?

    var hoursID: UUID?
    var hours: PlaceOpeningHours?
    var hoursLoaded = false
    var hoursTask: Task<Void, Never>?
    var hoursEvaluatedFor: Date?
    var hoursRetryAt = Date.distantPast
    var hoursAttempts = 0
    var hoursSeenSince: Date?
    var hoursAnnounced: ArrivalHoursNotice.Kind?

    var cardTask: Task<Void, Never>?

    func reset() {
        startParking(for: nil)
        startHours(for: nil)
        parkingCardShownFor = nil
    }

    func startParking(for id: UUID?) {
        parkingTask?.cancel()
        parkingTask = nil
        parkingID = id
        parkingArea = nil
        parkingEvaluatedFor = nil
        parkingRetryAt = .distantPast
        parkingAttempts = 0
    }

    func startHours(for id: UUID?) {
        hoursTask?.cancel()
        hoursTask = nil
        hoursID = id
        hours = nil
        hoursLoaded = false
        hoursEvaluatedFor = nil
        hoursRetryAt = .distantPast
        hoursAttempts = 0
        hoursSeenSince = nil
        hoursAnnounced = nil
    }
}
