#if os(iOS)
import SwiftUI

struct RoadReportEditor: View {
    let coordinate: Coordinate?
    let locationTimestamp: Date?
    let onChange: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var store = LocalRoadReportStore.shared
    @State private var kind: RoadReportKind = .hazard
    @State private var errorMessage: String?
    @State private var saving = false
    @State private var savedReport: LocalRoadReport?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AstraGlass.Space.section) {
                    kindPicker
                    if coordinate == nil {
                        AstraNotice("Czekam na świeżą, dokładną pozycję GPS.",
                                    symbol: "location.slash.fill", tint: .astraWarning)
                    }
                    if let errorMessage {
                        AstraNotice(errorMessage, symbol: "exclamationmark.triangle.fill", tint: .astraDanger)
                    }
                    actions
                    information
                    localReports
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
                .astraReadableColumn()
            }
            .astraScreen(tint: .astraWarning)
            .environment(\.locale, PolishRegionalFormat.locale)
            .navigationTitle("Zgłoś zdarzenie")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zamknij", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    private var kindPicker: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 10)], spacing: 10) {
            ForEach(RoadReportKind.allCases) { option in
                let isSelected = option == kind
                Button { withAnimation(AstraGlass.snappy) { kind = option } } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        AstraIconTile(symbol: option.symbol, tint: .astraWarning, size: 44, filled: isSelected)
                        Text(option.title)
                            .font(.headline)
                            .foregroundStyle(Color.naviTextPrimary)
                            .multilineTextAlignment(.leading)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
                    .astraPlate(radius: AstraGlass.Radius.card, tint: isSelected ? .astraWarning : nil,
                                selected: isSelected)
                }
                .buttonStyle(.astraPress)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Rodzaj zdarzenia")
        .sensoryFeedback(.selection, trigger: kind)
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if SharedRoadReportsClient.endpoint != nil {
                AstraActionButton("Udostępnij zgłoszenie innym", symbol: "person.2.wave.2.fill", busy: saving) {
                    save(shared: true)
                }
                AstraActionButton("Zapisz tylko na tym urządzeniu", symbol: "iphone", kind: .secondary, busy: saving) {
                    save(shared: false)
                }
            } else {
                AstraActionButton("Zapisz tylko na tym urządzeniu", symbol: "checkmark", busy: saving) {
                    save(shared: false)
                }
            }
        }
        .disabled(coordinate == nil || saving)
    }

    private var information: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Punkt zgłoszenia to Twoja bieżąca pozycja GPS. Zgłoszenie jest niepotwierdzone i wygaśnie po 30 minutach.")
            Text(SharedRoadReportsClient.endpoint != nil
                 ? "Udostępnisz rodzaj zdarzenia, przybliżony punkt (około 100 m) i czas. Nie wysyłamy historii trasy, danych konta ani identyfikatora urządzenia."
                 : "Wspólne zgłoszenia nie są skonfigurowane. Lokalny zapis jest widoczny wyłącznie na tym urządzeniu.")
            Text("Usunięcie lokalnego zapisu nie usuwa udostępnionego wpisu. Wspólny wpis wygaśnie po 30 minutach.")
            Text("Zgłoszenie korka jest obserwacją użytkownika, a nie pomiarem prędkości. Nie zmienia czasu przejazdu ani automatycznie trasy.")
        }
        .font(.footnote)
        .foregroundStyle(Color.naviTextSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .astraCard()
    }

    private var localReports: some View {
        VStack(alignment: .leading, spacing: 12) {
            AstraSectionHeader("Moje zgłoszenia lokalne")
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let reports = store.reports.filter { $0.expiresAt > context.date }
                if reports.isEmpty {
                    Text("Brak aktywnych zgłoszeń")
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(reports) { report in
                            AstraRow(report.kind.title,
                                     subtitle: "Wygasa o \(PolishRegionalFormat.time(report.expiresAt))",
                                     symbol: report.kind.symbol, tint: .astraWarning) {
                                AstraIconButton("Usuń lokalnie", symbol: "trash", tint: .astraDanger, size: 38) {
                                    do { try store.remove(report.id); onChange() }
                                    catch { self.errorMessage = RoadReportError.storage.errorDescription }
                                }
                            }
                            .padding(.vertical, 8)
                            if report.id != reports.last?.id { AstraRowDivider() }
                        }
                    }
                    .padding(.horizontal, 14)
                    .astraPlate(radius: AstraGlass.Radius.card)
                }
            }
        }
    }

    private func save(shared: Bool) {
        guard let coordinate, let locationTimestamp, (-5...60).contains(Date().timeIntervalSince(locationTimestamp)) else { errorMessage = RoadReportError.invalidLocation.errorDescription; return }
        saving = true; errorMessage = nil
        Task { @MainActor in
            defer { saving = false }
            do {
                let report: LocalRoadReport
                if let savedReport, savedReport.kind == kind, LocalRoadReportStore.valid(savedReport, at: Date()) {
                    report = savedReport
                } else {
                    report = try store.add(kind: kind, coordinate: coordinate)
                    savedReport = report
                    onChange()
                }
                if shared { try await SharedRoadReportsClient.publish(report) }
                dismiss()
            } catch let failure as RoadReportError { errorMessage = failure.errorDescription }
            catch { errorMessage = RoadReportError.server.errorDescription }
        }
    }
}
#endif
