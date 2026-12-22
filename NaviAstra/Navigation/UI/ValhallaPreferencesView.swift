import SwiftUI

struct ValhallaPreferencesView: View {
    let navigation: NavigationStore
    @State private var draft = RoutingPreferences()
    @State private var loaded = false
    @State private var saveTask: Task<Void, Never>?

    var body: some View {
        Form {
            AstraFormSection("Pojazdy silnikowe", symbol: "car.fill",
                             footer: "Profil obowiązuje w trybie Auto. Zawsze uwzględniaj znaki i ograniczenia na drodze.") {
                Picker("Profil pojazdu", selection: $draft.advanced.vehicle) {
                    ForEach(ValhallaVehicle.allCases) { Text($0.title).tag($0) }
                }
                if draft.advanced.vehicle == .truck {
                    number("Wysokość", unit: "m", value: $draft.advanced.truckHeight)
                    number("Szerokość", unit: "m", value: $draft.advanced.truckWidth)
                    number("Długość", unit: "m", value: $draft.advanced.truckLength)
                    number("Masa całkowita", unit: "t", value: $draft.advanced.truckWeight)
                    number("Nacisk osi", unit: "t", value: $draft.advanced.truckAxleLoad)
                    Toggle("Ładunek niebezpieczny", isOn: $draft.advanced.truckHazmat)
                }
                if draft.advanced.vehicle == .motorScooter {
                    Stepper("Maksymalna prędkość: \(Int(draft.advanced.scooterTopSpeed)) km/h",
                            value: $draft.advanced.scooterTopSpeed, in: 20...120, step: 5)
                }
                if draft.evPlanningEnabled && draft.advanced.vehicle != .auto {
                    AstraFootnote("Wyłącz planowanie ładowania EV lub wybierz samochód, aby wyznaczyć trasę.",
                                  tint: .astraWarning)
                }
            }
            AstraFormSection("Pieszo i dostępność", symbol: "figure.walk",
                             footer: "Skala 0–6: od łatwych ścieżek do trudnych szlaków alpejskich. Dostępność dla wózków i oświetlenie nie są potwierdzone na całej trasie.") {
                Picker("Profil pieszy", selection: $draft.advanced.walkingProfile) {
                    ForEach(ValhallaWalkingProfile.allCases) { Text($0.title).tag($0) }
                }
                Stepper("Tempo marszu: \(speed(draft.advanced.walkingSpeed))",
                        value: $draft.advanced.walkingSpeed, in: 0.5...15, step: 0.1)
                Stepper("Tempo na wózku: \(speed(draft.advanced.wheelchairSpeed))",
                        value: $draft.advanced.wheelchairSpeed, in: 0.5...15, step: 0.1)
                Toggle("Preferuj oświetlone ulice", isOn: $draft.advanced.preferLit)
                Stepper("Maksymalna trudność szlaku: \(draft.advanced.hikingDifficulty)",
                        value: $draft.advanced.hikingDifficulty, in: 0...6)
                AstraSliderRow(title: "Akceptacja podejść pieszo", valueText: percent(draft.advanced.walkingUseHills),
                               value: $draft.advanced.walkingUseHills)
            }
            AstraFormSection("Rower", symbol: "bicycle") {
                Picker("Typ roweru", selection: $draft.advanced.bicycle) {
                    ForEach(ValhallaBicycle.allCases) { Text($0.title).tag($0) }
                }
                Stepper("Tempo na płaskiej drodze: \(Int(draft.advanced.cyclingSpeed)) km/h",
                        value: $draft.advanced.cyclingSpeed, in: 5...60)
                AstraSliderRow(title: "Akceptacja jazdy po jezdniach", valueText: percent(draft.advanced.useRoads),
                               message: "Niższa wartość preferuje drogi rowerowe i spokojniejsze ulice.",
                               value: $draft.advanced.useRoads)
                AstraSliderRow(title: "Akceptacja podjazdów rowerem", valueText: percent(draft.advanced.useHills),
                               message: "Niższa wartość preferuje łagodniejsze trasy, jeśli istnieje alternatywa.",
                               value: $draft.advanced.useHills)
            }
            #if os(iOS)
            AstraFormSection("Komunikacja publiczna", symbol: "tram.fill") {
                TransitPreferencesFields(preferences: $draft.transit)
            }
            #endif
            AstraFormSection("Dojazd i wybór trasy", symbol: "arrow.triangle.branch",
                             footer: "„Strona ruchu” oznacza prawą stronę w Polsce, a lewą w krajach z ruchem lewostronnym.") {
                Picker("Wybór trasy drogowej", selection: Binding(
                    get: { draft.advanced.effectiveRoutePreference },
                    set: { draft.advanced.routePreference = $0; draft.advanced.shortest = $0 == .shortest })) {
                    ForEach(RoutePreference.allCases) { Text($0.title).tag($0) }
                }
                AstraFootnote("„Polecana dla mnie” uwzględnia Twoje zapamiętane wybory, gdy uczenie tras jest włączone. Najkrótsza odległość wpływa także na profil tras pieszych i rowerowych.")
                if draft.advanced.effectiveRoutePreference == .shortest {
                    AstraFootnote("Najkrótsza trasa może uwzględniać płatne drogi i podjazdy mimo Twoich preferencji. Nadal omija wykluczone obszary.",
                                  tint: .astraWarning)
                }
                Picker("Strona dojazdu do celu", selection: $draft.advanced.arrivalSide) {
                    ForEach(ValhallaArrivalSide.allCases) { Text($0.title).tag($0) }
                }
            }
            AstraFormSection {
                Label("Zmiany zapisują się automatycznie. Podczas jazdy zostaną użyte przy następnym przeliczeniu trasy.",
                      systemImage: "checkmark.icloud")
                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
            }
        }
        .formStyle(.grouped)
        .astraScreen()
        .environment(\.locale, PolishRegionalFormat.locale)
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationTitle("Profile i preferencje")
        .onAppear { draft = navigation.state.routingPreferences; loaded = true }
        .onChange(of: draft) { _, value in
            guard loaded, value != navigation.state.routingPreferences else { return }
            saveTask?.cancel()
            saveTask = Task {
                do { try await Task.sleep(for: .milliseconds(450)); try Task.checkCancellation() }
                catch { return }
                await navigation.updateRoutingPreferences(value)
            }
        }
        .onDisappear {
            saveTask?.cancel()
            let value = draft
            if value != navigation.state.routingPreferences {
                Task { await navigation.updateRoutingPreferences(value) }
            }
        }
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale))
    }

    private func speed(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(PolishRegionalFormat.locale)) + " km/h"
    }

    private func number(_ title: String, unit: String, value: Binding<Double>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, value: value, format: .number.precision(.fractionLength(1...2)).locale(PolishRegionalFormat.locale))
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                Text(unit).foregroundStyle(Color.naviTextSecondary).accessibilityHidden(true)
            }
        }
    }
}
