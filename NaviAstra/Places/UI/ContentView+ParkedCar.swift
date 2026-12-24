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

    /// Miejsce dojazdu zastępuje bieżący odczyt przez 5 minut, bo po dojeździe GPS już nie pracuje.
    private var arrivedCarLocation: NavigationLocation? {
        guard navigationStore.state.status == .arrived,
              navigationStore.state.transportMode == .car,
              let arrival = navigationStore.state.arrivalLocation,
              (0...300).contains(Date().timeIntervalSince(arrival.timestamp)),
              arrival.accuracy >= 0, arrival.accuracy.isFinite,
              arrival.coordinate.isValidParkedCarCoordinate else { return nil }
        return arrival
    }

    /// Auto zapisane bez udziału kierowcy w podróży, która właśnie się skończyła.
    var automaticallyParkedCar: ParkedCar? {
        guard let car = placeStore.parkedCar, car.savedAutomatically == true,
              let trip = navigationStore.state.lastTrip, car.parkedAt >= trip.startedAt else { return nil }
        return car
    }

    @ViewBuilder
    var arrivalParkedCarPrompt: some View {
        if navigationStore.state.status == .arrived,
           navigationStore.state.transportMode == .car,
           !arrivalCarPromptDismissed {
            if let car = automaticallyParkedCar {
                AstraNotice("Miejsce auta zapisane",
                            message: car.address ?? "Znajdziesz je na mapie i pod ikoną samochodu.",
                            symbol: "car.side.fill", tint: .astraSuccess) {
                    HStack(spacing: 10) {
                        Button(action: rejectAutomaticParkedCar) {
                            AstraActionLabel(title: "To nie tu", kind: .secondary, tint: .naviTextSecondary)
                        }
                        .buttonStyle(.astraPress)
                        .accessibilityHint("Cofa zapis miejsca samochodu")
                        AstraActionButton("Szczegóły", symbol: "square.and.pencil") {
                            openParkedCarDetails(startEditing: true)
                        }
                        .accessibilityHint("Dodaj poziom, numer miejsca, notatkę lub koniec parkowania")
                    }
                }
            } else {
                AstraNotice("Zaparkowałeś tutaj?",
                            message: "Zapisz pozycję auta, żeby łatwo do niego wrócić.",
                            symbol: "car.side.fill", tint: .accentColor) {
                    HStack(spacing: 10) {
                        Button { arrivalCarPromptDismissed = true } label: {
                            AstraActionLabel(title: "Nie teraz", kind: .secondary, tint: .naviTextSecondary)
                        }
                        .buttonStyle(.astraPress)
                        AstraActionButton("Zapisz", symbol: "parkingsign", busy: isLocatingParkedCar,
                                          action: saveCurrentParkedCar)
                            .accessibilityLabel("Zapisz miejsce samochodu")
                    }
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
                                .font(.headline)
                                .foregroundStyle(Color.accentColor)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .astraPlate(in: Capsule(), tint: .accentColor)
                        }
                        .buttonStyle(.plain)
                        .disabled(isLocatingParkedCar)
                        .opacity(isLocatingParkedCar ? 0.58 : 1)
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

    /// Poza prowadzeniem GPS nie pracuje ciągle, więc pozycja jest pobierana dopiero po dotknięciu.
    func saveCurrentParkedCar() {
        guard !isLocatingParkedCar else { return }
        if let location = freshParkedCarLocation {
            requestParkedCarSave(at: location.coordinate, accuracy: location.accuracy)
            return
        }
        isLocatingParkedCar = true
        Task { @MainActor in
            let measured = await navigationStore.freshDepartureLocation()
            isLocatingParkedCar = false
            let usable = measured.flatMap { $0.accuracy >= 0 && $0.accuracy <= 100 ? $0 : nil }
            guard let location = usable ?? arrivedCarLocation else {
                placeStore.errorMessage = "Nie udało się ustalić dokładnej pozycji. Przytrzymaj miejsce auta na mapie i wybierz „Tu zaparkowałem”."
                return
            }
            requestParkedCarSave(at: location.coordinate, accuracy: location.accuracy)
        }
    }

    func rejectAutomaticParkedCar() {
        guard placeStore.undoParkedCarSave() else { return }
        arrivalCarPromptDismissed = true
        parkedCarPromptExpiresAt = Date().addingTimeInterval(5 * 60)
    }

    func restorePreviousParkedCar() {
        guard placeStore.restorePreviousParkedCar(), let car = placeStore.parkedCar else { return }
        selectedParkedCar = nil
        if !isNavigating { navigationStore.focusMap(on: car.coordinate, zoom: 17) }
    }

    @ViewBuilder
    var restoreParkedCarButton: some View {
        if placeStore.previousParkedCar != nil {
            Button("Przywróć poprzednie miejsce auta", systemImage: "arrow.uturn.backward",
                   action: restorePreviousParkedCar)
        }
    }

    /// Kierowca stoi przy aucie i poprawia pinezkę, bez utraty notatki i czasu parkowania.
    func correctParkedCarLocation(_ car: ParkedCar) async -> Bool {
        guard let location = await navigationStore.freshDepartureLocation(),
              location.accuracy >= 0, location.accuracy <= 50,
              placeStore.parkedCar?.id == car.id else { return false }
        return placeStore.moveParkedCar(to: location.coordinate, gpsAccuracy: location.accuracy)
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
        guard placeStore.saveParkedCar(at: coordinate, parkedAt: parkedAt, gpsAccuracy: accuracy) else { return }
        arrivalCarPromptDismissed = true
        parkedCarPromptExpiresAt = nil
        let toast = ParkedCarToast(gpsAccuracy: accuracy)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { parkedCarToast = toast }
        parkedCarToastDismissTask?.cancel()
        parkedCarToastDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled, parkedCarToast?.id == toast.id else { return }
            withAnimation(.easeOut(duration: 0.25)) { parkedCarToast = nil }
        }
    }

    func undoParkedCarSave() {
        guard parkedCarToast != nil, placeStore.undoParkedCarSave() else { return }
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
