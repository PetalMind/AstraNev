import AVFoundation
import Foundation

#if os(iOS)
nonisolated enum VoicePendingGuidancePolicy {
    static func isFresh(updatedUptime: TimeInterval, now: TimeInterval, urgent: Bool) -> Bool {
        let age = now - updatedUptime
        return age >= 0 && age <= (urgent ? 2 : 4)
    }

    static func isObsoleteManeuver(key: String, currentIdentity: String) -> Bool {
        let prefixes = ["maneuver|", "roundabout-enter|", "roundabout-exit|"]
        guard let prefix = prefixes.first(where: { key.hasPrefix($0) }) else { return false }
        let expected = prefix + currentIdentity
        return key != expected && !key.hasPrefix(expected + "|stage-")
    }

    static func supersedes(_ oldKey: String, with newKey: String) -> Bool {
        guard let oldRange = oldKey.range(of: "|stage-", options: .backwards),
              let newRange = newKey.range(of: "|stage-", options: .backwards),
              oldKey[..<oldRange.lowerBound] == newKey[..<newRange.lowerBound],
              let oldStage = Int(oldKey[oldRange.upperBound...]),
              let newStage = Int(newKey[newRange.upperBound...]) else { return false }
        return newStage > oldStage
    }
}
#endif

nonisolated enum VoiceVerbosity: String, CaseIterable, Identifiable {
    case concise
    case standard
    case detailed

    var id: Self { self }

    var title: String {
        switch self {
        case .concise: "Mała"
        case .standard: "Standardowa"
        case .detailed: "Szczegółowa"
        }
    }

    var detail: String {
        switch self {
        case .concise: "Manewry, fotoradary, wypadki, zamknięcia, korki i wysiadanie na następnym przystanku."
        case .standard: "Pełne prowadzenie, ważne ostrzeżenia drogowe i korki."
        case .detailed: "Jak standardowa, a do tego znaki, zmiany ograniczeń, pogoda i wcześniejsze zapowiedzi rond."
        }
    }

    func includesManeuverStage(_ stage: Int) -> Bool {
        switch self {
        case .concise: stage != 1
        case .standard, .detailed: true
        }
    }

    func includesAlightingStage(_ remainingStops: Int) -> Bool {
        self != .concise || remainingStops == 1
    }

    func includes(_ type: RoadAlertType) -> Bool {
        switch self {
        case .concise:
            (type.isEnforcement && type != .averageSpeedEnd) || type == .roadClosed || type == .accident
        case .standard:
            // Other signs and limits are visible on the screen and too frequent to read aloud.
            type.isEnforcement || [.stopSign, .accident, .roadworks, .roadClosed, .railwayCrossing,
                                   .schoolZone, .dangerousCurve].contains(type)
        case .detailed:
            type.isVoiceAnnounceable
        }
    }

    func includes(_ category: TrafficIncidentCategory) -> Bool {
        switch self {
        case .concise:
            [.accident, .dangerousConditions, .ice, .laneClosed, .roadClosed, .flooding]
                .contains(category)
        case .standard:
            [.accident, .dangerousConditions, .ice, .fog, .laneClosed, .roadClosed, .roadWorks,
             .flooding, .brokenDownVehicle].contains(category)
        case .detailed:
            category != .unknown
        }
    }
}

