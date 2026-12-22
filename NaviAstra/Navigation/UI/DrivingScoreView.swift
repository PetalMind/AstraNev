import SwiftUI

/// Karta oceny wspólna dla podsumowania przejazdu i historii.
struct DrivingScoreSummaryCard: View {
    let trip: TripRecord
    @State private var showsReport = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button {
            showsReport = true
        } label: {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                : AnyLayout(HStackLayout(spacing: 16))
            layout {
                if let score = trip.drivingScore {
                    DrivingScoreGauge(score: score, size: 68)
                } else {
                    AstraIconTile(symbol: "steeringwheel", tint: .naviTextSecondary, size: 56)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ocena prowadzenia").font(.headline)
                    Text(trip.drivingScore?.headline ?? trip.scoreUnavailableReason ?? "Ocena niedostępna")
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                AstraChevron()
            }
            .foregroundStyle(Color.naviTextPrimary)
            .astraCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.astraPress)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Otwiera szczegółową ocenę prowadzenia")
        .sheet(isPresented: $showsReport) {
            NavigationStack {
                DrivingScoreReport(trip: trip)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Gotowe", systemImage: "checkmark") { showsReport = false }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
        }
    }
}

struct DrivingScoreHistoryLabel: View {
    let score: DrivingScore

    var body: some View {
        AstraBadge(title: "\(score.score)/100 · \(score.headline)", symbol: "steeringwheel", tint: score.displayColor)
            .monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Ocena prowadzenia: \(score.score) na 100. \(score.headline). Zobacz szczegóły")
    }
}

private struct DrivingScoreGauge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let score: DrivingScore
    var size: CGFloat = 156
    @ScaledMetric(relativeTo: .title) private var textScale = 1.0
    @State private var drawn = false

