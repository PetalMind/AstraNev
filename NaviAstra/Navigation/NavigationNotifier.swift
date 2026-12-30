import Foundation
import UserNotifications

/// Powiadomienia z trwającej nawigacji, gdy aplikacja jest w tle albo ekran jest zablokowany.
@MainActor
final class NavigationNotifier {
    static let shared = NavigationNotifier()

    nonisolated static let prefix = "naviastra.navigation."
    nonisolated static let offerIDKey = "routeOfferID"
    private nonisolated static let acceptAction = "accept-route"
    private nonisolated static let keepAction = "keep-route"
    static let offerCategory = UNNotificationCategory(identifier: "navigation-offer", actions: [
        UNNotificationAction(identifier: acceptAction, title: "Zmień trasę"),
        UNNotificationAction(identifier: keepAction, title: "Zostań na tej")
    ], intentIdentifiers: [])

    private enum Slot: String, CaseIterable {
        case offer, hazard, closure, delay, alighting, arrival
        var identifier: String { NavigationNotifier.prefix + rawValue }
    }

    /// Odpowiedź z powiadomienia: propozycja i zgoda na zmianę.
    var onOfferAnswer: ((UUID, Bool) -> Void)?
    private var policy = NavigationAlertPolicy()
    private var failedDetours: Set<String> = []

    func begin() {
        policy = NavigationAlertPolicy()
        failedDetours = []
        clear()
        guard NavigationAlertKind.allCases.contains(where: \.isEnabled) else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
    }

    /// Po powrocie do aplikacji wszystko widać na ekranie jazdy.
    func clear() {
        remove(Slot.allCases)
    }

    func update(_ snapshot: NavigationAlertPolicy.Snapshot) {
        for alert in policy.alerts(for: snapshot) {
            switch alert {
            case .hazard(let hazard):
                post(.hazard, kind: .route, title: "\(hazard.title) za \(PolishRegionalFormat.distance(hazard.distance))",
                     body: snapshot.arrival.map { "Utrudnienie na Twojej trasie. U celu około \(PolishRegionalFormat.time($0))." }
                        ?? "Utrudnienie na Twojej trasie.")
            case .delay(let minutes, let arrival):
                post(.delay, kind: .delay, title: "U celu o \(PolishRegionalFormat.time(arrival))",
                     body: "Trasa wydłużyła się o około \(TravelDurationFormatter.string(minutes: minutes)).")
            case .alighting(let ride):
                post(.alighting, kind: .alighting,
                     title: ride.remainingStops == 1 ? "Wysiądź na następnym przystanku" : "Za dwa przystanki wysiadasz",
                     body: [ride.stop, ride.transfer].compactMap { $0 }.joined(separator: ". "))
            }
        }
    }

    func offer(_ offer: RouteOffer) {
        let route = "Szybsza trasa" + (offer.road.map { " przez \($0)" } ?? "")
        post(.offer, kind: .route, title: offer.title,
             body: [route, offer.details].compactMap { $0 }.joined(separator: " · ")) { content in
            content.categoryIdentifier = Self.offerCategory.identifier
            content.userInfo = [Self.offerIDKey: offer.id.uuidString]
        }
    }

    func withdrawOffer() {
        remove([.offer])
    }

    func closureAvoided(arrival: Date?) {
        remove([.hazard])
        post(.closure, kind: .route, title: "Droga zamknięta, zmieniono trasę",
             body: arrival.map { "Prowadzę objazdem. U celu około \(PolishRegionalFormat.time($0))." } ?? "Prowadzę objazdem.")
    }

    /// Próba objazdu powtarza się co minutę, ale kierowca dowiaduje się o niepowodzeniu raz.
    func closureNotAvoided(id: String) {
        guard failedDetours.insert(id).inserted else { return }
        post(.closure, kind: .route, title: "Zamknięta droga na trasie",
             body: "Nie udało się jeszcze wyznaczyć objazdu. Za minutę spróbuję ponownie.")
    }

    func arrived(at destination: String?) {
        clear()
        post(.arrival, kind: .arrival, title: "Jesteś na miejscu", body: destination ?? "")
    }

    func answer(_ action: String, offerID: UUID) {
        switch action {
        case Self.acceptAction: onOfferAnswer?(offerID, true)
        case Self.keepAction: onOfferAnswer?(offerID, false)
        default: break // Dotknięcie otwiera aplikację z tym samym pytaniem.
        }
    }

    private func post(_ slot: Slot, kind: NavigationAlertKind, title: String, body: String,
                      configure: (UNMutableNotificationContent) -> Void = { _ in }) {
        guard kind.isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = "navigation"
        configure(content)
        // Stały identyfikator zastępuje poprzedni komunikat tego rodzaju, zamiast dokładać kolejny.
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: slot.identifier, content: content, trigger: nil))
    }

    private func remove(_ slots: [Slot]) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: slots.map(\.identifier))
    }
}