nonisolated struct VoiceGuidancePreferences: Equatable {
    var isEnabled: Bool
    var verbosity: VoiceVerbosity
    var voiceIdentifier: String?
    var speechRate: Float
    var volume: Float

    static func load() -> Self {
        let defaults = UserDefaults.standard
        let verbosity = defaults.string(forKey: "voiceVerbosity")
            .flatMap(VoiceVerbosity.init(rawValue:)) ?? .standard
        let storedRate = defaults.object(forKey: "voiceSpeechRate") as? Double
        let storedVolume = defaults.object(forKey: "voiceVolume") as? Double
        return Self(
            isEnabled: defaults.object(forKey: "voiceEnabled") as? Bool ?? true,
            verbosity: verbosity,
            voiceIdentifier: defaults.string(forKey: "voiceIdentifier"),
            speechRate: Float(min(0.62, max(0.38, storedRate ?? 0.5))),
            volume: Float(min(1, max(0, storedVolume ?? 1)))
        )
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(isEnabled, forKey: "voiceEnabled")
        defaults.set(verbosity.rawValue, forKey: "voiceVerbosity")
        if let voiceIdentifier {
            defaults.set(voiceIdentifier, forKey: "voiceIdentifier")
        } else {
            defaults.removeObject(forKey: "voiceIdentifier")
        }
        defaults.set(Double(speechRate), forKey: "voiceSpeechRate")
        defaults.set(Double(volume), forKey: "voiceVolume")
    }
}

private enum VoiceAnnouncementPriority: Int, Comparable {
    case informational = 0
    case safety = 1
    case navigation = 2
    case maneuverNow = 3
    case critical = 4

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    var bypassesCooldown: Bool { self == .critical || self == .maneuverNow }
}

private struct VoiceAnnouncement {
    let key: String
    let text: String
    let priority: VoiceAnnouncementPriority
    let enqueuedAt: Date
#if os(iOS)
    var updatedUptime = ProcessInfo.processInfo.systemUptime
#endif
}

@MainActor
final class VoiceGuidanceEngine {
    private let scheduler = VoiceAnnouncementScheduler()
#if os(iOS)
    private var trafficKeysByReportID: [String: String] = [:]
#endif
    private(set) var preferences: VoiceGuidancePreferences
    private var awaitsFirstInstruction = true
    private var isSignalLost = false
    private var signalLossNumber = 0

    init(preferences: VoiceGuidancePreferences = .load()) {
        self.preferences = preferences
        scheduler.updatePreferences(preferences)
    }

    func updatePreferences(_ preferences: VoiceGuidancePreferences) {
        self.preferences = preferences
        scheduler.updatePreferences(preferences)
    }

    func setEnabled(_ enabled: Bool) {
        preferences.isEnabled = enabled
        scheduler.setEnabled(enabled)
    }

    func reset(preservingSpokenAnnouncements: Bool = false) {
#if os(iOS)
        if !preservingSpokenAnnouncements { trafficKeysByReportID.removeAll() }
#endif
        awaitsFirstInstruction = true
        isSignalLost = false
        scheduler.reset(preservingSpokenAnnouncements: preservingSpokenAnnouncements)
    }

    /// `following` is the manoeuvre after this one; `quality.nextTurnDistance` tells how close it is.
    func announce(_ maneuver: Maneuver, coordinate: Coordinate?, distance: Double, speed: Double,
                  quality: GuidanceQuality? = nil, lanes: LaneGuidance? = nil, following: Maneuver? = nil) {
        let identity = maneuverIdentity(maneuver, coordinate: coordinate)
#if os(iOS)
        scheduler.retainCurrentManeuver(identity: identity)
#endif
        // A street changing its name needs no action from the driver.
        guard ![.becomes, .start, .startRight, .startLeft].contains(maneuver.kind) else { return }
        let quality = quality ?? GuidanceQualityEngine.evaluate(maneuver: maneuver, followingDistance: nil, speed: speed)
        guard let stage = quality.stage(at: distance) else {
            announceContinuation(distance: distance, preparation: quality.preparationDistance, identity: identity)
            return
        }
        awaitsFirstInstruction = false
        let chained = VoiceGuidancePhrases.chained(following, distance: quality.nextTurnDistance, speed: speed)
        switch maneuver.kind {
        case .roundaboutEnter:
            // One announcement close enough to choose a lane; the detailed mode adds an early one.
            guard stage > 0 || preferences.verbosity == .detailed else { return }
            enqueueManeuver(key: "roundabout-enter|\(identity)|stage-\(min(stage, 1))",
                            text: sentence(maneuver, distance: stage == 2 ? nil : distance, following: following),
                            lanes: stage == 2 ? nil : VoiceGuidancePhrases.lanes(lanes, for: maneuver), chained: nil, urgent: stage == 2)
            return
        case .roundaboutExit:
            guard stage == 2 else { return }
            scheduler.discardQueuedAnnouncements(withPrefix: "roundabout-enter|")
            enqueueManeuver(key: "roundabout-exit|\(identity)", text: "Zjedź z ronda.",
                            lanes: nil, chained: chained, urgent: true)
            return
        case .destination, .destinationRight, .destinationLeft:
            // The arrival message follows, so one notice about the side is enough.
            guard stage == 1 else { return }
        default:
            guard preferences.verbosity.includesManeuverStage(stage) else { return }
        }
        let text = stage == 2
            ? VoiceGuidancePhrases.action(maneuver).map { $0 + "." } ?? sentence(maneuver, distance: nil)
            : sentence(maneuver, distance: distance)
        enqueueManeuver(key: "maneuver|\(identity)|stage-\(stage)", text: text,
                        lanes: stage == 2 ? nil : VoiceGuidancePhrases.lanes(lanes, for: maneuver), chained: stage == 0 ? nil : chained, urgent: stage == 2)
    }

