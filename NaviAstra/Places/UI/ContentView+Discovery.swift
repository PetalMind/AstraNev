import SwiftUI
import AVFoundation
#if os(iOS)
import UIKit
#endif

extension ContentView {
    var arLaunchReadinessTaskKey: String {
        let state = navigationStore.state
        let coordinate = state.location?.coordinate
        let latitudeBucket = coordinate.map { Int(($0.latitude * 100).rounded()) } ?? 0
        let longitudeBucket = coordinate.map { Int(($0.longitude * 100).rounded()) } ?? 0
        return "\(latitudeBucket):\(longitudeBucket):\(String(describing: state.gpsQuality)):\(state.route?.id.uuidString ?? "none"): \(state.progress?.nextManeuver?.id ?? -1)"
    }

    func discoveryPanel(compact: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: AstraGlass.Space.section) {
            searchButton
            if !compact {
#if os(iOS)
                recentParkingSuggestion
#endif
                discoveryFavorites
                discoveryCategories
                discoveryRecents
                discoveryLibrary
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, compact ? 14 : 24)
    }

    private var discoveryFavorites: some View {
        VStack(alignment: .leading, spacing: 12) {
            AstraSectionHeader("Ulubione") {
                discoveryLink("Wszystkie", accessibility: "Zobacz wszystkie ulubione") {
                    appRouter.present(.favorites)
                }
            }
            if savedPlaceShortcuts.isEmpty {
                Button(action: beginFavoriteSearch) {
                    AstraRow("Dodaj Dom lub Pracę",
                             subtitle: "Zapisane adresy będą zawsze pod ręką",
                             symbol: "plus") { EmptyView() }
                        .padding(14)
                        .astraPlate(radius: AstraGlass.Radius.card)
                }
                .buttonStyle(.astraPress)
            } else {
                quickDestinationShelf(savedPlaceShortcuts)
            }
        }
    }

    private var discoveryCategories: some View {
        VStack(alignment: .leading, spacing: 12) {
            AstraSectionHeader("W pobliżu")
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach([NearbyPlaceCategory.fuel, .charging, .parking, .food, .parcels]) { category in
                        Button { presentNearby(category) } label: {
                            AstraChip(title: category.title, symbol: category.symbol,
                                      tint: Color.naviPOI(category.markerKind))
                        }
                        .buttonStyle(.astraPress)
                        .accessibilityHint("Wyszukaj \(category.title.lowercased()) w pobliżu")
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .accessibilityLabel("Miejsca w pobliżu")
        }
    }

    private var discoveryRecents: some View {
        VStack(alignment: .leading, spacing: 12) {
            AstraSectionHeader("Ostatnie miejsca")
            let recent = Array(recentPlaceShortcuts.prefix(3))
            if recent.isEmpty {
                Text("Ostatnio wybrane miejsca pojawią się tutaj.")
                    .font(.subheadline)
                    .foregroundStyle(Color.naviTextSecondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(recent) { shortcut in
                        recentPlaceRow(shortcut)
                        if shortcut.id != recent.last?.id { AstraRowDivider() }
                    }
                }
                .padding(.horizontal, 14)
                .astraPlate(radius: AstraGlass.Radius.card)
            }
        }
    }

    private var discoveryLibrary: some View {
        VStack(spacing: 0) {
            discoveryLibraryRow("Zaplanowane podróże", symbol: "calendar", tint: .astraRoute) {
                appRouter.present(.plannedTrips)
            }
            AstraRowDivider()
            discoveryLibraryRow("Historia podróży", symbol: "clock.arrow.circlepath", tint: .accentColor) {
                appRouter.present(.history)
            }
            AstraRowDivider()
            discoveryLibraryRow("Paliwo i koszty jazdy",
                                subtitle: energyStore.selectedVehicle?.name ?? "Dodaj pojazd",
                                symbol: "fuelpump.fill", tint: .astraSuccess) {
                appRouter.present(.energy)
            }
        }
        .padding(.horizontal, 14)
        .astraPlate(radius: AstraGlass.Radius.card)
    }

    private func discoveryLibraryRow(_ title: String, subtitle: String? = nil, symbol: String, tint: Color,
                                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            AstraRow(title, subtitle: subtitle, symbol: symbol, tint: tint)
                .padding(.vertical, 10)
        }
        .buttonStyle(.astraPress)
    }

