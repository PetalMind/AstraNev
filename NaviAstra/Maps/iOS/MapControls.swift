#if os(iOS)
import SwiftUI

extension ContentView {
    func drivingMapControls(at date: Date) -> some View {
        ViewThatFits(in: .horizontal) {
            drivingMapControlsRow(at: date, condensed: false)
            drivingMapControlsRow(at: date, condensed: true)

            VStack(spacing: 8) {
                HStack {
                    speedCard(at: date, compact: true, condensed: true).fixedSize()
                    Spacer(minLength: 8)
                }
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    mapTools(compact: true, controlSize: 44, showsParkedCar: false)
                    mapPositionControl(size: 44)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func drivingMapControlsRow(at date: Date, condensed: Bool) -> some View {
        let controlSize: CGFloat = condensed ? 44 : 50

        return HStack(alignment: .bottom, spacing: condensed ? 4 : 10) {
            speedCard(at: date, compact: true, condensed: condensed)
                .fixedSize()
                .layoutPriority(1)
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: condensed ? 6 : 10) {
                    mapTools(compact: true, controlSize: controlSize, showsParkedCar: false)
                        .fixedSize()
                    mapPositionControl(size: controlSize)
                }
            }
        }
    }

    func mapControl(compact: Bool) -> some View {
        let layout = compact
            ? AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            : AnyLayout(VStackLayout(alignment: .center, spacing: 12))

        return HStack(alignment: .bottom) {
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 12) {
                layout {
                    mapTools(compact: compact)
                    mapPositionControl(size: 52)
                }
            }
            .fixedSize()
        }
    }

    /// Jedna kapsuła szkła na wszystkie narzędzia mapy, bez linii podziału.
    private func mapTools(compact: Bool, controlSize: CGFloat = 50, showsParkedCar: Bool = true) -> some View {
        let layout = compact
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 0))

        return layout {
            Menu { mapLayerMenuActions } label: {
                mapToolLabel(symbol: "square.3.layers.3d", size: controlSize)
            }
            .accessibilityLabel("Wygląd i warstwy mapy")

            if showsParkedCar && (!isNavigating || placeStore.parkedCar != nil) {
                parkingMapControl(size: controlSize)
            }

            if isNavigating {
                if navigationStore.state.transportMode == .walking {
                    mapARNavigationControl
                }
                Button {
                    navigationStore.setVoiceEnabled(!navigationStore.state.voiceEnabled)
                } label: {
                    mapToolLabel(
                        symbol: navigationStore.state.voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                        secondary: !navigationStore.state.voiceEnabled, size: controlSize)
                }
                .accessibilityLabel(navigationStore.state.voiceEnabled
                    ? "Wyłącz komunikaty głosowe" : "Włącz komunikaty głosowe")
                .accessibilityValue(navigationStore.state.voiceEnabled ? "Włączone" : "Wyłączone")
            }

            VoiceAssistantButton(assistant: voiceAssistant, controlSize: controlSize)
        }
        .buttonStyle(.plain)
        .padding(compact ? .horizontal : .vertical, 3)
        .astraGlass(Capsule(), interactive: true)
    }

    @ViewBuilder
    private func parkingMapControl(size: CGFloat) -> some View {
        if placeStore.parkedCar != nil {
            Button { openParkedCarDetails() } label: {
                mapToolLabel(symbol: "car.side.fill", size: size)
            }
            .accessibilityLabel("Zaparkowany samochód")
            .accessibilityHint("Pokaż zapisane miejsce i trasę pieszą do auta")
            .contextMenu { saveParkingButton }
        } else {
            Button(action: saveCurrentParkedCar) {
                mapToolLabel(symbol: "parkingsign.circle", secondary: currentParkedCarLocation == nil, size: size)
            }
            .disabled(currentParkedCarLocation == nil)
            .accessibilityLabel("Tu zaparkowałem")
            .accessibilityHint("Zapisz bieżącą pozycję samochodu")
        }
    }

    private var saveParkingButton: some View {
        Button("Tu zaparkowałem", systemImage: "parkingsign.circle", action: saveCurrentParkedCar)
            .disabled(currentParkedCarLocation == nil)
    }

    func mapToolLabel(symbol: String, secondary: Bool = false, size: CGFloat = 50) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(secondary ? Color.naviTextSecondary : Color.naviTextPrimary)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: size, height: size)
            .contentShape(Rectangle())
    }

    private var mapARNavigationControl: some View {
        Button {
            isARNavigationPresented = true
        } label: {
            mapToolLabel(symbol: "viewfinder")
                .overlay(alignment: .bottom) {
                    Circle()
                        .fill(arLaunchReadiness.color)
                        .frame(width: 5, height: 5)
                        .padding(.bottom, 5)
                        .accessibilityHidden(true)
                }
        }
        .accessibilityLabel("Otwórz nawigację AR")
        .accessibilityHint(arLaunchReadiness.explanation)
        .task(id: arLaunchReadinessTaskKey) {
            arLaunchReadiness = .checking
            while !Task.isCancelled {
                arLaunchReadiness = await ARLaunchReadinessChecker.check(
                    location: navigationStore.state.location,
                    route: navigationStore.state.route,
                    progress: navigationStore.state.progress)
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
    }

    private func mapPositionControl(size: CGFloat) -> some View {
        Button {
            if isNavigating || navigationStore.state.cameraState == .routeOverview {
                navigationStore.returnToFollow()
            } else if navigationStore.state.route != nil {
                navigationStore.showRouteOverview()
            } else {
                navigationStore.returnToFollow()
            }
        } label: {
            AstraFloatingLabel(
                symbol: isNavigating ? "location.north.fill"
                    : navigationStore.state.cameraState == .routeOverview || navigationStore.state.route == nil
                        ? "location.fill" : "point.topleft.down.to.point.bottomright.curvepath",
                tint: .astraLocation, size: size)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(isNavigating ? "Wróć do nawigacji" : "Moja pozycja", systemImage: "location.fill") {
                navigationStore.returnToFollow()
            }
            saveParkingButton
            if placeStore.parkedCar != nil {
                Button("Zaparkowany samochód", systemImage: "car.side.fill") {
                    openParkedCarDetails()
                }
            }
            if navigationStore.state.route != nil {
                Button("Cała trasa", systemImage: "map") {
                    navigationStore.showRouteOverview()
                }
            }
        }
        .accessibilityLabel(isNavigating
            ? "Wróć do prowadzenia"
            : (navigationStore.state.route == nil ? "Moja pozycja"
               : (navigationStore.state.cameraState == .routeOverview ? "Wróć do mapy" : "Przegląd trasy")))
        .accessibilityHint(isNavigating
            ? "Ustawia kamerę na bieżącej pozycji i kierunku podróży"
            : "Przełącza między mapą i przeglądem trasy")
    }
}
#endif
