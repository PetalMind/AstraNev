import SwiftUI
import UIKit

private struct AppScene: View {
    let appPhase: ScenePhase
    let dependencies: AppDependencies

    var body: some View {
        ContentView(dependencies: dependencies)
            .environment(\.locale, PolishRegionalFormat.locale)
            .task {
                #if DEBUG
                guard !IOSDebugDrivingScenario.isEnabled else { return }
                #endif
                dependencies.navigationStore.setAppIsForeground(appPhase == .active)
                dependencies.navigationStore.startLocation()
                updateScreenIdleTimer()
                // Let SwiftUI present the scene before preparing historical GPS data.
                await Task.yield()
                guard !Task.isCancelled else { return }
                await dependencies.recoverDrivingHistoryAfterLaunch()
            }
            .onChange(of: appPhase) { previous, phase in
                #if DEBUG
                guard !IOSDebugDrivingScenario.isEnabled else { return }
                #endif
                // Przy powrocie z tła ekran widać, zanim aplikacja stanie się aktywna,
                // więc mapa musi już wtedy pokazywać obecne miejsce.
                dependencies.navigationStore.setAppIsForeground(
                    phase == .active || (phase == .inactive && previous == .background))
                updateScreenIdleTimer()
                if phase == .background { BackgroundMaintenance.schedule() }
            }
            .onChange(of: dependencies.navigationStore.state.status) { _, _ in
                updateScreenIdleTimer()
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
                dependencies.navigationStore.refreshEnergyPolicy()
            }
            .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
                dependencies.navigationStore.refreshEnergyPolicy()
            }
    }

    private func updateScreenIdleTimer() {
        let status = dependencies.navigationStore.state.status
        UIApplication.shared.isIdleTimerDisabled = appPhase == .active &&
            (status == .navigating || status == .rerouting)
    }
}

@main
struct NaviAstraApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var dependencies = AppDependencies.live()

    init() {
        TripNotificationDelegate.shared.install()
        BackgroundMaintenance.register()
        // Zgłaszanie zdarzeń usunięto w 1.1.206; plik zawiera pozycje GPS i nie ma już ekranu do jego skasowania.
        try? FileManager.default.removeItem(at: .applicationSupportDirectory
            .appending(path: "NaviAstra/local-road-reports.json"))
        // To samo dotyczy zapisów diagnostyki tras, usuniętych w 1.1.208.
        try? FileManager.default.removeItem(at: .applicationSupportDirectory
            .appending(path: "RoutingDiagnostics"))
    }

    var body: some Scene {
        WindowGroup {
#if DEBUG
            if CommandLine.arguments.contains("--podglad-karty-postoju") {
                ParkedCarSheetPreview()
            } else {
                AppScene(appPhase: scenePhase, dependencies: dependencies)
            }
#else
            AppScene(appPhase: scenePhase, dependencies: dependencies)
#endif
        }
    }
}
