import SwiftUI
import UIKit
import UserNotifications

/// Wybór powiadomień z jazdy i stan zgody systemu.
struct NotificationSettingsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var authorization: UNAuthorizationStatus?

    var body: some View {
        Form {
            if authorization == .denied || authorization == .notDetermined {
                AstraFormSection {
                    AstraNotice(authorization == .denied ? "Powiadomienia są wyłączone" : "Powiadomienia wymagają zgody",
                                message: authorization == .denied
                                    ? "Włącz je w ustawieniach telefonu, żeby dostawać też przypomnienia o wyjeździe i parkowaniu." : nil,
                                symbol: "bell.slash.fill", tint: .astraWarning) {
                        AstraActionButton(authorization == .denied ? "Otwórz ustawienia telefonu" : "Włącz powiadomienia",
                                          symbol: "bell.badge.fill", kind: .secondary, action: requestAccess)
                    }
                }
            }
            AstraFormSection("Podczas nawigacji", symbol: "location.fill",
                             footer: "Przychodzą tylko wtedy, gdy aplikacja jest w tle lub ekran jest zablokowany. Na szybszą trasę możesz odpowiedzieć od razu z powiadomienia.") {
                ForEach(NavigationAlertKind.allCases) { NotificationToggle(kind: $0) }
            }
            AstraFormSection("Przed podróżą", symbol: "calendar") {
                Text("Przypomnienie o wyjeździe ustawisz przy wyborze godziny w planowaniu trasy albo w zaplanowanej podróży.")
                    .font(.footnote)
                    .foregroundStyle(Color.naviTextSecondary)
            }
        }
        .environment(\.locale, PolishRegionalFormat.locale)
        .formStyle(.grouped)
        .astraScreen()
        .navigationTitle("Powiadomienia")
        .navigationBarTitleDisplayMode(.inline)
        // Zgodę można zmienić w ustawieniach telefonu, więc sprawdzamy ją po każdym powrocie.
        .task(id: scenePhase) { await refreshAuthorization() }
    }

    private func refreshAuthorization() async {
        authorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func requestAccess() {
        if authorization == .denied {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            return
        }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await refreshAuthorization()
        }
    }
}

private struct NotificationToggle: View {
    let kind: NavigationAlertKind
    @AppStorage private var isEnabled: Bool

    init(kind: NavigationAlertKind) {
        self.kind = kind
        _isEnabled = AppStorage(wrappedValue: true, kind.storageKey)
    }

    var body: some View {
        Toggle(kind.title, isOn: $isEnabled)
    }
}