    private func sentence(_ maneuver: Maneuver, distance: Double?, following: Maneuver? = nil) -> String {
        let text = VoiceGuidancePhrases.full(maneuver, following: following).map { $0 + "." }
            ?? maneuver.spokenInstruction
        return VoiceGuidancePhrases.sentence(text, distance: distance)
    }

    private func enqueueManeuver(key: String, text: String, lanes: String?, chained: String?, urgent: Bool) {
        scheduler.enqueue(key: key, text: [text, lanes, chained].compactMap { $0 }.joined(separator: " "),
                          priority: urgent ? .maneuverNow : .navigation)
    }

    /// Confirms the road right after starting or rerouting and before a long quiet stretch.
    private func announceContinuation(distance: Double, preparation: Double, identity: String) {
        guard preferences.verbosity != .concise, distance.isFinite,
              distance >= (awaitsFirstInstruction ? preparation + 150 : 3_000) else { return }
        awaitsFirstInstruction = false
        scheduler.enqueue(key: "continue|\(identity)",
                          text: "Kontynuuj przez \(VoiceGuidancePhrases.length(distance)).", priority: .navigation)
    }

    /// An intermediate stop is not a router manoeuvre, so it needs its own notice.
    func announceStop(named name: String, isCharging: Bool, distance: Double, id: UUID) {
        guard distance.isFinite, (0...400).contains(distance) else { return }
        scheduler.enqueue(key: "stop|\(id)",
                          text: VoiceGuidancePhrases.sentence("\(isCharging ? "Ładowanie" : "Postój"): \(name).", distance: distance),
                          priority: .navigation)
    }

    func announceTransit(_ instruction: String, key: String, urgent: Bool = false) {
        scheduler.enqueue(key: key, text: instruction, priority: urgent ? .maneuverNow : .navigation)
    }

    func shouldAnnounceAlighting(remainingStops: Int) -> Bool {
        preferences.verbosity.includesAlightingStage(remainingStops)
    }

    func announce(_ alert: RoadSafetyAlert, distance: Double, speed: Double) {
#if os(iOS)
        if alert.type == .congestion || alert.type == .roadClosed {
            announceTrafficNotice(alert.type == .congestion ? .jam : .roadClosed,
                                  coordinate: alert.coordinate, distance: distance, reportID: alert.id)
            return
        }
#endif
        guard preferences.verbosity.includes(alert.type),
              let stage = RoadAlertVoicePolicy.stage(distance: distance, speed: speed,
                                                     isEnforcement: alert.type.isEnforcement),
              // The end of a measured section matters only when it is reached.
              alert.type != .averageSpeedEnd || stage == 1 else { return }
        let eventIdentity = voiceEventIdentity(kind: voiceEventKind(for: alert.type),
                                               coordinate: alert.coordinate)
        scheduler.enqueue(
            key: "road-event|\(eventIdentity)|stage-\(stage)",
            text: VoiceGuidancePhrases.sentence(VoiceGuidancePhrases.alert(alert) + ".",
                                                distance: stage == 0 ? distance : nil),
            priority: alert.type == .roadClosed ? .critical : .safety
        )
    }

