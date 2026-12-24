import AVFoundation

/// Rozłączenie z CarPlay, Bluetooth lub USB. System nie odróżnia radia w aucie od słuchawek,
/// dlatego sygnał liczy się tylko podczas prowadzenia samochodem.
@MainActor
final class CarAudioDisconnectObserver {
    private var observer: NSObjectProtocol?

    func start(_ onDisconnect: @escaping @MainActor () -> Void) {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            let previous = note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
            let carPorts: [AVAudioSession.Port] = [.carAudio, .bluetoothA2DP, .bluetoothHFP, .usbAudio]
            guard reason == .oldDeviceUnavailable,
                  previous?.outputs.contains(where: { carPorts.contains($0.portType) }) == true else { return }
            Task { @MainActor in onDisconnect() }
        }
    }
}
