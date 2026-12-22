import SwiftUI
import UniformTypeIdentifiers

struct RoutingDiagnosticDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct RoutingDiagnosticsView: View {
    let navigation: NavigationStore
    var trips: [TripRecord] = []
    @State private var diagnostics = RoutingDiagnostics.shared
    @State private var report: RoutingBenchmarkReport?
    @State private var busy = false
    @State private var error: String?
    @State private var document: RoutingDiagnosticDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var qualityReplay: RouteQualityReplay?

    var body: some View {
        Form {
            AstraFormSection("Lokalna diagnostyka", symbol: "stethoscope",
                             footer: "Zapis zawiera warianty i współrzędne tras. Pozostaje na urządzeniu: maksymalnie 20 zapisów i 20 MB. Nie jest wysyłany do serwera.") {
                Toggle("Zapisuj decyzje dotyczące tras", isOn: $diagnostics.recordingEnabled)
                Button("Usuń zapisane decyzje", systemImage: "trash", role: .destructive) {
                    Task { do { try await RoutingDiagnosticsArchive.shared.clear() } catch { self.error = error.localizedDescription } }
                }
                if let archiveError = diagnostics.archiveError { AstraFootnote(archiveError, tint: .astraWarning) }
            }
            DrivingLearningDiagnosticsView()
            if let matching = navigation.state.mapMatchingResult {
                AstraFormSection("Dopasowanie pozycji", symbol: "location.viewfinder") {
                    AstraValueRow("Droga", matching.roadName ?? "Brak nazwy")
                    AstraValueRow("Jakość dopasowania", percent(matching.match.confidence))
                    AstraValueRow("Niejednoznaczność", matching.ambiguous ? "Tak" : "Nie")
                    AstraValueRow("Stan zjazdu", deviationTitle)
                }
            }
            if let reliability = navigation.state.routeReliability {
                AstraFormSection("Ruch i czas przyjazdu", symbol: "car.2.fill",
                                 footer: "Ocena jakości danych nie jest prawdopodobieństwem przyjazdu na czas. Statystyczny przedział czasu przyjazdu nie jest jeszcze skalibrowany.") {
                    AstraValueRow("Pozostała geometria", meters(reliability.coverage.routeDistance))
                    AstraValueRow("Monitorowany korytarz", meters(reliability.coverage.monitoredDistance))
                    AstraValueRow("Świeże pomiary", meters(reliability.coverage.freshDistance))
                    AstraValueRow("Pokrycie korytarza", percent(reliability.coverage.corridorFraction))
                    AstraValueRow("Pokrycie pozostałej trasy", percent(reliability.coverage.routeFraction))
                    AstraValueRow("Jakość danych", reliability.level.title)
                    AstraValueRow("Budżet próbek", String(navigation.state.trafficSamplingBudget))
                    if let confidence = navigation.state.etaConfidence { AstraFootnote(confidence.explanation) }
                }
            }
            if let record = diagnostics.latest {
                AstraFormSection("Ostatnia decyzja", symbol: "arrow.triangle.branch",
                                 footer: "Niższa wartość rankingu jest lepsza. Składowe mają stałą skalę, a ranking uwzględnia limity objazdu. Brak porównywalnych danych wyłącza dane kryterium.") {
                    AstraValueRow("Źródło", record.source)
                    AstraValueRow("Preferencja", record.preference.title)
                    if let failure = record.failure { AstraFootnote(failure, tint: .astraWarning) }
                    if let seconds = record.calculationSeconds {
                        AstraValueRow("Obliczenie planu", seconds.formatted(.number.precision(.fractionLength(2)).locale(PolishRegionalFormat.locale)) + " s")
                    }
                    ForEach(Array(record.candidates.enumerated()), id: \.element.id) { index, candidate in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("Wariant \(index + 1)").font(.headline)
                                if candidate.id == record.selectedRouteID {
                                    AstraBadge(title: "Aktywny", symbol: "checkmark.circle.fill")
                                }
                            }
                            Text("\(meters(candidate.distance)) · \(candidate.eta.map { Int(ceil($0 / 60)).description + " min" } ?? "Droga zablokowana")")
                            Text(candidate.reason).font(.caption)
                            if let personal = candidate.personalEvidence {
                                Text("Wpływ personalizacji: \(personal.appliedWeight.formatted(.percent.locale(PolishRegionalFormat.locale)))")
                                    .font(.caption)
                                ForEach(Array(personal.contributions.prefix(8).enumerated()), id: \.offset) { _, contribution in
                                    Text("\(contribution.reason.title): pewność \(number(contribution.metrics.confidence)), siła \(number(contribution.metrics.strength)), dopasowanie \(number(contribution.metrics.relevance)), aktualność \(number(contribution.metrics.recency))")
                                        .font(.caption)
                                }
                            }
                            Text("Czas \(number(candidate.normalized.time)) · dystans \(number(candidate.normalized.distance)) · manewry \(candidate.normalized.comfort.map(number) ?? "brak danych")")
                                .font(.caption.monospaced())
                            Text("Nawierzchnia: \(candidate.normalized.surface.map(number) ?? "brak porównywalnych danych") · ruch: \(candidate.normalized.reliability.map(number) ?? "brak porównywalnych danych")")
                                .font(.caption)
                        }
                    }
                    Button("Eksportuj decyzję JSON", systemImage: "square.and.arrow.up") { export(record) }
                }
            } else {
                AstraFormSection { AstraFootnote("Diagnostyka decyzji pojawi się po wyznaczeniu trasy samochodowej.") }
            }
            AstraFormSection("Jakość rzeczywistych przejazdów", symbol: "checkmark.seal",
                             footer: "Pomiary zapisują się lokalnie co minutę i po przeliczeniu trasy. Porównujemy przewidywania z rzeczywistym przyjazdem; zmiana celu lub przystanków wyłącza przejazd z porównania. Różnice obejmują nieplanowane postoje. Sama liczba przeliczeń nie oznacza błędów.") {
                Button("Odtwórz pomiary czasu przyjazdu z historii", systemImage: "play.circle") {
                    qualityReplay = RouteQualityReplay.replay(trips)
                }
                if let qualityReplay {
                    AstraValueRow("Ukończone przejazdy z pomiarem", String(qualityReplay.journeys.count))
                    if let difference = qualityReplay.meanInitialAbsoluteError {
                        AstraValueRow("Średni błąd czasu przy starcie", qualityDuration(difference))
                        ForEach(qualityReplay.journeys, id: \.id) { journey in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Przejazd: \(qualityDuration(journey.actualDuration))")
                                Text("Średni błąd czasu przyjazdu: \(qualityDuration(journey.meanAbsoluteErrorSeconds)) · przeliczenia: \(journey.reroutes)")
                                    .font(.caption)
                            }
                        }
                        Button("Eksportuj pomiary jakości JSON", systemImage: "square.and.arrow.up") { export(qualityReplay) }
                    } else {
                        AstraFootnote("Brak ukończonych przejazdów z nowymi pomiarami i pokryciem zapisu co najmniej 80%.")
                    }
                }
            }
            AstraFormSection("Testy porównawcze", symbol: "gauge.with.dots.needle.67percent",
                             footer: "Scenariusze syntetyczne sprawdzają algorytmy bez sieci. Odtworzenie zapisanych pomiarów sprawdza ranking; nie oblicza ponownie drogi na serwerze tras.") {
                Button("Uruchom 120 scenariuszy syntetycznych", systemImage: "play.fill") {
                    run { RoutingBenchmarkSuite.run() }
                }.disabled(busy)
                Button("Odtwórz ranking zapisanych decyzji", systemImage: "arrow.counterclockwise") {
                    Task {
                        do {
                            let records = try await RoutingDiagnosticsArchive.shared.records()
                            guard !records.isEmpty else { error = "Brak zapisanych decyzji do odtworzenia."; return }
                            run { RoutingBenchmarkSuite.replay(records) }
                        } catch { self.error = error.localizedDescription }
                    }
                }.disabled(busy)
                Button("Importuj decyzję JSON do odtworzenia", systemImage: "square.and.arrow.down") { importing = true }.disabled(busy)
                if busy { ProgressView("Obliczanie…") }
                if let report {
                    Text(report.dataset).font(.caption)
                    AstraValueRow("Scenariusze", String(report.cases.count))
                    AstraValueRow("Różnice lub błędy", String(report.failures))
                    AstraValueRow("Czas zestawu", number(report.elapsedSeconds) + " s")
                    ForEach(report.cases.filter { !$0.passed }, id: \.id) { item in
                        Text("\(item.id): \(item.expected) → \(item.measured)").font(.caption).foregroundStyle(Color.astraWarning)
                    }
                    Button("Eksportuj raport JSON", systemImage: "square.and.arrow.up") { export(report) }
                }
            }
            if let error { AstraFormSection { AstraFootnote(error, tint: .astraWarning) } }
        }
        .astraScreen()
        .navigationTitle("Diagnostyka tras")
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "NaviAstra-routing-diagnostics") { result in
            if case .failure(let failure) = result { error = failure.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get(); let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let size = (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
                guard size <= 10_000_000 else { throw ValhallaFeatureError.message("Plik przekracza limit 10 MB.") }
                let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
                decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
                let record = try decoder.decode(RoutingDecisionRecord.self, from: Data(contentsOf: url))
                guard record.isReplayable else { throw ValhallaFeatureError.message("Nieobsługiwana wersja diagnostyki.") }
                run { RoutingBenchmarkSuite.replay([record]) }
            } catch { self.error = error.localizedDescription }
        }
    }
    private var deviationTitle: String {
        switch navigation.state.deviationState {
        case .onRoute: "Na trasie"
        case .suspicious: "Możliwe zjechanie z trasy"
        case .probablyOffRoute: "Prawdopodobnie poza trasą"
        case .offRoute: "Poza trasą"
        }
    }
    private func percent(_ value: Double) -> String { "\(Int((min(1, max(0, value)) * 100).rounded()))%" }
    private func meters(_ value: Double) -> String { (value / 1_000).formatted(.number.precision(.fractionLength(1)).locale(PolishRegionalFormat.locale)) + " km" }
    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(3)).locale(PolishRegionalFormat.locale)) }
    private func qualityDuration(_ seconds: Double) -> String {
        (seconds / 60).formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "pl_PL"))) + " min"
    }
    private func run(_ work: @escaping @Sendable () -> RoutingBenchmarkReport) {
        busy = true; error = nil
        Task { report = await Task.detached(priority: .utility) { work() }.value; busy = false }
    }
    private func export<T: Encodable>(_ value: T) {
        do {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
            encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
            document = RoutingDiagnosticDocument(data: try encoder.encode(value)); exporting = true
        } catch { self.error = error.localizedDescription }
    }
}