    func announce(_ incident: TrafficIncident, distance: Double, speed: Double) {
#if os(iOS)
        if incident.isActive(), let category = incident.trafficNoticeCategory {
            announceTrafficNotice(category, coordinate: incident.coordinate, distance: distance,
                                  reportID: incident.id, delaySeconds: incident.delaySeconds)
            // A grouped incident can also carry a distinct safety warning.
            if incident.cause.label == nil && (incident.category == category || incident.category == .cluster ||
                incident.category == .unknown) { return }
        }
#endif
        guard incident.isActive(),
              preferences.verbosity.includes(incident.category) ||
                (preferences.verbosity != .concise && (incident.severity == .major || incident.cause.label != nil)),
              RoadAlertVoicePolicy.stage(distance: distance, speed: speed, isEnforcement: false) != nil else { return }
        let isCritical = incident.isRoadClosure ||
            ((incident.category == .accident || incident.category == .dangerousConditions || incident.category == .ice)
                && incident.affectsRouting && incident.severity == .major && distance <= 300)
        let eventIdentity = voiceEventIdentity(kind: voiceEventKind(for: incident.category),
                                               coordinate: incident.coordinate)
        // Provider descriptions can be long or repeat the title; they stay on the screen.
        scheduler.enqueue(
            key: "road-event|\(eventIdentity)|stage-0",
            text: VoiceGuidancePhrases.sentence(incident.alertTitle + ".", distance: distance),
            priority: isCritical ? .critical : .safety
        )
    }

#if os(iOS)
    func trafficNotice(_ category: TrafficIncidentCategory, coordinate: Coordinate, distance: Double,
                       reportID: String? = nil, delaySeconds: Int? = nil) -> (key: String, text: String)? {
        guard preferences.isEnabled, preferences.volume > 0, coordinate.isValidValhallaCoordinate,
              (0...1_200).contains(distance), category == .jam || category == .roadClosed else { return nil }
        var event = category == .jam ? "Zaczyna się korek" : "Droga jest zamknięta"
        if category == .jam, let delaySeconds, delaySeconds >= 120 {
            event += ", opóźnienie około \(VoiceGuidancePhrases.minutes(Double(delaySeconds)))"
        }
        let text = VoiceGuidancePhrases.sentence(event + ".", distance: distance)
        // Nearby and route reports can give different coordinates for the same ID.
        // Other sources at the same point share the initial geographic key.
        let geographicKey = "traffic|\(voiceEventIdentity(kind: category.rawValue, coordinate: coordinate))"
        if let reportID {
            let identity = "\(category.rawValue)|\(reportID)"
            if let known = trafficKeysByReportID[identity] { return (known, text) }
            trafficKeysByReportID[identity] = geographicKey
        }
        return (geographicKey, text)
    }

    private func announceTrafficNotice(_ category: TrafficIncidentCategory, coordinate: Coordinate,
                                       distance: Double, reportID: String, delaySeconds: Int? = nil) {
        if let notice = trafficNotice(category, coordinate: coordinate, distance: distance,
                                      reportID: reportID, delaySeconds: delaySeconds) {
            scheduler.enqueue(key: notice.key, text: notice.text, priority: .safety)
        }
    }
#endif

    func announceArrival(destination: Destination?) {
        let destinationKey = destination.map {
            "\(Int(($0.coordinate.latitude * 10_000).rounded()))-\(Int(($0.coordinate.longitude * 10_000).rounded()))"
        } ?? "unknown"
        scheduler.enqueue(key: "arrival|\(destinationKey)", text: "Jesteś na miejscu.", priority: .critical)
    }

