#if os(iOS)
import AVFoundation

/// Owns the app's audio session while navigation instructions are spoken.
@MainActor
final class VoiceAudioCoordinator {
    static let shared = VoiceAudioCoordinator()

    private struct Guidance {
        let owner: UUID
        let interrupted: () -> Void
    }

    enum AudioError: Error { case unavailable }

    private let session = AVAudioSession.sharedInstance()
    private var guidance: Guidance?
    private var observers: [NSObjectProtocol] = []
    private var sessionInterrupted = false

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
                                            object: session, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor [weak self] in
                self?.handleInterruption(began: raw == AVAudioSession.InterruptionType.began.rawValue)
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
                                            object: session, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleInterruption(began: true)
                self?.sessionInterrupted = false
            }
        })
    }

    /// False means another speaker owns audio; the caller retains its queue.
    func beginGuidance(owner: UUID, onInterrupted: @escaping () -> Void) throws -> Bool {
        guard !sessionInterrupted else { throw AudioError.unavailable }
        if let guidance, guidance.owner != owner { return false }
        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            guidance = nil
            deactivateIfIdle()
            throw AudioError.unavailable
        }
        guidance = Guidance(owner: owner, interrupted: onInterrupted)
        return true
    }

    func endGuidance(owner: UUID) {
        guard guidance?.owner == owner else { return }
        guidance = nil
        deactivateIfIdle()
    }

    private func handleInterruption(began: Bool) {
        sessionInterrupted = began
        guard began else { return }
        let previous = guidance
        guidance = nil
        previous?.interrupted()
        deactivateIfIdle()
    }

    private func deactivateIfIdle() {
        guard guidance == nil else { return }
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }
}
#endif
