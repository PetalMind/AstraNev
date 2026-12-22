import SwiftUI

struct DrivingLearningDiagnosticsView: View {
    @State private var engine = DrivingLearningEngine.shared

    var body: some View {
        AstraFormSection("Pamięć personalizacji", symbol: "brain",
                         footer: "Liczby wynikają z lokalnej bazy. Brak informacji o dawnych propozycjach nie jest traktowany jako zero szans wyboru.") {
            AstraValueRow("Baza danych", engine.databaseBytes.map {
                $0.formatted(.byteCount(style: .file).locale(PolishRegionalFormat.locale))
            } ?? "Pomiar niedostępny")
            AstraValueRow("Dopasowane przejazdy", "\(engine.learnedTripCount)")
            AstraValueRow("Oczekujące ślady", "\(engine.pendingCount)")
            AstraValueRow("Odcinki w przejazdach", "\(engine.segmentCount)")
            AstraValueRow("Dopasowane propozycje tras", "\(engine.offeredVariantCount)")
            AstraValueRow("Wzorce tras", "\(engine.patterns.count)")
            AstraValueRow("Własne warianty", "\(engine.shortcuts.count)")
            AstraValueRow("Dojazdy", "\(engine.approaches.count)")
            AstraValueRow("Dowody i działania", "\(engine.evidence.count)")
        }
        AstraFormSection("Ostatnie powody uczenia", symbol: "sparkles") {
            if engine.evidence.isEmpty { AstraFootnote("Brak dowodów uczenia.") }
            ForEach(Array(engine.evidence.prefix(30))) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.source.title).font(.subheadline.weight(.semibold))
                    AstraFootnote(TripHistoryFormat.date(item.timestamp))
                    Text(item.subject).font(.caption.monospaced()).textSelection(.enabled)
                    if let tripID = item.tripID { Text("Przejazd: \(tripID.uuidString)").font(.caption.monospaced()) }
                    if let before = item.confidenceBefore, let after = item.confidenceAfter {
                        Text("Pewność: \(confidence(before)) → \(confidence(after))").font(.footnote)
                    }
                    if let offered = item.offeredAlternative {
                        Text("Zaproponowano \(offered.count) wariantów").font(.footnote)
                    } else if item.source == .legacyImport {
                        AstraFootnote("Dawne propozycje wariantów: brak danych")
                    }
                }
            }
        }
    }

    private func confidence(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2)).locale(PolishRegionalFormat.locale))
    }
}
