import SwiftUI

/// Układ narzędzi mapy podczas jazdy samochodem.
/// W pionie telefonu stoją w kolumnie przy prawej krawędzi, w poziomie w jednym rzędzie.
nonisolated enum DrivingControlsLayout {
    static let spacing: CGFloat = 10

    static func isVertical(screenHeight: CGFloat) -> Bool { screenHeight >= 500 }

    /// Mniejsze telefony zachowują wolne miejsce między kolumną i kartą manewru.
    static func target(screenHeight: CGFloat) -> CGFloat { screenHeight < 700 ? 48 : 56 }

    /// Pas po prawej stronie, którego nie zajmują komunikaty stojące obok kolumny.
    static func reservedWidth(screenHeight: CGFloat) -> CGFloat {
        isVertical(screenHeight: screenHeight) ? target(screenHeight: screenHeight) + spacing : 0
    }
}

extension ContentView {
    @ViewBuilder
    func drivingMapControls(screenHeight: CGFloat) -> some View {
        if DrivingControlsLayout.isVertical(screenHeight: screenHeight) {
            // Kolumna stoi nad panelem i nie zajmuje wysokości, więc kamera nie odsuwa
            // z jej powodu znacznika auta. Środek nad panelem należy do nazwy ulicy.
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 0)
                .overlay(alignment: .bottomTrailing) {
                    drivingControlsColumn(target: DrivingControlsLayout.target(screenHeight: screenHeight))
                }
        } else {
            TimelineView(.periodic(from: .now, by: 5)) { context in
                ViewThatFits(in: .horizontal) {
                    drivingMapControlsRow(at: context.date, condensed: false)
                    drivingMapControlsRow(at: context.date, condensed: true)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Prędkość i limit w pionie telefonu: lewa krawędź, tuż pod kartą manewru, z dala od strzałki
    /// i nazwy ulicy. Nie zajmuje wysokości, więc nie zmienia marginesów kamery.
    @ViewBuilder
    func drivingSpeedOverlay(availableHeight: CGFloat) -> some View {
        if availableHeight >= 60 {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 0)
                .overlay(alignment: .topLeading) {
                    TimelineView(.periodic(from: .now, by: 5)) { context in
                        ViewThatFits(in: .vertical) {
                            speedCard(at: context.date, compact: true, vertical: true)
                            speedCard(at: context.date, compact: true, condensed: true)
                        }
                    }
                    .frame(height: availableHeight, alignment: .topLeading)
                }
                .allowsHitTesting(false)
        }
    }

    /// Pełna kolumna mieści się tylko nad zwiniętym panelem. Wyżej zostaje sam przycisk mapy.
    private var showsNavigationTools: Bool {
        let panelIsLow = placeStore.selectedMapPlaces.isEmpty
            ? navigationPanelDetent == .peek : selectedMapPlaceDetent == .peek
        return panelIsLow && !isMapBottomSheetDragging
    }

    private func drivingControlsColumn(target: CGFloat) -> some View {
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: DrivingControlsLayout.spacing) {
                if showsNavigationTools {
                    drivingTools(size: target)
                        .transition(.opacity)
                }
                mapPositionControl(size: target)
            }
        }
        .fixedSize()
        .animation(reduceMotion ? nil : AstraGlass.snappy, value: showsNavigationTools)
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
                    drivingTools(size: controlSize)
                        .fixedSize()
                    mapPositionControl(size: controlSize)
                }
            }
        }
    }

    /// Tylko działania potrzebne w trakcie jazdy. Wygląd i warstwy mapy są w panelu podróży.
    private func drivingTools(size: CGFloat) -> some View {
        voiceGuidanceControl(size: size)
            .buttonStyle(.plain)
            .astraGlass(Circle(), interactive: true)
    }

    private func voiceGuidanceControl(size: CGFloat) -> some View {
        Button {
            navigationStore.setVoiceEnabled(!navigationStore.state.voiceEnabled)
        } label: {
            mapToolLabel(
                symbol: navigationStore.state.voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                secondary: !navigationStore.state.voiceEnabled, size: size)
        }
        .accessibilityLabel(navigationStore.state.voiceEnabled
            ? "Wyłącz komunikaty głosowe" : "Włącz komunikaty głosowe")
        .accessibilityValue(navigationStore.state.voiceEnabled ? "Włączone" : "Wyłączone")
    }

    func mapControl(compact: Bool) -> some View {
        let layout = compact
            ? AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            : AnyLayout(VStackLayout(alignment: .center, spacing: 12))
        // Pieszo i rowerem nad średnim panelem stoi jeszcze karta manewru.
        let showsTools = compact || !isNavigating || navigationStore.state.transportMode == .transit
            || showsNavigationTools

        return HStack(alignment: .bottom) {
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 12) {
                layout {
                    if showsTools { mapTools(compact: compact).transition(.opacity) }
                    mapPositionControl(size: 52)
                }
            }
            .fixedSize()
            .animation(reduceMotion ? nil : AstraGlass.snappy, value: showsTools)
        }
    }

    /// Jedna kapsuła szkła na wszystkie narzędzia mapy, bez linii podziału.
    private func mapTools(compact: Bool) -> some View {
        let controlSize: CGFloat = 50
        let layout = compact
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 0))

        return layout {
            Menu { mapLayerMenuActions } label: {
                mapToolLabel(symbol: "square.3.layers.3d", size: controlSize)
            }
            .accessibilityLabel("Wygląd i warstwy mapy")

            if !isNavigating || placeStore.parkedCar != nil {
                parkingMapControl(size: controlSize)
            }

            if isNavigating {
                if navigationStore.state.transportMode == .walking {
                    mapARNavigationControl
                }
                voiceGuidanceControl(size: controlSize)
            }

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
            .contextMenu {
                saveParkingButton
                restoreParkedCarButton
            }
        } else {
            Button(action: saveCurrentParkedCar) {
                mapToolLabel(symbol: "parkingsign.circle", secondary: isLocatingParkedCar, size: size)
                    .symbolEffect(.pulse, isActive: isLocatingParkedCar && !reduceMotion)
            }
            .disabled(isLocatingParkedCar)
            .contextMenu { restoreParkedCarButton }
            .accessibilityLabel("Tu zaparkowałem")
            .accessibilityHint("Zapisz bieżącą pozycję samochodu")
        }
    }

    private var saveParkingButton: some View {
        Button("Tu zaparkowałem", systemImage: "parkingsign.circle", action: saveCurrentParkedCar)
            .disabled(isLocatingParkedCar)
    }

    func mapToolLabel(symbol: String, secondary: Bool = false, size: CGFloat = 50) -> some View {
        Image(systemName: symbol)
            .font(.system(size: max(18, size * 0.36), weight: .semibold))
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

    /// Podczas prowadzenia pokazuje całą trasę, a po przesunięciu mapy wraca do auta.
    private func mapPositionControl(size: CGFloat) -> some View {
        let isFollowing = isNavigating && navigationStore.state.cameraState.usesNavigationPerspective
        let needsReturn = isNavigating && !isFollowing

        return Button {
            if isFollowing, navigationStore.state.route != nil {
                navigationStore.showRouteOverview()
            } else if isNavigating || navigationStore.state.cameraState == .routeOverview {
                navigationStore.returnToFollow()
            } else if navigationStore.state.route != nil {
                navigationStore.showRouteOverview()
            } else {
                navigationStore.returnToFollow()
            }
        } label: {
            AstraFloatingLabel(
                symbol: needsReturn ? "location.north.fill"
                    : isFollowing ? "point.topleft.down.to.point.bottomright.curvepath"
                    : navigationStore.state.cameraState == .routeOverview || navigationStore.state.route == nil
                        ? "location.fill" : "point.topleft.down.to.point.bottomright.curvepath",
                tint: needsReturn ? nil : .astraLocation, fill: needsReturn ? .accentColor : nil, size: size)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(isNavigating ? "Wróć do nawigacji" : "Moja pozycja", systemImage: "location.fill") {
                navigationStore.returnToFollow()
            }
            saveParkingButton
            restoreParkedCarButton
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
            ? (needsReturn ? "Wróć do prowadzenia" : "Pokaż całą trasę")
            : (navigationStore.state.route == nil ? "Moja pozycja"
               : (navigationStore.state.cameraState == .routeOverview ? "Wróć do mapy" : "Przegląd trasy")))
        .accessibilityHint(isFollowing
            ? "Pokazuje pozostały przebieg trasy na mapie"
            : isNavigating ? "Ustawia kamerę na bieżącej pozycji i kierunku podróży"
            : "Przełącza między mapą i przeglądem trasy")
    }
}
