import SwiftUI

extension ContentView {
    // Arrival is a parking suggestion only; distance and routing need a live fix.
    var freshParkedCarLocation: NavigationLocation? {
        guard let location = navigationStore.state.location,
              Date().timeIntervalSince(location.timestamp) >= 0,
              Date().timeIntervalSince(location.timestamp) <= 15,
              location.accuracy >= 0, location.accuracy.isFinite,
              location.coordinate.isValidParkedCarCoordinate else { return nil }
        return location
    }

    var currentParkedCarLocation: NavigationLocation? {
        if let location = freshParkedCarLocation { return location }
        if navigationStore.state.status == .arrived,
           navigationStore.state.transportMode == .car,
           let arrival = navigationStore.state.arrivalLocation,
           Date().timeIntervalSince(arrival.timestamp) >= 0,
           Date().timeIntervalSince(arrival.timestamp) <= 15,
           arrival.accuracy >= 0, arrival.accuracy.isFinite,
           arrival.coordinate.isValidParkedCarCoordinate { return arrival }
        return nil
    }

    @ViewBuilder
    var arrivalParkedCarPrompt: some View {
        if navigationStore.state.status == .arrived,
           navigationStore.state.transportMode == .car,
           !arrivalCarPromptDismissed {
            AstraNotice("Zaparkowałeś tutaj?",
                        message: currentParkedCarLocation == nil
                            ? "Czekam na aktualną pozycję GPS."
                            : "Zapisz pozycję auta, żeby łatwo do niego wrócić.",
                        symbol: "car.side.fill", tint: .accentColor) {
                HStack(spacing: 10) {
                    Button { arrivalCarPromptDismissed = true } label: {
                        AstraActionLabel(title: "Nie teraz", kind: .secondary, tint: .naviTextSecondary)
                    }
                    .buttonStyle(.astraPress)
                    AstraActionButton("Zapisz", symbol: "parkingsign", action: saveCurrentParkedCar)
                        .disabled(currentParkedCarLocation == nil)
                        .accessibilityLabel("Zapisz miejsce samochodu")
                }
            }
        }
    }

    var recentParkingSuggestion: some View {
        Group {
            if let expiresAt = parkedCarPromptExpiresAt {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    if context.date < expiresAt &&
                        (navigationStore.state.status != .arrived || arrivalCarPromptDismissed) {
                        Button(action: saveCurrentParkedCar) {
                            Label("Tu zaparkowałem", systemImage: "car.side.fill")
#if os(iOS)
                                .font(.headline)
                                .foregroundStyle(Color.accentColor)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .astraPlate(in: Capsule(), tint: .accentColor)
#else
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 46)
                                .background(Color.accentColor, in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                                .shadow(color: .black.opacity(0.2), radius: 12, y: 5)
#endif
                        }
                        .buttonStyle(.plain)
                        .disabled(currentParkedCarLocation == nil)
                        .opacity(currentParkedCarLocation == nil ? 0.58 : 1)
                    }
                }
            }
        }
    }

    @ViewBuilder
    var parkedCarToastView: some View {
        if let parkedCarToast {
            VStack(alignment: .leading, spacing: 12) {
                AstraRow("Samochód zapisany",
                         subtitle: parkedCarToast.gpsAccuracy.map { "Dokładność GPS ±\($0.formatted(.number.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale))) m" }
                            ?? "Punkt wybrany na mapie",
                         symbol: "checkmark", tint: .astraSuccess, filledIcon: true) { EmptyView() }
                HStack(spacing: 8) {
                    Button { undoParkedCarSave() } label: { AstraChip(title: "Cofnij", symbol: "arrow.uturn.backward") }
                    Button { openParkedCarDetails(startEditing: true) } label: {
                        AstraChip(title: "Dodaj szczegóły", symbol: "square.and.pencil")
                    }
                    Spacer(minLength: 0)
                }
                .buttonStyle(.astraPress)
            }
            .padding(16)
            .astraPanel()
            .padding(.horizontal, 14)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    func saveCurrentParkedCar() {
        guard let location = currentParkedCarLocation else {
            placeStore.errorMessage = "Czekam na aktualną pozycję GPS, aby zapisać miejsce samochodu."
            return
        }
        requestParkedCarSave(at: location.coordinate, accuracy: location.accuracy)
    }

    func requestParkedCarSave(at coordinate: Coordinate, accuracy: Double?) {
        let parkedAt = Date()
        guard placeStore.parkedCar != nil else {
            persistParkedCar(at: coordinate, accuracy: accuracy, parkedAt: parkedAt)
            return
        }
        pendingParkedCarCoordinate = coordinate
        pendingParkedCarAccuracy = accuracy
        pendingParkedCarDate = parkedAt
        showParkedCarReplacementConfirmation = true
    }

    func persistParkedCar(at coordinate: Coordinate, accuracy: Double?, parkedAt: Date = Date()) {
        let previousCar = placeStore.parkedCar
        guard placeStore.saveParkedCar(at: coordinate, parkedAt: parkedAt, gpsAccuracy: accuracy) else { return }
        arrivalCarPromptDismissed = true
        parkedCarPromptExpiresAt = nil
        let savedCar = placeStore.parkedCar
        let toast = ParkedCarToast(gpsAccuracy: accuracy, previousCar: previousCar)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { parkedCarToast = toast }
        parkedCarToastDismissTask?.cancel()
        parkedCarToastDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled, parkedCarToast?.id == toast.id else { return }
            withAnimation(.easeOut(duration: 0.25)) { parkedCarToast = nil }
        }

        guard let savedCar else { return }
        Task { @MainActor in
            guard let address = await GUGiKAddressProvider().reverseGeocode(savedCar.coordinate),
                  var updated = placeStore.parkedCar,
                  updated.id == savedCar.id else { return }
            updated.address = address
            _ = placeStore.updateParkedCar(updated)
        }
    }

    func undoParkedCarSave() {
        guard let parkedCarToast else { return }
        let succeeded: Bool
        if let previousCar = parkedCarToast.previousCar {
            succeeded = placeStore.updateParkedCar(previousCar)
        } else {
            succeeded = placeStore.removeParkedCar()
        }
        guard succeeded else { return }
        parkedCarToastDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { self.parkedCarToast = nil }
    }

    func openParkedCarDetails(startEditing: Bool = false) {
        guard let car = placeStore.parkedCar else { return }
        parkedCarStartsInEditMode = startEditing
        selectedParkedCar = car
        parkedCarToastDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { parkedCarToast = nil }
    }

    func guideToParkedCar(_ car: ParkedCar) {
        guard placeStore.parkedCar?.id == car.id else { return }
        guard freshParkedCarLocation != nil, !isNavigating else {
            navigationStore.state.errorMessage = "Czekam na aktualną pozycję GPS, aby wyznaczyć trasę do auta."
            return
        }
        selectedParkedCar = nil
        parkedCarStartsInEditMode = false
        let destination = car.destination
        navigationStore.state.routeOrigin = nil
        navigationStore.selectDestination(destination, applyConfiguredMode: false)
        navigationStore.setJourneyTimeMode(.now)
        Task { @MainActor in
            guard placeStore.parkedCar?.id == car.id,
                  navigationStore.state.destination?.id == car.id,
                  navigationStore.state.status == .destinationPreview else { return }
            await navigationStore.previewNewTrip(destination, transportMode: .walking)
            guard navigationStore.state.status == .routePreview,
                  navigationStore.state.transportMode == .walking,
                  navigationStore.state.destination?.id == car.id,
                  placeStore.parkedCar?.id == car.id else { return }
            navigationStore.begin()
        }
    }
}
