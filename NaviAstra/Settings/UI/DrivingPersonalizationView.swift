import SwiftUI

struct DrivingPersonalizationView: View {
    let endpoint: URL?
    private let engine = DrivingLearningEngine.shared
    @State private var confirmClear = false

    private func setting(_ key: WritableKeyPath<DrivingLearningSettings, Bool>) -> Binding<Bool> {
        Binding(get: { engine.settings[keyPath: key] }, set: { enabled in
            var settings = engine.settings
            settings[keyPath: key] = enabled
            engine.updateSettings(settings)
            if let endpoint { engine.processPending(endpoint: endpoint) }
        })
    }

    var body: some View {
        Form {
            AstraFormSection("Uczenie tras", symbol: "point.3.connected.trianglepath.dotted",
                             footer: "Zapamiętuj powtarzane przejazdy samochodem, aby otrzymywać propozycje znajomych tras.") {
                Toggle("Ucz się moich tras", isOn: setting(\.enabled))
                Toggle("Zapamiętuj własne warianty", isOn: setting(\.shortcuts)).disabled(!engine.settings.enabled)
                Toggle("Ucz się preferowanych dróg", isOn: setting(\.roads)).disabled(!engine.settings.enabled)
                Toggle("Ucz się sposobu dojazdu do miejsc", isOn: setting(\.destinationApproach))
                    .disabled(!engine.settings.enabled)
            }
            AstraFormSection("Prywatność", symbol: "hand.raised.fill") {
                Toggle("Pozwól wysyłać przejazdy do analizy", isOn: setting(\.allowRemoteMatching))
                    .disabled(!engine.settings.enabled)
                Text("Historia i preferencje pozostają na urządzeniu. Ta opcja pozwala dodatkowo wysyłać zapis przejechanej drogi do usługi wyznaczania tras. Uczenie działa również bez niej.")
                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                #if os(macOS)
                Text("Na Macu dopasowanie śladów wymaga zezwolenia na użycie serwera.")
                    .font(.footnote).foregroundStyle(.secondary)
                #endif
                Text("Dane uczenia przechowujemy przez rok, dla maksymalnie 300 przejazdów. Możesz je usunąć poniżej.")
                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
            }
            #if !os(iOS)
            Section("Diagnostyka uczenia") {
                LabeledContent("Dopasowane przejazdy", value: "\(engine.learnedTripCount)")
                LabeledContent("Oczekują na dopasowanie", value: "\(engine.pendingCount)")
                if engine.isProcessing { ProgressView("Dopasowywanie przejazdu…") }
                if let message = engine.message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
                if engine.pendingCount > 0, let endpoint {
                    Button("Ponów dopasowanie") { engine.processPending(endpoint: endpoint) }
                        .disabled(engine.isProcessing || !engine.settings.enabled)
                }
                Text("Przechowujemy do 300 dopasowanych przejazdów z ostatniego roku. Kolejka do dopasowania mieści 10 skompresowanych śladów. Wyłączenie uczenia usuwa tę kolejkę. Preferencje możesz usunąć poniżej.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            #endif
            AstraFormSection("Nauczone preferencje", symbol: "brain") {
                if engine.patterns.isEmpty {
                    Text("Preferencje pojawią się po kolejnych przejazdach.")
                        .font(.subheadline).foregroundStyle(Color.naviTextSecondary)
                }
                ForEach(engine.patterns) { pattern in
                    NavigationLink {
                        preferenceDetails(pattern)
                    } label: {
                        AstraRow("Do: \(pattern.representative.destinationName)",
                                 subtitle: "Przejazdy: \(pattern.usageCount) · \(pattern.confirmed ? "Zapamiętana trasa" : pattern.confidence > 0 ? "Powtarzana trasa" : "Obserwacja")",
                                 symbol: pattern.confirmed ? "checkmark.seal.fill" : "arrow.triangle.turn.up.right.diamond",
                                 tint: pattern.confirmed ? .astraSuccess : .accentColor) { EmptyView() }
                    }
                }
            }
            alternativeSection
            roadSection
            approachSection
            AstraFormSection {
                Button("Usuń wszystkie preferencje i dane uczenia", systemImage: "trash", role: .destructive) { confirmClear = true }
                    .foregroundStyle(Color.astraDanger)
            }
        }
        .formStyle(.grouped)
        .astraScreen()
        .navigationTitle("Personalizacja tras")
        .environment(\.locale, PolishRegionalFormat.locale)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear { if let endpoint { engine.processPending(endpoint: endpoint) } }
        .confirmationDialog("Usunąć preferencje i dane uczenia?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Usuń dane uczenia", role: .destructive) { engine.clear() }
        }
    }

    private var alternativeSection: some View {
        AstraFormSection("Własne warianty drogi", symbol: "arrow.triangle.branch") {
            if engine.shortcuts.isEmpty { Text("Brak zarejestrowanych własnych wariantów.").foregroundStyle(Color.naviTextSecondary) }
            ForEach(engine.shortcuts) { shortcut in
                VStack(alignment: .leading, spacing: 5) {
                    Text(shortcut.deviation.preferred.flatMap(\.names).uniqued().joined(separator: ", ").nonEmpty ?? "Własny wariant drogi")
                    Text(shortcut.kind.title).font(.caption.weight(.medium))
                    Text("Przejazdy: \(shortcut.uses)").font(.subheadline).foregroundStyle(Color.naviTextSecondary)
                    #if !os(iOS)
                    Group {
                        if let offered = shortcut.offeredCount {
                            Text("Zaproponowano \(offered) razy · wybrano \(shortcut.chosenCount) · pominięto \(shortcut.avoidedCount)")
                        } else {
                            Text("Liczba wcześniejszych propozycji: brak danych")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    Text("Pewność: \(shortcut.confidence.formatted(.percent.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale)))")
                        .font(.caption).foregroundStyle(.secondary)
                    #endif
                    if let duration = shortcut.averageObservedDuration {
                        Text("Średni zarejestrowany czas wariantu: " + TripHistoryFormat.duration(duration)).font(.footnote)
                    }
                    #if !os(iOS)
                    Text("Oszczędność czasu: brak porównywalnego pomiaru alternatywy")
                        .font(.caption).foregroundStyle(.secondary)
                    #endif
                    removeButton("Usuń preferencję wariantu") { engine.removeShortcut(shortcut.id) }
                }
            }
        }
    }

    private var roadSection: some View {
        AstraFormSection("Preferowane i omijane drogi", symbol: "road.lanes") {
            if engine.roads.isEmpty { Text("Brak powtarzanych wyborów konkretnych dróg.").foregroundStyle(Color.naviTextSecondary) }
            ForEach(Array(engine.roads.prefix(100))) { road in
                VStack(alignment: .leading, spacing: 5) {
                    Text(road.names.joined(separator: ", ").nonEmpty ?? "Odcinek drogi bez nazwy")
                    Text("Przejazdy: \(road.uses) · własne wybory: \(road.selfSelected) · ominięcia: \(road.avoided)").font(.footnote).foregroundStyle(Color.naviTextSecondary)
                    #if !os(iOS)
                    if road.offeredCountKnown {
                        Text("Zaproponowano \(road.offeredCount) razy · wybrano z propozycji \(road.chosenCount)").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Dawne propozycje odcinka: brak danych").font(.caption).foregroundStyle(.secondary)
                    }
                    #endif
                    removeButton("Usuń preferencję drogi") { engine.removeRoad(road.id) }
                }
            }
        }
    }

    private var approachSection: some View {
        AstraFormSection("Preferowany dojazd do miejsc", symbol: "mappin.and.ellipse") {
            let approaches = engine.approaches.filter { $0.confidence > 0 }
            if approaches.isEmpty { Text("Brak powtarzanego sposobu dojazdu.").foregroundStyle(Color.naviTextSecondary) }
            ForEach(approaches) { approach in
                VStack(alignment: .leading, spacing: 5) {
                    Text(approach.name)
                    Text("Dojazdy: \(approach.trips.count) · " + approach.segments.flatMap(\.names).uniqued().joined(separator: ", "))
                        .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                    removeButton("Usuń preferencję dojazdu") { engine.removeApproach(approach.id) }
                }
            }
        }
    }

    private func removeButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: "trash", role: .destructive, action: action)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.astraDanger)
            .buttonStyle(.borderless)
            .frame(minHeight: AstraGlass.target)
    }

