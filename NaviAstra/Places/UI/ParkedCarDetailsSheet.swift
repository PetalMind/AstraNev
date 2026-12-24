import SwiftUI
import UIKit

struct ParkedCarToast: Identifiable {
    let id = UUID()
    let gpsAccuracy: Double?
}

private struct ParkedCarRouteRequest: Equatable {
    let destination: Coordinate
    let canGuide: Bool
}

struct ParkedCarDetailsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedDetent: PresentationDetent
    @State private var isEditing: Bool
    @State private var floor: String
    @State private var sector: String
    @State private var spot: String
    @State private var note: String
    @State private var hasParkingExpiry: Bool
    @State private var parkingExpiry: Date
    @State private var reminderMinutes: Int?
    @State private var isCorrectingLocation = false
    @State private var showingRemovalConfirmation = false
    @State private var displayedCar: ParkedCar
    @State private var errorMessage: String?

    let car: ParkedCar
    @State private var walkingEstimate: SearchRouteEstimate?
    @State private var estimateUpdatedAt: Date?
    @State private var isEstimatingRoute = true
    let onEstimateRoute: () async throws -> SearchRouteEstimate?
    let canGuide: Bool
    let guideUnavailableReason: String
    let straightDistance: Double?
    let canRestorePrevious: Bool
    let onRestorePrevious: () -> Void
    let onCorrectLocation: () async -> Bool
    let onShowMap: () -> Void
    let onGuide: () -> Void
    let onUpdate: (ParkedCar) -> Bool
    let onRemove: () -> Bool

    init(car: ParkedCar, onEstimateRoute: @escaping () async throws -> SearchRouteEstimate?,
         startsEditing: Bool = false, canGuide: Bool, guideUnavailableReason: String,
         straightDistance: Double? = nil, canRestorePrevious: Bool = false,
         onRestorePrevious: @escaping () -> Void = {}, onCorrectLocation: @escaping () async -> Bool = { false },
         onShowMap: @escaping () -> Void, onGuide: @escaping () -> Void,
         onUpdate: @escaping (ParkedCar) -> Bool,
         onRemove: @escaping () -> Bool) {
        self.car = car
        self.onEstimateRoute = onEstimateRoute
        self.canGuide = canGuide
        self.guideUnavailableReason = guideUnavailableReason
        self.straightDistance = straightDistance
        self.canRestorePrevious = canRestorePrevious
        self.onRestorePrevious = onRestorePrevious
        self.onCorrectLocation = onCorrectLocation
        self.onShowMap = onShowMap
        self.onGuide = onGuide
        self.onUpdate = onUpdate
        self.onRemove = onRemove
        _selectedDetent = State(initialValue: startsEditing ? .large : .medium)
        _isEditing = State(initialValue: startsEditing)
        _floor = State(initialValue: car.floor ?? "")
        _sector = State(initialValue: car.sector ?? "")
        _spot = State(initialValue: car.spot ?? "")
        _note = State(initialValue: car.note ?? "")
        _hasParkingExpiry = State(initialValue: car.parkingExpiresAt != nil)
        _parkingExpiry = State(initialValue: car.parkingExpiresAt ?? Date().addingTimeInterval(7_200))
        _reminderMinutes = State(initialValue: car.parkingExpiresAt == nil ? 10 : car.parkingReminderMinutes)
        _displayedCar = State(initialValue: car)
    }

    var body: some View {
        NavigationStack {
            Group {
                if isEditing {
                    editForm
                } else {
                    details
                }
            }
            .navigationTitle(isEditing ? "Szczegóły postoju" : "Moje auto")
            .astraSheet()
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: isEditing) { _, editing in
                selectedDetent = editing || dynamicTypeSize.isAccessibilitySize ? .large : .medium
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isEditing ? "Anuluj" : "Gotowe", systemImage: "xmark") {
                        if isEditing { resetFields() }
                        if isEditing { isEditing = false } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isEditing {
                        Button("Zapisz", systemImage: "checkmark", action: saveDetails)
                    } else {
                        Button("Edytuj", systemImage: "pencil") { resetFields(); isEditing = true }
                    }
                }
            }
            .alert("Nie udało się wykonać czynności", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .onChange(of: car) { _, updated in
                guard updated.id == displayedCar.id else { return }
                displayedCar = updated
                if !isEditing { resetFields() }
            }
            .task { await ParkedCarReminder.shared.refresh(displayedCar) }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                Task { await ParkedCarReminder.shared.refresh(displayedCar) }
            }
            .task(id: ParkedCarRouteRequest(destination: car.coordinate, canGuide: canGuide)) {
                walkingEstimate = nil
                estimateUpdatedAt = nil
                guard canGuide else {
                    isEstimatingRoute = false
                    return
                }
                while !Task.isCancelled {
                    isEstimatingRoute = true
                    do {
                        let estimate = try await onEstimateRoute()
                        try Task.checkCancellation()
                        walkingEstimate = estimate
                        estimateUpdatedAt = estimate == nil ? nil : Date()
                    } catch {
                        guard !Task.isCancelled else { return }
                        walkingEstimate = nil
                        estimateUpdatedAt = nil
                    }
                    isEstimatingRoute = false
                    do { try await Task.sleep(for: .seconds(30)) }
                    catch { return }
                }
            }
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large],
                             selection: dynamicTypeSize.isAccessibilitySize ? .constant(.large) : $selectedDetent)
        .environment(\.locale, PolishRegionalFormat.locale)
    }

    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                walkingRouteSummary
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)

                AstraActionButton("Prowadź pieszo do auta", symbol: "figure.walk", action: onGuide)
                    .disabled(!canGuide)

                VStack(spacing: 10) {
                    Button(action: onShowMap) {
                        AstraRow(displayedCar.address ?? "Pokaż auto na mapie",
                                 subtitle: "\(displayedCar.savedAutomatically == true ? "Zapisano automatycznie" : "Zapisano") \(PolishRegionalFormat.dateTime(displayedCar.parkedAt))",
                                 symbol: "mappin.and.ellipse") {
                            AstraChevron(symbol: "map")
                        }
                    }
                    .buttonStyle(.astraPress)
                    .accessibilityHint("Pokazuje zapisane miejsce parkowania na mapie")

                    if let parkingDetails = displayedCar.parkingDetails {
                        AstraRowDivider()
                        AstraRow(parkingDetails, subtitle: "Miejsce parkingowe", symbol: "parkingsign",
                                 tint: .astraLocation) { EmptyView() }
                    }
                    if let note = displayedCar.note, !note.isEmpty {
                        AstraRowDivider()
                        HStack(alignment: .top, spacing: 13) {
                            AstraIconTile(symbol: "note.text", tint: .astraInfo)
                            Text(note)
                                .font(.body)
                                .foregroundStyle(Color.naviTextPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: AstraGlass.target, alignment: .leading)
                        }
                    }
                    AstraRowDivider()
                    parkingTime
                }
                .astraCard(padding: 14)

                secondaryActions
                removalButton
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder
    private var parkingTime: some View {
        if let expiry = displayedCar.parkingExpiresAt {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let expired = expiry <= context.date
                let minutes = Int(ceil(expiry.timeIntervalSince(context.date) / 60))
                AstraRow(expired ? "Czas parkowania minął" : "Zostało \(TravelDurationFormatter.string(minutes: minutes))",
                         subtitle: "Koniec: \(PolishRegionalFormat.dateTime(expiry))",
                         symbol: expired ? "exclamationmark" : "clock",
                         tint: expired ? .astraDanger : .astraWarning, filledIcon: expired) { EmptyView() }
            }
            if displayedCar.parkingReminderMinutes != nil, ParkedCarReminder.shared.isDenied {
                Text("Przypomnienie nie zadziała: powiadomienia aplikacji są wyłączone w ustawieniach systemu.")
                    .font(.footnote)
                    .foregroundStyle(Color.naviTextSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            parkingTimeChips([(30, "+30 min"), (60, "+1 godz."), (120, "+2 godz.")])
        } else {
            AstraRow("Do kiedy parkujesz?", subtitle: "Przypomnę 10 minut przed końcem",
                     symbol: "clock", tint: .astraWarning) { EmptyView() }
            parkingTimeChips([(30, "30 min"), (60, "1 godz."), (120, "2 godz.")])
        }
    }

    private func parkingTimeChips(_ options: [(minutes: Int, title: String)]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(options, id: \.minutes) { option in
                    Button { extendParking(by: option.minutes) } label: { AstraChip(title: option.title) }
                        .buttonStyle(.astraPress)
                        .accessibilityLabel(displayedCar.parkingExpiresAt == nil
                            ? "Ustaw parkowanie na \(option.title)" : "Przedłuż parkowanie o \(option.title)")
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func extendParking(by minutes: Int) {
        var updated = displayedCar
        if updated.parkingExpiresAt == nil { updated.parkingReminderMinutes = 10 }
        updated.parkingExpiresAt = max(updated.parkingExpiresAt ?? .now, .now).addingTimeInterval(Double(minutes) * 60)
        guard onUpdate(updated) else {
            errorMessage = "Nie udało się zapisać czasu parkowania. Spróbuj ponownie."
            return
        }
        displayedCar = updated
        resetFields()
    }

    private var secondaryActions: some View {
        VStack(spacing: 10) {
            if let url = displayedCar.shareURL {
                ShareLink(item: url, subject: Text("Zaparkowany samochód"), message: Text(shareMessage)) {
                    AstraActionLabel(title: "Udostępnij miejsce auta", symbol: "square.and.arrow.up", kind: .secondary)
                }
                .buttonStyle(.astraPress)
            }
            AstraActionButton("Stoję przy aucie, popraw miejsce", symbol: "location.fill",
                              kind: .secondary, busy: isCorrectingLocation) {
                isCorrectingLocation = true
                Task {
                    let corrected = await onCorrectLocation()
                    isCorrectingLocation = false
                    if !corrected {
                        errorMessage = "GPS nie podał teraz dokładnej pozycji. Spróbuj na otwartej przestrzeni albo przytrzymaj właściwe miejsce na mapie."
                    }
                }
            }
            if canRestorePrevious {
                AstraActionButton("Przywróć poprzednie miejsce", symbol: "arrow.uturn.backward",
                                  kind: .secondary, action: onRestorePrevious)
            }
        }
    }

    private var shareMessage: String {
        (["Tu stoi samochód.", displayedCar.address, displayedCar.parkingDetails, displayedCar.note] as [String?])
            .compactMap { $0 }.joined(separator: "\n")
    }

    private var editForm: some View {
        Form {
            AstraFormSection("Miejsce parkingowe", symbol: "parkingsign") {
                TextField("Poziom", text: $floor)
                TextField("Sektor", text: $sector)
                TextField("Numer miejsca", text: $spot)
            }
            AstraFormSection("Notatka", symbol: "note.text") {
                TextField("Np. przy czerwonej windzie", text: $note, axis: .vertical)
                    .lineLimit(2...5)
            }
            AstraFormSection("Koniec parkowania", symbol: "clock",
                             footer: "Godzina jest widoczna w karcie auta i na pinezce. Przypomnienie wymaga zgody na powiadomienia.") {
                Toggle("Ustaw koniec parkowania", isOn: $hasParkingExpiry)
                if hasParkingExpiry {
                    DatePicker("Do", selection: $parkingExpiry)
                    Picker("Przypomnienie", selection: $reminderMinutes) {
                        Text("Bez przypomnienia").tag(Int?.none)
                        Text("W chwili końca").tag(Int?.some(0))
                        ForEach([5, 10, 15, 30], id: \.self) { minutes in
                            Text("\(minutes) min wcześniej").tag(Int?.some(minutes))
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func saveDetails() {
        var updated = displayedCar
        updated.floor = floor.parkedCarNilIfBlank
        updated.sector = sector.parkedCarNilIfBlank
        updated.spot = spot.parkedCarNilIfBlank
        updated.note = note.parkedCarNilIfBlank
        updated.parkingExpiresAt = hasParkingExpiry ? parkingExpiry : nil
        updated.parkingReminderMinutes = hasParkingExpiry ? reminderMinutes : nil
        guard onUpdate(updated) else {
            errorMessage = "Nie udało się zapisać szczegółów parkowania. Twoje zmiany pozostają w formularzu."
            return
        }
        displayedCar = updated
        isEditing = false
    }

    private func resetFields() {
        floor = displayedCar.floor ?? ""
        sector = displayedCar.sector ?? ""
        spot = displayedCar.spot ?? ""
        note = displayedCar.note ?? ""
        hasParkingExpiry = displayedCar.parkingExpiresAt != nil
        parkingExpiry = displayedCar.parkingExpiresAt ?? Date().addingTimeInterval(7_200)
        reminderMinutes = displayedCar.parkingExpiresAt == nil ? 10 : displayedCar.parkingReminderMinutes
    }

    private var walkingRouteSummary: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            if canGuide, let estimate = walkingEstimate, let updatedAt = estimateUpdatedAt,
               context.date.timeIntervalSince(updatedAt) <= 60 {
                let minutes = max(1, Int(ceil(estimate.travelTime / 60)))
                let arrival = PolishRegionalFormat.time(context.date.addingTimeInterval(estimate.travelTime))
                PlaceDetailsHeroSummary(
                    title: estimate.travelTime < 60 ? "Mniej niż minuta pieszo" : "\(TravelDurationFormatter.string(minutes: minutes)) pieszo",
                    symbol: "figure.walk", showsPOIIcon: true,
                    categoryTitle: nil,
                    travelSummary: "\(PolishRegionalFormat.distance(estimate.distanceMeters)) · na miejscu o \(arrival)")
            } else {
                PlaceDetailsHeroSummary(
                    title: "Powrót do samochodu", symbol: "figure.walk", showsPOIIcon: true,
                    categoryTitle: !canGuide ? guideUnavailableReason
                        : isEstimatingRoute ? "Wyznaczam trasę pieszą…" : "Czas i odległość dojścia są niedostępne.",
                    travelSummary: straightDistance.map { "\(PolishRegionalFormat.distance($0)) w linii prostej" })
            }
        }
    }

    private var removalButton: some View {
        Button(role: .destructive) {
            showingRemovalConfirmation = true
        } label: {
            AstraActionLabel(title: "Usuń miejsce parkowania", symbol: "trash", kind: .destructive)
        }
        .buttonStyle(.astraPress)
        .confirmationDialog("Usunąć zapisane miejsce samochodu?", isPresented: $showingRemovalConfirmation,
                            titleVisibility: .visible) {
            Button("Usuń miejsce parkowania", role: .destructive) {
                guard onRemove() else {
                    errorMessage = "Nie udało się usunąć miejsca. Spróbuj ponownie."
                    return
                }
                dismiss()
            }
            Button("Anuluj", role: .cancel) { }
        } message: {
            Text("Usuniesz lokalizację samochodu, zapisane szczegóły postoju i poprzednie miejsce.")
        }
    }

}

private extension String {
    var parkedCarNilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

#if DEBUG
/// A device preview with an in-memory parking record and no navigation or storage callbacks.
struct ParkedCarSheetPreview: View {
    @State private var isPresented = true
    private let car = ParkedCar(coordinate: Coordinate(latitude: 0, longitude: 0),
                                floor: "1", sector: "B", spot: "12")

    var body: some View {
        Color(uiColor: .secondarySystemGroupedBackground)
            .sheet(isPresented: $isPresented) {
                ParkedCarDetailsSheet(
                    car: car, onEstimateRoute: { SearchRouteEstimate(travelTime: 35, distanceMeters: 28) },
                    canGuide: true, guideUnavailableReason: "", onShowMap: {}, onGuide: {},
                    onUpdate: { _ in false }, onRemove: { false })
                    .presentationDragIndicator(.visible)
                    .dynamicTypeSize(CommandLine.arguments.contains("--duzy-tekst-podgladu") ? .accessibility2 : .large)
            }
    }
}
#endif
