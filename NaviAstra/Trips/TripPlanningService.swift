import Foundation
import Observation
import UserNotifications

@MainActor @Observable
final class TripPlanningService {
    static let shared = TripPlanningService()
    private(set) var trips: [PlannedTrip] = []
    private(set) var refreshingIDs: Set<UUID> = []
    var errorMessage: String?
    var reminderMessage: String?
    private(set) var remindersDenied = false
    var requestedTripID: UUID?
    private let fileURL: URL
    private let routingDependencies: NavigationSessionDependencies?
    private var canWrite = true
    private let scheduler = TripReminderScheduler()
    private var scheduling = false
    private var scheduleAgain = false

    init(directory: URL? = nil, routingDependencies: NavigationSessionDependencies? = nil) {
        self.routingDependencies = routingDependencies
        let directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NaviAstra", isDirectory: true)
        fileURL = directory.appendingPathComponent("planned-trips.json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let data = try Data(contentsOf: fileURL)
                // Retired plans must not prevent the remaining plans from loading or be rerouted as a different mode.
                if let records = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                   records.contains(where: { $0["transportMode"] as? String == "parkRide" }) {
                    let supported = records.filter { $0["transportMode"] as? String != "parkRide" }
                    let supportedData = try JSONSerialization.data(withJSONObject: supported)
                    let decoded = try JSONDecoder().decode([PlannedTrip].self, from: supportedData)
                    let archiveURL = directory.appendingPathComponent("planned-trips-retired-mode-\(UUID().uuidString).json")
                    try FileManager.default.copyItem(at: fileURL, to: archiveURL)
                    try supportedData.write(to: fileURL, options: .atomic)
                    trips = decoded
                    errorMessage = "Plany podróży z wycofanym trybem transportu przeniesiono do lokalnego archiwum. Pozostałe plany są dostępne."
                    Task { await reschedule() }
                } else {
                    trips = try JSONDecoder().decode([PlannedTrip].self, from: data)
                }
            }
        } catch {
            canWrite = false
            errorMessage = "Nie udało się wczytać planowanych podróży. Zapis wstrzymany, aby zachować dane: \(error.localizedDescription)"
        }
    }

    var upcomingTrips: [PlannedTrip] {
        trips.filter { !$0.occurrences(after: Date()).isEmpty }.sorted {
            ($0.occurrences(after: Date()).first ?? .distantFuture) < ($1.occurrences(after: Date()).first ?? .distantFuture)
        }
    }

    @discardableResult func save(_ trip: PlannedTrip) -> Bool {
        var updated = trips
        if let index = updated.firstIndex(where: { $0.id == trip.id }) { updated[index] = trip }
        else { updated.append(trip) }
        return persist(updated)
    }

    func delete(_ id: UUID) {
        if persist(trips.filter { $0.id != id }) { Task { await reschedule() } }
    }

    func complete(_ id: UUID, occurrence: Date) {
        guard var trip = trips.first(where: { $0.id == id }) else { return }
        trip.completedOccurrence = occurrence
        trip.estimate = nil
        scheduler.cancelSnooze(of: id)
        if save(trip) { Task { await refreshUpcoming(force: true) } }
    }

    /// Kierowca już jedzie do tego miejsca, więc przypomnienie o wyjeździe nie jest potrzebne.
    func completeReminder(for destination: Destination, now: Date = Date()) {
        guard let trip = trips.first(where: { trip in
            trip.isQuickReminder && trip.destination.coordinate == destination.coordinate
                && trip.occurrences(after: now).first.flatMap { trip.departure(for: $0) }
                    .map { abs($0.timeIntervalSince(now)) <= 7_200 } == true
        }), let occurrence = trip.occurrences(after: now).first else { return }
        complete(trip.id, occurrence: occurrence)
    }

    private func persist(_ updated: [PlannedTrip]) -> Bool {
        guard canWrite else { return false }
        do {
            try JSONEncoder().encode(updated).write(to: fileURL, options: .atomic)
            trips = updated
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Nie udało się zapisać podróży: \(error.localizedDescription)"
            return false
        }
    }

    func enableReminders() async {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            reminderMessage = granted ? nil : "Powiadomienia są wyłączone. Możesz włączyć je w ustawieniach systemu."
        } catch { reminderMessage = error.localizedDescription }
        await reschedule()
    }

    func refreshUpcoming(force: Bool = false) async {
        for trip in upcomingTrips {
            guard !Task.isCancelled else { return }
            let occurrence = trip.occurrences(after: Date()).first
            let age = trip.estimate.map { Date().timeIntervalSince($0.updatedAt) } ?? .infinity
            let near = (trip.departure(for: occurrence ?? .distantFuture) ?? .distantFuture).timeIntervalSinceNow < 3_600
            if force || trip.estimate?.occurrence != occurrence || age > (near ? 300 : 3_600) {
                await refresh(trip.id)
            }
        }
        await reschedule()
    }

    func refresh(_ id: UUID) async {
        guard !refreshingIDs.contains(id), let original = trips.first(where: { $0.id == id }),
              let occurrence = original.occurrences(after: Date()).first else { return }
        refreshingIDs.insert(id)
        defer { refreshingIDs.remove(id) }
        var updated = original
        do {
            let result = try await calculateResult(original, occurrence: occurrence)
            let route = result.route
            try Task.checkCancellation()
            guard RoutedTravelMetrics(time: route.expectedTravelTime, distance: route.distance) != nil,
                  route.expectedTravelTime > 0 else { throw RoutingError.invalidResponse }
            updated.estimate = original.makeEstimate(for: occurrence, route: route, travelSeconds: result.duration,
                currentTraffic: result.measured, matched: result.matched, trafficNote: result.note)
            updated.refreshError = nil
        } catch is CancellationError { return }
        catch { updated.refreshError = "Nie udało się odświeżyć trasy: \(error.localizedDescription)" }
        // A route response must not resurrect a deleted or edited plan.
        guard trips.first(where: { $0.id == id }) == original else { return }
        guard save(updated) else { return }
        await reschedule()
        if let estimate = updated.estimate, updated.refreshError == nil,
           original.skipsReminder(from: original.departure(for: occurrence), to: estimate.departure, now: Date()) {
            await scheduler.announceEarlierDeparture(of: updated, estimate: estimate)
        }
    }

    func calculate(_ trip: PlannedTrip, occurrence: Date, now: Bool = false) async throws -> (NavigationRoute, Bool) {
        let result = try await calculateResult(trip, occurrence: occurrence, now: now)
        return (result.route, result.matched)
    }

    private struct Calculation {
        let route: NavigationRoute
        let matched: Bool
        let duration: TimeInterval
        var measured = false
        var note: String?
    }

    private func calculateResult(_ trip: PlannedTrip, occurrence: Date, now: Bool = false) async throws -> Calculation {
        let endpoint = URL(string: UserDefaults.standard.string(forKey: "routingServer") ?? "")
            ?? URL(string: "https://valhalla1.openstreetmap.de")!
        let session = NavigationSession(dependencies: routingDependencies ?? .live(routeEndpoint: endpoint, trafficAPIKey: TrafficCredential.read(),
            transitProvider: TransitousRouteProvider(), transitDataProvider: TransitousTransitDataProvider()))
        session.plannedTripCalculation = true
        session.state.transportMode = trip.transportMode
        session.state.routingPreferences = trip.preferences
        session.state.routeOrigin = RoutePoint(trip.origin, source: .savedPlace)
        session.state.waypoints = trip.waypoints
        session.state.journeyTimeMode = now ? .now : (trip.timing == .arrival ? .arriveBy : .departAt)
        session.state.journeyTargetTime = trip.timing == .arrival
            ? occurrence.addingTimeInterval(-Double(trip.bufferMinutes + trip.stopMinutes) * 60) : occurrence
        if trip.transportMode == .transit, !trip.waypoints.isEmpty {
            throw TripPlanningError.message("Postoje pośrednie są obsługiwane dla auta, roweru i podróży pieszych.")
        }
        let personalized = trip.preferences.advanced.effectiveRoutePreference == .personalized
        await RoadRoutingContext.$allowsPersonalization.withValue(personalized) { await session.preview(trip.destination) }
        try Task.checkCancellation()
        guard session.state.status == .routePreview else {
            throw TripPlanningError.message(session.state.errorMessage ?? "Trasa jest niedostępna.")
        }
        let selected = trip.preferredOption(in: session.state.routeOptions)
        guard let route = selected.route else { throw RoutingError.invalidResponse }
        let baseline = Calculation(route: route, matched: selected.matched, duration: route.expectedTravelTime)
        let proposedDeparture = trip.timing == .departure ? occurrence
            : occurrence.addingTimeInterval(-route.expectedTravelTime - Double(trip.bufferMinutes + trip.stopMinutes) * 60)
        guard trip.transportMode == .car, now || proposedDeparture.timeIntervalSinceNow < 3_600,
              let provider = session.trafficProvider else { return baseline }

        var candidates = session.state.routeOptions
        var knownClosures: [String: ConfirmedRoadClosure] = [:]
        var savedVariantClosed = false
        func preferredOpenOption(in options: [NavigationRoute], measuredTravelTimes: [UUID: TimeInterval] = [:])
            -> (route: NavigationRoute?, matched: Bool) {
            let option = trip.preferredOption(in: options, measuredTravelTimes: measuredTravelTimes)
            // A detour can still pass near every saved fingerprint point.
            return (option.route, option.matched && !savedVariantClosed)
        }
        for attempt in 0...1 {
            try Task.checkCancellation()
            let previousAvoidances = try knownClosures.values.filter { $0.isFresh() }.map { try $0.avoidance() }
            candidates = candidates.filter { route in !previousAvoidances.contains { $0.intersects(route) } }
            guard !candidates.isEmpty else {
                throw TripPlanningError.message("Nie znaleziono przejezdnego objazdu zamkniętej drogi. Plan pozostaje zapisany.")
            }
            let snapshots: [UUID: TrafficSnapshot]
            do {
                snapshots = try await TrafficRouteEvaluator.snapshots(for: candidates, provider: provider,
                    isNavigating: false, isForeground: false, wholeRoute: true, requireComparableCoverage: false)
            } catch is CancellationError { throw CancellationError() }
            catch {
                let fallback = preferredOpenOption(in: candidates)
                guard let route = fallback.route else { throw RoutingError.invalidResponse }
                return Calculation(route: route, matched: fallback.matched, duration: route.expectedTravelTime,
                    note: "Dane o ruchu są niedostępne. Użyto czasu silnika tras.")
            }
            for candidate in candidates {
                guard let traffic = snapshots[candidate.id] else { continue }
                for closure in ConfirmedRoadClosure.evidence(in: traffic, route: candidate) {
                    knownClosures[closure.id] = closure
                }
            }
            let avoidances = try knownClosures.values.filter { $0.isFresh() }.map { try $0.avoidance() }
            let openRoutes = candidates.filter { route in !avoidances.contains { $0.intersects(route) } }
            if attempt == 0, !trip.preferredRoute.isEmpty, baseline.matched,
               !openRoutes.contains(where: { $0.id == baseline.route.id }) {
                savedVariantClosed = true
            }
            if openRoutes.isEmpty {
                guard attempt == 0 else {
                    throw TripPlanningError.message("Nie znaleziono przejezdnego objazdu zamkniętej drogi. Plan pozostaje zapisany.")
                }
                await RoadRoutingContext.$closurePolygons.withValue(avoidances.flatMap(\.polygons)) {
                    await RoadRoutingContext.$allowsPersonalization.withValue(personalized) {
                        await session.preview(trip.destination)
                    }
                }
                try Task.checkCancellation()
                guard session.state.status == .routePreview else {
                    throw TripPlanningError.message("Nie udało się wyznaczyć objazdu zamkniętej drogi. Plan pozostaje zapisany.")
                }
                candidates = session.state.routeOptions
                continue
            }
            guard TrafficRouteEvaluator.hasComparableCoverage(routes: openRoutes, traffic: snapshots, wholeRoute: true) else {
                let fallback = preferredOpenOption(in: openRoutes)
                guard let route = fallback.route else { throw RoutingError.invalidResponse }
                let note = knownClosures.isEmpty
                    ? "Pomiary ruchu nie pozwalają porównać wariantów. Użyto czasu silnika tras."
                    : "Wybrano trasę omijającą zamknięcie. Czas oparto na danych silnika tras."
                return Calculation(route: route, matched: fallback.matched, duration: route.expectedTravelTime, note: note)
            }
            let preference = trip.preferences.advanced.effectiveRoutePreference
            let ranked = personalized
                ? DrivingLearningEngine.shared.ranked(openRoutes, preference: preference, traffic: snapshots,
                                                       date: now ? Date() : occurrence)
                : RouteScoringEngine.ranked(openRoutes, preference: preference, traffic: snapshots)
            let durations = Dictionary(uniqueKeysWithValues: ranked.map { route in
                (route.id, RoadRouteETA.estimate(route, from: 0, traffic: snapshots[route.id]))
            })
            let chosen = preferredOpenOption(in: ranked, measuredTravelTimes: durations)
            guard let route = chosen.route, let duration = durations[route.id], duration.isFinite else {
                throw RoutingError.invalidResponse
            }
            let note = !chosen.matched && !trip.preferredRoute.isEmpty
                ? "Zmieniono zapisany wariant z powodu zamknięcia lub wyraźnie krótszego czasu jazdy."
                : "Czas uwzględnia porównywalne pomiary ruchu dla dostępnych wariantów."
            return Calculation(route: route, matched: chosen.matched, duration: duration, measured: true, note: note)
        }
        throw RoutingError.invalidResponse
    }

    func reschedule() async {
        if scheduling { scheduleAgain = true; return }
        scheduling = true
        defer { scheduling = false }
        repeat {
            scheduleAgain = false
            do { reminderMessage = try await scheduler.replace(trips: trips) }
            catch { reminderMessage = "Nie udało się ustawić przypomnień: \(error.localizedDescription)" }
            remindersDenied = await UNUserNotificationCenter.current().notificationSettings()
                .authorizationStatus == .denied
        } while scheduleAgain && !Task.isCancelled
    }
}