    private static func timeWindow(_ bucket: Int) -> String {
        guard (0..<12).contains(bucket) else { return "Nieznana pora" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = PolishRegionalFormat.locale
        guard let start = calendar.date(from: DateComponents(year: 2001, month: 1, day: 15, hour: bucket * 2)),
              let end = calendar.date(from: DateComponents(year: 2001, month: 1, day: 15, hour: bucket * 2 + 1, minute: 59))
        else { return "Nieznana pora" }
        return "\(PolishRegionalFormat.time(start))–\(PolishRegionalFormat.time(end))"
    }

    private func preferenceDetails(_ pattern: DrivingRoutePattern) -> some View {
        Form {
            AstraFormSection("Preferowana trasa", symbol: "arrow.triangle.turn.up.right.diamond.fill") {
                Text("Do: \(pattern.representative.destinationName)").font(.headline)
                AstraValueRow("Liczba przejazdów", "\(pattern.usageCount)")
                AstraValueRow("Średni zarejestrowany czas", TripHistoryFormat.duration(pattern.averageDuration))
                #if !os(iOS)
                LabeledContent("Pewność dowodów", value: pattern.confidence.formatted(.percent.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale)))
                LabeledContent("Siła preferencji", value: pattern.strength.formatted(.percent.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale)))
                #endif
                AstraValueRow("Potwierdzona przez Ciebie", pattern.confirmed ? "Tak" : "Nie")
                Text("Średni czas opisuje wcześniejsze przejazdy. Nie zastępuje przewidywanego czasu nowej trasy.")
                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                let buckets = Set(pattern.trips.map { $0.context.hourBucket }).sorted()
                Text("Pora jazdy: " + buckets.map(Self.timeWindow).joined(separator: ", "))
                let days = Set(pattern.trips.map { $0.context.weekday }).sorted()
                Text("Dni: " + days.map(PolishRegionalFormat.weekday).joined(separator: ", "))
            }
            AstraFormSection("Powtarzane odstępstwa i omijane drogi", symbol: "arrow.triangle.branch") {
                let groups = Dictionary(grouping: pattern.trips.flatMap(\.deviations), by: \.id)
                if groups.isEmpty { Text("Brak wiarygodnych odstępstw od proponowanej trasy.").foregroundStyle(Color.naviTextSecondary) }
                ForEach(groups.keys.sorted(), id: \.self) { key in
                    if let group = groups[key], let deviation = group.first {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(deviation.preferred.flatMap(\.names).uniqued().joined(separator: ", ").nonEmpty ?? "Własny wariant drogi")
                            Text("Użycia: \(group.count) · \(TripHistoryFormat.distance(deviation.preferred.reduce(0) { $0 + $1.length }))")
                                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                            let avoided = deviation.avoided.flatMap(\.names).uniqued().joined(separator: ", ")
                            if !avoided.isEmpty { Text("Omijane: " + avoided).font(.footnote).foregroundStyle(Color.naviTextSecondary) }
                        }
                    }
                }
            }
            AstraFormSection {
                if !pattern.confirmed, let endpoint {
                    Button("Zapamiętaj tę trasę", systemImage: "checkmark.seal") { engine.remember(pattern.representative.id, endpoint: endpoint) }
                }
                Button("Usuń preferencję", systemImage: "trash", role: .destructive) { engine.remove(pattern) }
                    .foregroundStyle(Color.astraDanger)
            }
        }
        .navigationTitle("Preferencja trasy")
        .formStyle(.grouped)
        .astraScreen()
        .environment(\.locale, PolishRegionalFormat.locale)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private extension Array where Element == String {
    func uniqued() -> [String] { Array(Set(self)).sorted() }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
