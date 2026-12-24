import Foundation
import Observation
import UserNotifications

/// Jedno powiadomienie o końcu opłaconego parkowania.
@MainActor @Observable
final class ParkedCarReminder {
    static let shared = ParkedCarReminder()
    nonisolated static let carIDKey = "parkedCarID"
    private static let identifier = "naviastra.parking"

    private(set) var isDenied = false
    /// Dotknięcie powiadomienia otwiera kartę auta.
    var opensCard = false
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Gdy na wcześniejsze przypomnienie jest już za późno, zostaje sama godzina końca.
    static func fireDate(for car: ParkedCar, now: Date = Date()) -> Date? {
        guard let expiry = car.parkingExpiresAt, let minutes = car.parkingReminderMinutes, expiry > now else { return nil }
        let early = expiry.addingTimeInterval(-Double(minutes) * 60)
        return early > now ? early : expiry
    }

    /// Zgodę na powiadomienia można zmienić w ustawieniach systemu już po zapisaniu czasu.
    func refresh(_ car: ParkedCar) async {
        guard let expiry = car.parkingExpiresAt, let minutes = car.parkingReminderMinutes else { return }
        let center = UNUserNotificationCenter.current()
        isDenied = await center.notificationSettings().authorizationStatus == .denied
        guard !isDenied, expiry.addingTimeInterval(-Double(minutes) * 60) > .now else { return }
        let pending = await center.pendingNotificationRequests().contains { $0.identifier == Self.identifier }
        if !pending { sync(car) }
    }

    func sync(_ car: ParkedCar?) {
        let previous = task
        previous?.cancel()
        task = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
            guard let car, let expiry = car.parkingExpiresAt, let date = Self.fireDate(for: car) else {
                if car?.parkingExpiresAt == nil {
                    center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
                }
                return
            }
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            isDenied = !granted
            guard granted, !Task.isCancelled else { return }
            let content = UNMutableNotificationContent()
            content.title = date < expiry ? "Parkowanie kończy się o \(PolishRegionalFormat.time(expiry))" : "Czas parkowania minął"
            content.body = [car.address, car.parkingDetails].compactMap { $0 }.joined(separator: " · ")
            if content.body.isEmpty { content.body = "Otwórz kartę auta, żeby przedłużyć czas lub wrócić do samochodu." }
            content.sound = .default
            content.userInfo = [Self.carIDKey: car.id.uuidString]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger))
        }
    }
}