enum TripPlanningError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(message) = self { return message }; return nil }
}

/// One delegate handles foreground delivery and cold-launch notification actions.
final class TripNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = TripNotificationDelegate()
    func install() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: TripReminderScheduler.category, actions: [
                UNNotificationAction(identifier: "open-trip", title: "Otwórz trasę", options: [.foreground]),
                UNNotificationAction(identifier: TripReminderScheduler.snoozeAction, title: "Przypomnij za 10 min")
            ], intentIdentifiers: []),
            NavigationNotifier.offerCategory
        ])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // Na ekranie jazdy to samo pokazuje już karta nawigacji.
        completionHandler(notification.request.identifier.hasPrefix(NavigationNotifier.prefix) ? [] : [.banner, .sound])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let request = response.notification.request
        let action = response.actionIdentifier
        let info = request.content.userInfo
        guard action != UNNotificationDismissActionIdentifier else { completionHandler(); return }
        if action == TripReminderScheduler.snoozeAction {
            TripReminderScheduler.snooze(request, in: center) { completionHandler() }
            return
        }
        let offerID = (info[NavigationNotifier.offerIDKey] as? String).flatMap { UUID(uuidString: $0) }
        let tripID = (info["tripID"] as? String).flatMap { UUID(uuidString: $0) }
        let opensParkedCar = info[ParkedCarReminder.carIDKey] != nil
        Task { @MainActor in
            if let offerID {
                NavigationNotifier.shared.answer(action, offerID: offerID)
            } else if let tripID {
                TripPlanningService.shared.requestedTripID = tripID
            } else if opensParkedCar {
                ParkedCarReminder.shared.opensCard = true
            }
            completionHandler()
        }
    }
}

