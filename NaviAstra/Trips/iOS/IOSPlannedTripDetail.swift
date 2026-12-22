#if os(iOS)
import SwiftUI

struct IOSPlannedTripDetail: View {
    let trip: PlannedTrip
    let navigationIsActive: Bool
    let refreshing: Bool
    let onEdit: (PlannedTrip) -> Void
    let onStart: (PlannedTrip) -> Void
    let onRefresh: () -> Void
    let onSkip: () -> Void
    let onDelete: () -> Void
    @State private var showsSettings = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            content(occurrence: trip.occurrences(after: context.date).first)
        }
    }

    private func content(occurrence: Date?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero(occurrence: occurrence)

                VStack(alignment: .leading, spacing: 14) {
                    AstraTripEndpoints(origin: trip.origin.name, stops: trip.waypoints.map(\.name),
                                       destination: trip.destination.name)
                    AstraActionButton("Podgląd i edycja na mapie", symbol: "map", kind: .secondary) { onEdit(trip) }
                }
                .astraCard()

                estimateCard(canRefresh: occurrence != nil)

                AstraDisclosure(title: "Przypomnienia i ustawienia planu", symbol: "bell.fill", isExpanded: $showsSettings) {
                    planSettings
                }
                .astraCard(padding: 14)

                if occurrence != nil {
                    AstraActionButton("Pomiń najbliższy termin", symbol: "calendar.badge.minus", kind: .secondary, action: onSkip)
                }
                AstraActionButton("Usuń plan", symbol: "trash", kind: .destructive, action: onDelete)
            }
            .padding(18)
            .astraReadableColumn()
        }
        .astraScreen()
        .navigationTitle("Zaplanowana podróż")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if navigationIsActive {
                    AstraFootnote("Zakończ bieżącą nawigację, aby rozpocząć następną podróż.")
                }
                AstraActionButton("Rozpocznij z bieżącego miejsca", symbol: "location.fill") { onStart(trip) }
                    .disabled(navigationIsActive)
            }
            .padding(12)
            .astraPanel(radius: AstraGlass.Radius.sheet)
            .padding(.horizontal, 14)
            .padding(.bottom, 6)
            .astraReadableColumn()
        }
    }

    private func hero(occurrence: Date?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                AstraIconTile(symbol: trip.transportMode.symbol, size: 54, filled: true)
                Text(trip.displayTitle)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Color.naviTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            if let occurrence {
                Text("\(trip.timing.title): \(PolishRegionalFormat.dateTime(occurrence, dateStyle: .complete, timeZone: trip.calendar.timeZone))")
                    .font(.headline)
                    .foregroundStyle(Color.naviTextPrimary)
                if let departure = trip.departure(for: occurrence) {
                    AstraMetric(value: PolishRegionalFormat.time(departure, timeZone: trip.calendar.timeZone),
                                caption: "Wyjazd około", tint: .accentColor, emphasis: .hero)
                }
            } else {
                Text("Termin minął lub został wykorzystany. Możesz zaplanować tę trasę ponownie.")
                    .font(.subheadline).foregroundStyle(Color.naviTextSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .astraCard(padding: 18)
    }

    private func estimateCard(canRefresh: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            AstraSectionHeader("Ostatnie przeliczenie", symbol: "clock.arrow.circlepath")
            if let estimate = trip.estimate {
                HStack(alignment: .top, spacing: 16) {
                    AstraMetric(value: TravelDurationFormatter.string(minutes: Int(ceil(estimate.travelSeconds / 60))),
                                caption: "Czas przejazdu")
                    AstraMetric(value: String(format: "%.1f km", locale: PolishRegionalFormat.locale, estimate.distanceMeters / 1_000),
                                caption: "Dystans")
                }
                Text("Przyjazd około \(PolishRegionalFormat.dateTime(estimate.arrival, timeZone: trip.calendar.timeZone))")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.naviTextPrimary)
                AstraFootnote("Obliczono \(PolishRegionalFormat.dateTime(estimate.updatedAt, timeZone: trip.calendar.timeZone))")
                if !estimate.preferredRouteMatched {
                    AstraFootnote("Poprzedni wariant jest niedostępny. Użyto aktualnej rekomendacji.", tint: .astraWarning)
                }
            } else {
                AstraFootnote("Czas trasy nie został jeszcze obliczony")
            }
            if trip.refreshError != nil {
                AstraNotice("Nie udało się odświeżyć trasy. Zapisany plan pozostaje dostępny.",
                            symbol: "exclamationmark.triangle.fill", tint: .astraWarning)
            }
            AstraActionButton("Odśwież czas przejazdu", symbol: "arrow.clockwise", kind: .secondary,
                              busy: refreshing, action: onRefresh)
                .disabled(refreshing || !canRefresh)
        }
        .astraCard()
    }

    private var planSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            AstraValueRow("Transport", trip.transportMode.title)
            AstraValueRow("Powtarzanie", IOSPlannedTripLibrarySnapshot.scheduleTitle(trip))
            AstraValueRow("Bufor", "\(trip.bufferMinutes) min")
            if !trip.waypoints.isEmpty { AstraValueRow("Czas postojów", "\(trip.stopMinutes) min") }
            Text(trip.reminderMinutes.isEmpty ? "Przypomnienia wyłączone" : "Przypomnienia: " + trip.reminderMinutes.sorted(by: >).map { $0 == 0 ? "w chwili wyjazdu" : $0 == 1_440 ? "dzień wcześniej" : "\($0) min wcześniej" }.joined(separator: ", "))
                .font(.subheadline)
                .foregroundStyle(Color.naviTextPrimary)
            if trip.timeZoneIdentifier != TimeZone.current.identifier {
                AstraValueRow("Strefa czasowa", trip.calendar.timeZone.localizedName(for: .generic, locale: PolishRegionalFormat.locale) ?? trip.timeZoneIdentifier)
            }
        }
    }
}
#endif