    func announceFasterRoute(savedSeconds: TimeInterval, routeID: UUID) {
        guard savedSeconds >= 120 else { return }
        scheduler.enqueue(key: "faster-route|\(routeID)",
            text: "Wybrano szybszą trasę. Oszczędzisz około \(VoiceGuidancePhrases.minutes(savedSeconds)).",
            priority: .navigation)
    }

    func announceReroute(number: Int) {
        awaitsFirstInstruction = true
        // Call before publishing the new progress, so the first instruction follows this message.
        scheduler.enqueue(key: "reroute|\(number)", text: "Nowa trasa.", priority: .navigation)
    }

    func announceRerouteFailure(afterReroute number: Int) {
        scheduler.enqueue(key: "reroute-failed|\(number)",
                          text: "Nie udało się wyznaczyć nowej trasy. Spróbuję ponownie.", priority: .navigation)
    }

    /// Called every second while the signal is missing; the key keeps it to one message per gap.
    func announceSignalLost() {
        guard preferences.verbosity != .concise else { return }
        isSignalLost = true
        scheduler.enqueue(key: "signal-lost|\(signalLossNumber)", text: "Brak sygnału GPS.", priority: .safety)
    }

    func announceSignalRestored() {
        guard isSignalLost else { return }
        isSignalLost = false
        let wasSpoken = scheduler.hasSpoken("signal-lost|\(signalLossNumber)")
        signalLossNumber += 1
        guard wasSpoken else { return }
        scheduler.enqueue(key: "signal-restored|\(signalLossNumber)", text: "Sygnał GPS wrócił.", priority: .safety)
    }

    func announceSpeedLimitExceeded(limit: Int, at date: Date) {
        scheduler.enqueue(key: "speed-limit|\(limit)|\(Int(date.timeIntervalSince1970))",
                          text: "Zwolnij. Ograniczenie do \(limit).", priority: .safety)
    }

    private func voiceEventKind(for type: RoadAlertType) -> String {
        switch type {
        case .roadworks: "roadWorks"
        case .congestion: "jam"
        default: type.rawValue
        }
    }

    private func voiceEventKind(for category: TrafficIncidentCategory) -> String {
        category.rawValue
    }

    private func voiceEventIdentity(kind: String, coordinate: Coordinate) -> String {
        // Provider IDs can change between nearby and route requests. A small spatial
        // bucket keeps one physical event on one voice key without merging events on
        // different road sections.
        let latitude = Int((coordinate.latitude * 10_000).rounded())
        let longitude = Int((coordinate.longitude * 10_000).rounded())
        return "\(kind)|\(latitude)|\(longitude)"
    }

    private func maneuverIdentity(_ maneuver: Maneuver, coordinate: Coordinate?) -> String {
        let street = (maneuver.streetName ?? "")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let place: String
        if let coordinate {
            place = "\(Int((coordinate.latitude * 10_000).rounded()))-\(Int((coordinate.longitude * 10_000).rounded()))"
        } else {
            place = "unknown"
        }
        return "\(maneuver.kind.rawValue)|\(street)|\(place)"
    }
}

@MainActor
private final class VoiceAnnouncementScheduler: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var enabled = true
    private var speechRate: Float = 0.5
    private var volume: Float = 1
    private var voiceIdentifier: String?
    private var spokenKeys: Set<String> = []
    private var pendingKeys: Set<String> = []
    private var queue: [VoiceAnnouncement] = []
    private var current: VoiceAnnouncement?
    private var currentUtterance: AVSpeechUtterance?
    private var currentUtteranceID: ObjectIdentifier?
    private var currentDidStart = false
    private var speechGeneration = 0
    private var lastSpeechEndedAt = Date.distantPast
    private var cooldownTask: Task<Void, Never>?
    private var startWatchdogTask: Task<Void, Never>?
    private var audioSessionActive = false
#if os(iOS)
    private let audioOwner = UUID()
    private var isWaitingForAudio = false