@MainActor struct TripReminderScheduler {
    nonisolated static let category = "planned-trip"
    nonisolated static let snoozeAction = "snooze-trip"
    nonisolated private static let snoozePrefix = "naviastra.trip-snooze."
    nonisolated private static let changePrefix = "naviastra.trip-change."
    private let prefix = "naviastra.trip."

    /// Odłożenie powtarza to samo powiadomienie. Usunięcie planu usuwa także jego odłożone przypomnienie.
    nonisolated static func snooze(_ request: UNNotificationRequest, in center: UNUserNotificationCenter,
                                   completion: @escaping @Sendable () -> Void) {
        let trip = request.content.userInfo["tripID"] as? String ?? request.identifier
        center.add(UNNotificationRequest(identifier: snoozePrefix + trip, content: request.content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false))) { _ in completion() }
    }

    func cancelSnooze(of tripID: UUID) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [Self.snoozePrefix + tripID.uuidString])
    }

    /// Dłuższa trasa przesunęła wyjazd przed zaplanowane przypomnienie.
    func announceEarlierDeparture(of trip: PlannedTrip, estimate: PlannedTrip.Estimate, now: Date = Date()) async {
        let zone = trip.calendar.timeZone
        let content = UNMutableNotificationContent()
        let travel = TravelDurationFormatter.string(minutes: Int(ceil(estimate.travelSeconds / 60)))
        if estimate.departure <= now {
            content.title = "Wyjedź teraz · \(trip.displayTitle)"
            content.body = trip.transportMode == .transit
                ? "Połączenie na czas już odjeżdża. Sprawdź aktualne odjazdy."
                : "Trasa zajmuje teraz \(travel). U celu około \(PolishRegionalFormat.time(now.addingTimeInterval(estimate.travelSeconds + Double(trip.stopMinutes) * 60), timeZone: zone))."
        } else {
            content.title = "Wyjedź wcześniej, o \(PolishRegionalFormat.time(estimate.departure, timeZone: zone)) · \(trip.displayTitle)"
            content.body = "Trasa zajmuje teraz \(travel)."
        }
        content.sound = .default
        content.categoryIdentifier = Self.category
        content.userInfo = ["tripID": trip.id.uuidString]
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: Self.changePrefix + trip.id.uuidString, content: content, trigger: nil))
    }

    func replace(trips: [PlannedTrip]) async throws -> String? {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let settings = await center.notificationSettings()
        let own = pending.filter { $0.identifier.hasPrefix(prefix) }.map(\.identifier)
        let delivered = await center.deliveredNotifications()
        let validIDs = Set(trips.map { $0.id.uuidString })
        func isStale(_ request: UNNotificationRequest) -> Bool {
            [prefix, Self.snoozePrefix, Self.changePrefix].contains { request.identifier.hasPrefix($0) }
                && !validIDs.contains(request.content.userInfo["tripID"] as? String ?? "")
        }
        center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request).filter(isStale).map(\.identifier))
        center.removePendingNotificationRequests(withIdentifiers: pending.filter(isStale).map(\.identifier))
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            center.removePendingNotificationRequests(withIdentifiers: own)
            return trips.contains(where: { !$0.reminderMinutes.isEmpty }) ? "Powiadomienia są wyłączone. Plan pozostaje zapisany." : nil
        }
        let requests = requests(for: trips, now: Date())
        // Reserve room for unrelated application reminders, schedule nearest ones first.
        let available = max(0, 60 - pending.filter { !$0.identifier.hasPrefix(prefix) }.count)
        let scheduled = Array(requests.sorted(by: { $0.0 < $1.0 }).prefix(available))
        let retained = Set(scheduled.map { $0.1.identifier })
        center.removePendingNotificationRequests(withIdentifiers: own.filter { !retained.contains($0) })
        for (_, request) in scheduled {
            try Task.checkCancellation()
            try await center.add(request)
        }
        return requests.count > available ? "Ustawiono najbliższe przypomnienia. Kolejne uzupełnimy po otwarciu aplikacji lub odświeżeniu w tle." : nil
    }
    func requests(for trips: [PlannedTrip], now: Date) -> [(Date, UNNotificationRequest)] {
        var requests: [(Date, UNNotificationRequest)] = []
        for trip in trips where !trip.reminderMinutes.isEmpty {
            for occurrence in trip.occurrences(after: now) {
                guard let departure = trip.departure(for: occurrence) else { continue }
                for minutes in trip.reminderMinutes.sorted() {
                    let date = departure.addingTimeInterval(-Double(minutes) * 60)
                    guard date > now else { continue }
                    let content = UNMutableNotificationContent()
                    content.title = minutes == 0 ? "Czas wyjechać · \(trip.displayTitle)" : "Podróż · \(trip.displayTitle)"
                    let place = trip.displayTitle == trip.destination.name ? "" : "\(trip.destination.name). "
                    content.body = place + "Wyjazd około \(PolishRegionalFormat.time(departure, timeZone: trip.calendar.timeZone))."
                    if let estimate = trip.estimate {
                        content.body += " Czas trasy: \(TravelDurationFormatter.string(minutes: Int(ceil(estimate.travelSeconds / 60))))."
                    }
                    if trip.refreshError != nil { content.body += " Czas może być nieaktualny." }
                    content.sound = .default
                    content.categoryIdentifier = Self.category
                    content.userInfo = ["tripID": trip.id.uuidString]
                    let trigger = UNCalendarNotificationTrigger(dateMatching: trip.calendar.dateComponents(
                        [.timeZone, .year, .month, .day, .hour, .minute, .second], from: date), repeats: false)
                    let id = "\(prefix)\(trip.id.uuidString).\(Int(occurrence.timeIntervalSince1970)).\(minutes)"
                    requests.append((date, UNNotificationRequest(identifier: id, content: content, trigger: trigger)))
                }
            }
        }
        return requests
    }

}
