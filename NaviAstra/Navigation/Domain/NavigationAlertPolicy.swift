import Foundation

/// Grupy powiadomień z jazdy, które można osobno wyłączyć w ustawieniach.
nonisolated enum NavigationAlertKind: String, CaseIterable, Identifiable, Sendable {
    case route, delay, alighting, arrival

    var id: Self { self }
    var storageKey: String { "navigationAlert.\(rawValue)" }

    var title: String {
        switch self {
        case .route: "Szybsza trasa, wypadki i zamknięcia"
        case .delay: "Późniejszy przyjazd"
        case .alighting: "Wysiadanie z pojazdu"
        case .arrival: "Dojazd do celu"
        }
    }

    var isEnabled: Bool { UserDefaults.standard.object(forKey: storageKey) as? Bool ?? true }
}

/// Decyduje, o czym powiadomić, gdy kierowca nie widzi ekranu nawigacji.
/// Każde zdarzenie zgłasza raz. To, co było widać w aplikacji, nie wraca po jej opuszczeniu.
nonisolated struct NavigationAlertPolicy: Sendable {
    struct Hazard: Equatable, Sendable {
        let id: String
        let title: String
        let distance: Double
    }

    struct Alighting: Equatable, Sendable {
        let rideID: String
        let stop: String
        let remainingStops: Int
        /// Dalsza podróż, na przykład „Potem linia 15, kierunek Stoki”.
        let transfer: String?
    }

    struct Snapshot: Sendable {
        var now: Date
        var isForeground: Bool
        var arrival: Date?
        /// Postój własny, na przykład tankowanie. Nie dotyczy komunikacji, gdzie godziny są z rozkładu.
        var isStationary = false
        var hazard: Hazard?
        var alighting: Alighting?
    }

    enum Alert: Equatable, Sendable {
        case hazard(Hazard)
        case delay(minutes: Int, arrival: Date)
        case alighting(Alighting)
    }

    /// Mniejsze wahania są zwykłą cechą przewidywania.
    static let delayThreshold: TimeInterval = 600
    /// Skok po utracie GPS albo w trakcie przeliczania trasy nie jest opóźnieniem.
    static let delayConfirmation: TimeInterval = 60
    static let hazardDistance = 10_000.0
    /// Tyle samo, co pasek na ekranie jazdy.
    static let visibleHazardDistance = 5_000.0

    private var seen: Set<String> = []
    private var expectedArrival: Date?
    private var delayedSince: Date?
    private var lastEvaluation: Date?

    init() {}

    mutating func alerts(for snapshot: Snapshot) -> [Alert] {
        var alerts: [Alert] = []
        if let hazard = snapshot.hazard,
           hazard.distance <= (snapshot.isForeground ? Self.visibleHazardDistance : Self.hazardDistance),
           seen.insert("hazard-\(hazard.id)").inserted, !snapshot.isForeground {
            alerts.append(.hazard(hazard))
        }
        if let alighting = snapshot.alighting, (1...2).contains(alighting.remainingStops),
           seen.insert("alight-\(alighting.remainingStops)-\(alighting.rideID)").inserted, !snapshot.isForeground {
            alerts.append(.alighting(alighting))
        }
        if let delay = delay(for: snapshot) { alerts.append(delay) }
        lastEvaluation = snapshot.now
        return alerts
    }

    private mutating func delay(for snapshot: Snapshot) -> Alert? {
        // Godzina dojazdu rośnie podczas postoju sama z siebie. Liczy się tylko dłuższa droga.
        if snapshot.isStationary, let lastEvaluation {
            expectedArrival?.addTimeInterval(max(0, snapshot.now.timeIntervalSince(lastEvaluation)))
        }
        guard let arrival = snapshot.arrival else { delayedSince = nil; return nil }
        guard !snapshot.isForeground, let expected = expectedArrival else {
            expectedArrival = arrival
            delayedSince = nil
            return nil
        }
        let delay = arrival.timeIntervalSince(expected)
        guard delay >= Self.delayThreshold else { delayedSince = nil; return nil }
        let since = delayedSince ?? snapshot.now
        delayedSince = since
        guard snapshot.now.timeIntervalSince(since) >= Self.delayConfirmation else { return nil }
        expectedArrival = arrival
        delayedSince = nil
        return .delay(minutes: Int((delay / 60).rounded()), arrival: arrival)
    }
}