    private func discoveryLink(_ title: String, accessibility: String,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                Image(systemName: "chevron.right").font(.caption.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .frame(minHeight: AstraGlass.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel(accessibility)
    }

    @ViewBuilder
    var nearbyTransitCard: some View {
        if let stop = navigationStore.state.nearbyTransitStop,
           !navigationStore.state.nearbyTransitDepartures.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Button { openTransitStop(stop) } label: {
                    AstraRow(stop.name, subtitle: "Dojście: trasa niewyznaczona", symbol: "tram.fill")
                }
                .buttonStyle(.astraPress)
                ForEach(navigationStore.state.nearbyTransitDepartures.prefix(3)) { departure in
                    AstraRowDivider(inset: 0)
                    Button { openTransitDeparture(departure) } label: {
                        TimelineView(.periodic(from: .now, by: 20)) { context in
                            HStack(spacing: 10) {
                                AstraLineBadge(line: departure.line, color: mapTransitColor(departure.colorHex))
                                Text(departure.destination).font(.subheadline.weight(.medium)).lineLimit(1)
                                Spacer(minLength: 3)
                                Text(transitETA(departure.estimatedDeparture, now: context.date))
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(transitDelayColor(departure.delaySeconds))
                            }
                            .frame(maxWidth: .infinity, minHeight: AstraGlass.target, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                    }
                    .buttonStyle(.astraPress)
                }
            }
            .astraCard(padding: 14)
        }
    }

    func transitETA(_ departure: Date, now: Date) -> String {
        let minutes = Int(ceil(departure.timeIntervalSince(now) / 60))
        return minutes <= 0 ? "teraz" : time(TimeInterval(minutes * 60))
    }

    func transitDelayColor(_ seconds: Int?) -> Color {
        guard let seconds else { return .primary }
        guard seconds > 0 else { return .secondary }
        let minutes = seconds / 60
        if minutes > 5 { return Color(naviHex: NaviAstraColorPalette.danger) }
        if minutes >= 3 { return Color(naviHex: NaviAstraColorPalette.warning) }
        return .primary
    }

    func quickDestinationShelf(_ shortcuts: [PlaceShortcut]) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(shortcuts) { shortcut in
                    Button {
                        withAnimation(AstraGlass.spring) { selectDestination(shortcut.destination) }
                    } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            AstraIconTile(symbol: shortcut.symbol, size: 40, filled: true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(shortcut.title)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Color.naviTextPrimary)
                                    .lineLimit(1)
                                Text(quickDestinationCaption(shortcut))
                                    .font(.caption.weight(.medium).monospacedDigit())
                                    .foregroundStyle(Color.naviTextSecondary)
                                    .contentTransition(.numericText())
                                    .lineLimit(2, reservesSpace: true)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .padding(14)
                        .frame(width: 138, alignment: .leading)
                        .astraPlate(radius: AstraGlass.Radius.card)
                        .contentShape(RoundedRectangle(cornerRadius: AstraGlass.Radius.card, style: .continuous))
                    }
                    .buttonStyle(.astraPress)
                    .accessibilityLabel("Pokaż miejsce \(shortcut.title)")
                    .accessibilityValue(quickDestinationCaption(shortcut))
                    .accessibilityHint(shortcut.isRecent ? "Ostatnio wybrane miejsce" : "Zapisane miejsce")
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func quickDestinationCaption(_ shortcut: PlaceShortcut) -> String {
        guard let minutes = shortcut.estimatedMinutes else {
            return quickETAInFlight ? "Obliczanie trasy…" : "Trasa niedostępna"
        }
        return shortcut.estimatedDistanceMeters.map { "\(minutes) min\n\(distance($0))" } ?? "\(minutes) min"
    }

    private func recentPlaceRow(_ shortcut: RecentPlaceShortcut) -> some View {
        Button {
            withAnimation(AstraGlass.spring) { selectDestination(shortcut.destination) }
        } label: {
            AstraRow(shortcut.destination.name,
                     subtitle: shortcut.destination.address ?? "Ostatnio wybrane miejsce",
                     symbol: "clock.arrow.circlepath", tint: .naviTextSecondary) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(recentPlaceTime(shortcut.usedAt, relativeTo: context.date))
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(Color.naviTextSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel("Otwórz ostatnie miejsce: \(shortcut.destination.name)")
        .accessibilityHint(shortcut.destination.address ?? "Ostatnio wybrane miejsce")
    }

    private func recentPlaceTime(_ date: Date, relativeTo now: Date) -> String {
        let elapsed = now.timeIntervalSince(date)
        let totalMinutes = Int(abs(elapsed) / 60)
        guard totalMinutes > 0 else { return "teraz" }

        let value = totalMinutes < 60 ? "\(totalMinutes) min" : "\(totalMinutes / 60) godz."
        return elapsed >= 0 ? "\(value) temu" : "za \(value)"
    }

#if !os(iOS)
    func mapControl(compact: Bool) -> some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
        return HStack(alignment: .bottom) {
#if os(macOS)
            if isNavigating && isOnRoadDrivingLeg {
                VStack(alignment: .leading, spacing: 8) {
                    TimelineView(.periodic(from: .now, by: 5)) { context in
                        speedCard(at: context.date)
                    }
                    navigationRoadAlertsPanel
                }
            }
#endif
            Spacer()
            layout {
                weatherMapControl
                if isNavigating {
#if os(iOS)
                    if navigationStore.state.transportMode == .walking {
                        Button {
                            isARNavigationPresented = true
                        } label: {
                            circleSurface {
                                Image(systemName: "viewfinder")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .overlay {
                                Circle()
                                    .stroke(arLaunchReadiness.color, lineWidth: 3)
                                    .padding(-3)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Otwórz nawigację AR")
                        .accessibilityHint(arLaunchReadiness.explanation)
                        .task(id: arLaunchReadinessTaskKey) {
                            arLaunchReadiness = .checking
                            while !Task.isCancelled {
                                arLaunchReadiness = await ARLaunchReadinessChecker.check(
                                    location: navigationStore.state.location,
                                    route: navigationStore.state.route,
                                    progress: navigationStore.state.progress)
                                // Also expire readiness if GPS stops producing fixes.
                                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                            }
                        }
                    }
#endif
                    Button {
                        navigationStore.setVoiceEnabled(!navigationStore.state.voiceEnabled)
                    } label: {
                        circleSurface {
                            Image(systemName: navigationStore.state.voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(navigationStore.state.voiceEnabled ? Color.accentColor : Color.naviTextSecondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(navigationStore.state.voiceEnabled ? "Wyłącz komunikaty głosowe" : "Włącz komunikaty głosowe")
                } else {
                    mapLayersMenu
                }
                Button {
                    if isNavigating {
                        navigationStore.returnToFollow()
                    } else if navigationStore.state.cameraState == .routeOverview {
                        navigationStore.returnToFollow()
                    } else if navigationStore.state.route != nil {
                        navigationStore.showRouteOverview()
                    } else {
                        navigationStore.returnToFollow()
                    }
                } label: {
                    circleSurface {
                        Image(systemName: isNavigating ? "location.north.fill"
                              : navigationStore.state.cameraState == .routeOverview ? "location.fill" : "scope")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color.naviTextPrimary)
                    }
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(isNavigating ? "Wróć do nawigacji" : "Moja pozycja", systemImage: "location.fill") {
                        navigationStore.returnToFollow()
                    }
                    Button("Tu zaparkowałem", systemImage: "car.side.fill", action: saveCurrentParkedCar)
                        .disabled(currentParkedCarLocation == nil)
                    if navigationStore.state.route != nil {
                        Button("Cała trasa", systemImage: "map") {
                            navigationStore.showRouteOverview()
                        }
                    }
                }
                .accessibilityLabel(isNavigating
                    ? "Wróć do prowadzenia"
                    : (navigationStore.state.route == nil ? "Moja pozycja" : (navigationStore.state.cameraState == .routeOverview ? "Wróć do mapy" : "Przegląd trasy")))
                .accessibilityHint(isNavigating
                    ? "Ustawia kamerę na bieżącej pozycji i kierunku podróży"
                    : "Przełącza między mapą i przeglądem trasy")
                if placeStore.parkedCar != nil {
                    Button { openParkedCarDetails() } label: {
                        circleSurface {
                            Image(systemName: "car.side.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Zaparkowany samochód")
                    .accessibilityHint("Pokaż zapisane miejsce i trasę pieszą do auta")
                }
            }
        }
    }
#endif
}