#endif

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func updatePreferences(_ preferences: VoiceGuidancePreferences) {
        speechRate = min(0.62, max(0.38, preferences.speechRate))
        volume = min(1, max(0, preferences.volume))
        voiceIdentifier = preferences.voiceIdentifier
        setEnabled(preferences.isEnabled)
    }

    func setEnabled(_ enabled: Bool) {
        guard self.enabled != enabled else { return }
        self.enabled = enabled
        guard !enabled else { return }
        stopImmediately()
    }

    func reset(preservingSpokenAnnouncements: Bool) {
        cooldownTask?.cancel()
        cooldownTask = nil
        startWatchdogTask?.cancel()
        startWatchdogTask = nil
        queue.removeAll()
        pendingKeys.removeAll()
        if !preservingSpokenAnnouncements { spokenKeys.removeAll() }
        speechGeneration &+= 1
        synthesizer.stopSpeaking(at: .immediate)
        current = nil
        currentUtterance = nil
        currentUtteranceID = nil
        currentDidStart = false
        lastSpeechEndedAt = .distantPast
#if os(iOS)
        deactivateAudioSession()
#endif
    }

    func hasSpoken(_ key: String) -> Bool { spokenKeys.contains(key) }

    func discardQueuedAnnouncements(withPrefix prefix: String) {
        let obsolete = queue.filter { $0.key.hasPrefix(prefix) }
        for announcement in obsolete {
            pendingKeys.remove(announcement.key)
            spokenKeys.insert(announcement.key)
        }
        queue.removeAll { $0.key.hasPrefix(prefix) }
    }

    func enqueue(key: String, text: String, priority: VoiceAnnouncementPriority) {
#if os(iOS)
        guard enabled, !text.isEmpty, !spokenKeys.contains(key) else { return }
        discardSupersededAnnouncements(by: key)
        if pendingKeys.contains(key) {
            let refreshed = VoiceAnnouncement(key: key, text: text, priority: priority, enqueuedAt: Date())
            if current?.key == key && isWaitingForAudio { current = refreshed }
            if let index = queue.firstIndex(where: { $0.key == key }) { queue[index] = refreshed }
            return
        }
#else
        guard enabled, !text.isEmpty,
              !spokenKeys.contains(key), !pendingKeys.contains(key) else { return }
#endif
        let announcement = VoiceAnnouncement(key: key, text: text, priority: priority, enqueuedAt: Date())

        if let current, canInterrupt(with: priority, current: current.priority) ||
            (!currentDidStart && priority > current.priority) {
            interruptCurrent(startNext: false)
        } else if current != nil || !queue.isEmpty {
            guard priority != .informational else { return }
            queue.append(announcement)
            pendingKeys.insert(key)
            sortQueue()
            if priority.bypassesCooldown {
                cooldownTask?.cancel()
                cooldownTask = nil
                pump()
            }
            return
        }

        queue.append(announcement)
        pendingKeys.insert(key)
        sortQueue()
        pump()
    }

    private func canInterrupt(with new: VoiceAnnouncementPriority,
                              current: VoiceAnnouncementPriority) -> Bool {
        switch new {
        case .critical:
            true
        case .maneuverNow:
            current == .safety || current == .informational
        case .safety:
            current == .informational
        case .navigation, .informational:
            false
        }
    }

    private func sortQueue() {
        queue.sort {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            return $0.enqueuedAt < $1.enqueuedAt
        }
    }

    private func pump() {
        guard enabled, current == nil, !queue.isEmpty else { return }
#if os(iOS)
        let now = ProcessInfo.processInfo.systemUptime
        let expired = queue.filter {
            !VoicePendingGuidancePolicy.isFresh(updatedUptime: $0.updatedUptime, now: now,
                                                urgent: $0.priority.bypassesCooldown)
        }
        for announcement in expired { pendingKeys.remove(announcement.key) }
        queue.removeAll { announcement in expired.contains { $0.key == announcement.key } }
#endif
        guard let next = queue.first else { return }
        if !next.priority.bypassesCooldown {
            // Guidance may follow almost at once; warnings leave the driver a moment of silence.
            let pause = next.priority == .navigation ? 0.8 : 2.5
            let remaining = pause - Date().timeIntervalSince(lastSpeechEndedAt)
            if remaining > 0 {
                guard cooldownTask == nil else { return }
                cooldownTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(remaining))
                    guard !Task.isCancelled, let self else { return }
                    self.cooldownTask = nil
                    self.pump()
                }
                return
            }
        }

        cooldownTask?.cancel()
        cooldownTask = nil
        current = queue.removeFirst()
        currentDidStart = false
        let utterance = makeUtterance(for: current!.text)
        currentUtterance = utterance
        currentUtteranceID = ObjectIdentifier(utterance)
        let identifier = currentUtteranceID!
        let generation = speechGeneration