    var body: some View {
        let dimension = size * min(textScale, 1.5)
        let line = dimension * 0.09
        ZStack {
            Circle().stroke(score.displayColor.opacity(0.16), lineWidth: line)
            Circle()
                .trim(from: 0, to: drawn ? CGFloat(min(100, max(0, score.score))) / 100 : 0)
                .stroke(score.displayColor.gradient, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(score.score)")
                    .font(.system(size: dimension * 0.34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("na 100")
                    .font(.system(size: dimension * 0.12, weight: .medium))
                    .foregroundStyle(Color.naviTextSecondary)
            }
        }
        .padding(line / 2)
        .frame(width: dimension, height: dimension)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.8)) { drawn = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wynik \(score.score) na 100")
    }
}

struct DrivingScoreReport: View {
    let trip: TripRecord
    @State private var showsMethodology = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AstraGlass.Space.section) {
                AstraSectionHeader(trip.destination.name, subtitle: TripHistoryFormat.date(trip.startedAt))

                if let score = trip.drivingScore {
                    scoredContent(score)
                } else {
                    unavailableContent
                }

                methodology
            }
            .padding(18)
            .astraReadableColumn()
        }
        .foregroundStyle(Color.naviTextPrimary)
        .astraScreen(tint: trip.drivingScore?.displayColor ?? .accentColor)
        .environment(\.locale, TripHistoryFormat.locale)
        .navigationTitle("Ocena prowadzenia")
        .inlineDrivingScoreTitle()
    }

    private func scoredContent(_ score: DrivingScore) -> some View {
        VStack(alignment: .leading, spacing: AstraGlass.Space.section) {
            VStack(spacing: 14) {
                DrivingScoreGauge(score: score)
                VStack(spacing: 3) {
                    Text(score.headline).font(.title2.weight(.bold))
                    Text("Oceniono \(score.scoredCategoryCount) z 4 kategorii")
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                }
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .astraPlate(radius: AstraGlass.Radius.sheet, tint: score.displayColor)

            AstraNotice("Wskazówka", message: score.coachingTip, symbol: "lightbulb.fill", tint: .accentColor)

            VStack(alignment: .leading, spacing: 12) {
                AstraSectionHeader("Co składa się na wynik")
                category("Płynność", symbol: "waveform.path", value: score.smoothnessScore,
                         detail: "Mocne przyspieszenia: \(score.harshAccelerationCount) · hamowania: \(score.harshBrakingCount)")
                category("Prędkość", symbol: "speedometer", value: score.speedScore,
                         detail: "Wykryte przekroczenia: \(score.speedingEventCount) · czas: \(speedingTime(score.speedingDuration))",
                         partialObservation: score.speedingEventCount > 0)
                category("Zakręty", symbol: "arrow.triangle.turn.up.right.diamond", value: score.cornersScore,
                         detail: "Mocne zmiany kierunku przy wyższej prędkości: \(score.aggressiveCornerCount)")
                category("Stabilność", symbol: "arrow.left.and.right", value: score.stabilityScore,
                         detail: "Równomierność zmian tempa przy prędkości od około 29 km/h.")
            }

            VStack(alignment: .leading, spacing: 8) {
                Label("Dostępność danych", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.headline)
                    .foregroundStyle(Color.naviTextPrimary)
                Text("Limity prędkości były znane przez \(Int((min(1, max(0, score.speedLimitCoverage)) * 100).rounded()))% czasu jazdy.")
                if score.speedScore == nil {
                    Text("Prędkość nie weszła do wyniku. Potrzeba co najmniej 60 sekund pomiarów ze znanym limitem i pokrycia 40% czasu jazdy.")
                } else if score.speedLimitCoverage < 1 {
                    Text("Ocena prędkości dotyczy tylko odcinków ze znanym limitem.")
                }
                Text("Brak danych w kategorii nie oznacza 100 punktów — ta kategoria jest pomijana, a wagi pozostałych są przeliczane.")
            }
            .font(.footnote)
            .foregroundStyle(Color.naviTextSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .astraCard()
        }
    }

    private func category(_ title: String, symbol: String, value: Int?, detail: String,
                          partialObservation: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            AstraRow(title, symbol: symbol) {
                Text(value.map { "\($0)/100" } ?? "Brak danych")
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(value == nil ? Color.naviTextSecondary : Color.naviTextPrimary)
            }
            if let value {
                Gauge(value: Double(min(100, max(0, value))), in: 0...100) { EmptyView() }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .tint(Color.accentColor)
                    .accessibilityHidden(true)
            }
            Text(value != nil ? detail : (partialObservation
                ? detail + " — na odcinkach ze znanym limitem; za mało danych do oceny."
                : "Za mało wiarygodnych pomiarów do oceny tej kategorii."))
                .font(.footnote)
                .foregroundStyle(Color.naviTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .astraCard()
        .accessibilityElement(children: .combine)
    }

    private var unavailableContent: some View {
        AstraEmptyState("Ocena niedostępna",
                        message: [trip.scoreUnavailableReason ?? "W tym przejeździe nie zapisano oceny prowadzenia.",
                                  "Brak wyniku nie oznacza złej jazdy. Aplikacja nie zastępuje brakujących pomiarów domyślną oceną."]
                            .joined(separator: "\n\n"),
                        symbol: "waveform.path")
            .astraPlate(radius: AstraGlass.Radius.card)
    }

    private var methodology: some View {
        AstraDisclosure(title: "Jak powstaje ocena?", symbol: "function", isExpanded: $showsMethodology) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Wynik jest szacunkiem na podstawie GPS. Oceniane są przyspieszenia i hamowania, jazda względem znanego limitu, zmiany kierunku oraz stabilność tempa.")
                Text("Wagi: płynność 35%, prędkość 30%, zakręty 20%, stabilność 15%. Do wyniku potrzeba co najmniej 3 kategorii, 15 poprawnych próbek, 2 km i 90 sekund jazdy.")
                Text("Zdarzenia prędkości są wykrywane po przekroczeniu znanego limitu o ponad 5 km/h w kolejnych pomiarach. Ten próg filtruje pomiary i nie zmienia obowiązującego ograniczenia.")
                Text("GPS nie opisuje sytuacji na drodze ani powodu hamowania. Wynik nie jest oceną bezpieczeństwa kierowcy; warunki na drodze i jakość sygnału wpływają na pomiary.")
            }
            .font(.footnote)
            .foregroundStyle(Color.naviTextSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .astraCard(padding: 14)
    }

    private func speedingTime(_ duration: TimeInterval) -> String {
        let seconds = max(0, Int(duration.rounded()))
        if seconds < 60 { return "\(seconds) s" }
        return "\(seconds / 60) min \(seconds % 60) s"
    }
}

private extension View {
    @ViewBuilder
    func inlineDrivingScoreTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

private extension DrivingScore {
    var displayColor: Color {
        switch score {
        case 80...: Color(naviHex: NaviAstraColorPalette.success)
        case 60..<80: Color(naviHex: NaviAstraColorPalette.warning)
        default: Color(naviHex: NaviAstraColorPalette.danger)
        }
    }

    var coachingTip: String {
        let losses: [(Double, String)] = [
            (smoothnessScore.map { Double(100 - $0) * 0.35 } ?? -1,
             "Najwięcej punktów ubyło za mocne przyspieszenia i hamowania. Gdy warunki pozwalają, zmieniaj tempo łagodniej i utrzymuj odstęp."),
            (speedScore.map { Double(100 - $0) * 0.30 } ?? -1,
             "Najwięcej punktów ubyło za jazdę powyżej znanego limitu. Dostosuj prędkość do znaków i warunków na drodze."),
            (cornersScore.map { Double(100 - $0) * 0.20 } ?? -1,
             "Najwięcej punktów ubyło za mocne zmiany kierunku przy wyższej prędkości. Zmniejszaj prędkość przed zakrętem, gdy pozwala na to sytuacja."),
            (stabilityScore.map { Double(100 - $0) * 0.15 } ?? -1,
             "Najwięcej punktów ubyło za zmiany tempa przy wyższej prędkości. Gdy warunki pozwalają, utrzymuj równomierne tempo.")
        ]
        guard let largest = losses.max(by: { $0.0 < $1.0 }), largest.0 > 0 else {
            return "W dostępnych pomiarach nie wykryto zdarzeń obniżających wynik."
        }
        return largest.1
    }
}