#if os(iOS)
        activateAudioSessionAndSpeak(utterance, identifier: identifier, generation: generation)
#else
        synthesizer.speak(utterance)
        scheduleStartWatchdog(for: identifier)
#endif
    }

    private func makeUtterance(for text: String) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = currentVoice()
        utterance.rate = speechRate
        utterance.volume = volume
        return utterance
    }

    private func currentVoice() -> AVSpeechSynthesisVoice? {
        if let identifier = voiceIdentifier,
           let voice = AVSpeechSynthesisVoice(identifier: identifier) {
            return voice
        }
        return AVSpeechSynthesisVoice(language: "pl-PL")
    }

    private func speak(_ utterance: AVSpeechUtterance, identifier: ObjectIdentifier) {
        guard currentUtteranceID == identifier, enabled else { return }
        synthesizer.speak(utterance)
        scheduleStartWatchdog(for: identifier)
    }

    private func scheduleStartWatchdog(for identifier: ObjectIdentifier) {
        startWatchdogTask?.cancel()
        startWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, let self,
                  self.currentUtteranceID == identifier, !self.currentDidStart else { return }
            self.synthesizer.stopSpeaking(at: .immediate)
            self.finishCurrent(identifier: identifier, didSpeak: false)
        }
    }

#if os(iOS)
    private func discardSupersededAnnouncements(by key: String) {
        let obsolete = queue.filter { VoicePendingGuidancePolicy.supersedes($0.key, with: key) }
        for announcement in obsolete {
            pendingKeys.remove(announcement.key)
            spokenKeys.insert(announcement.key)
        }
        queue.removeAll { announcement in obsolete.contains { $0.key == announcement.key } }
        if isWaitingForAudio, let current,
           VoicePendingGuidancePolicy.supersedes(current.key, with: key) {
            spokenKeys.insert(current.key)
            interruptCurrent(startNext: false)
        }
    }

    func retainCurrentManeuver(identity: String) {
        let obsolete = queue.filter {
            VoicePendingGuidancePolicy.isObsoleteManeuver(key: $0.key, currentIdentity: identity)
        }
        for announcement in obsolete { pendingKeys.remove(announcement.key) }
        queue.removeAll { announcement in obsolete.contains { $0.key == announcement.key } }
        if isWaitingForAudio, let current,
           VoicePendingGuidancePolicy.isObsoleteManeuver(key: current.key, currentIdentity: identity) {
            interruptCurrent(startNext: false)
        }
    }

    private func activateAudioSessionAndSpeak(_ utterance: AVSpeechUtterance,
                                              identifier: ObjectIdentifier,
                                              generation: Int) {
        guard currentUtteranceID == identifier, speechGeneration == generation, enabled else { return }
        guard let current,
              VoicePendingGuidancePolicy.isFresh(updatedUptime: current.updatedUptime,
                                                  now: ProcessInfo.processInfo.systemUptime,
                                                  urgent: current.priority.bypassesCooldown) else {
            // Expiration releases its key; only fresh navigation progress may recreate it.
            finishCurrent(identifier: identifier, didSpeak: false)
            return
        }
        do {
            let granted = try VoiceAudioCoordinator.shared.beginGuidance(
                owner: audioOwner, urgent: current.priority.bypassesCooldown,
                onInterrupted: { [weak self] in
                    guard let self else { return }
                    self.interruptCurrent(startNext: false)
                    self.audioSessionActive = false
                    // Defer until the new microphone owner has installed its lease.
                    Task { @MainActor [weak self] in
                        await Task.yield()
                        self?.pump()
                    }
                })
            if granted {
                isWaitingForAudio = false
                audioSessionActive = true
                // Rebuild from the most recent GPS update after any audio wait.
                let freshUtterance = makeUtterance(for: current.text)
                let freshID = ObjectIdentifier(freshUtterance)
                currentUtterance = freshUtterance
                currentUtteranceID = freshID
                speak(freshUtterance, identifier: freshID)
            } else {
                isWaitingForAudio = true
                // Retain the instruction while a short voice dialog owns audio.
                // Its generation prevents delayed work after stop/rerouting/mute.
                cooldownTask?.cancel()
                cooldownTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled, let self else { return }
                    self.cooldownTask = nil
                    self.activateAudioSessionAndSpeak(utterance, identifier: identifier, generation: generation)
                }
            }
        } catch {
            audioSessionActive = false
            VoiceAudioCoordinator.shared.endGuidance(owner: audioOwner)
            finishCurrent(identifier: identifier, didSpeak: false)
        }
    }

    private func deactivateAudioSession() {
        isWaitingForAudio = false
        audioSessionActive = false
        VoiceAudioCoordinator.shared.endGuidance(owner: audioOwner)
    }
#endif

    private func interruptCurrent(startNext: Bool) {
        guard let current else { return }
        pendingKeys.remove(current.key)
        speechGeneration &+= 1
        startWatchdogTask?.cancel()
        startWatchdogTask = nil
        synthesizer.stopSpeaking(at: .immediate)
        self.current = nil
        currentUtterance = nil
        currentUtteranceID = nil
        currentDidStart = false
#if os(iOS)
        deactivateAudioSession()
#endif
        if startNext { pump() }
    }

    private func stopImmediately() {
        cooldownTask?.cancel()
        cooldownTask = nil
        startWatchdogTask?.cancel()
        startWatchdogTask = nil
        speechGeneration &+= 1
        queue.removeAll()
        pendingKeys.removeAll()
        synthesizer.stopSpeaking(at: .immediate)
        current = nil
        currentUtterance = nil
        currentUtteranceID = nil
        currentDidStart = false
#if os(iOS)
        deactivateAudioSession()
#endif
    }

    private func finishCurrent(identifier: ObjectIdentifier, didSpeak: Bool) {
        guard currentUtteranceID == identifier, let current else { return }
        if didSpeak { spokenKeys.insert(current.key) }
        pendingKeys.remove(current.key)
        startWatchdogTask?.cancel()
        startWatchdogTask = nil
        self.current = nil
        currentUtterance = nil
        currentUtteranceID = nil
        currentDidStart = false
        if didSpeak { lastSpeechEndedAt = Date() }
#if os(iOS)
        deactivateAudioSession()
#endif
        pump()
    }

    private func handleDidStart(identifier: ObjectIdentifier) {
        guard currentUtteranceID == identifier, let current else { return }
        // Mark the key as consumed as soon as audio actually starts. If a higher
        // priority alert interrupts this utterance, the old event must not be
        // re-enqueued on the next GPS update and sound like a loop.
        spokenKeys.insert(current.key)
        currentDidStart = true
        startWatchdogTask?.cancel()
        startWatchdogTask = nil
    }

    private func handleDidFinish(identifier: ObjectIdentifier) {
        finishCurrent(identifier: identifier, didSpeak: true)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didStart utterance: AVSpeechUtterance) {
        let identifier = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.handleDidStart(identifier: identifier) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didFinish utterance: AVSpeechUtterance) {
        let identifier = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.handleDidFinish(identifier: identifier) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didCancel utterance: AVSpeechUtterance) {
        let identifier = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.finishCurrent(identifier: identifier, didSpeak: false) }
    }
}
