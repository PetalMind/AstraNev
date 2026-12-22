#if os(iOS)
import SwiftUI

struct IOSPlannedTripCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let entry: IOSPlannedTripLibrarySnapshot.Entry
    let regular: Bool
    let refreshing: Bool
    private var trip: PlannedTrip { entry.trip }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AstraRow(trip.displayTitle, subtitle: trip.transportMode.title, symbol: trip.transportMode.symbol,
                     filledIcon: true)
            schedule
            AstraTripEndpoints(origin: trip.origin.name, destination: trip.destination.name)
            routeStatus
        }
        .astraCard()
        .accessibilityElement(children: .combine)
        .accessibilityHint("Otwórz szczegóły i działania podróży")
    }

    @ViewBuilder
    private var schedule: some View {
        if regular {
            Label(IOSPlannedTripLibrarySnapshot.scheduleTitle(trip), systemImage: "repeat")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            timeRow(trip.targetDate)
        } else if let occurrence = entry.occurrence {
            timeRow(occurrence)
            if trip.timing == .arrival, let departure = trip.departure(for: occurrence) {
                Label("Wyjazd około \(PolishRegionalFormat.time(departure, timeZone: trip.calendar.timeZone))", systemImage: "arrow.up.forward")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
            }
            if trip.repeatRule != .never {
                Label(IOSPlannedTripLibrarySnapshot.scheduleTitle(trip), systemImage: "repeat")
                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
            }
        } else {
            AstraFootnote("Termin minął lub został wykorzystany")
        }
    }

    @ViewBuilder
    private var routeStatus: some View {
        if refreshing {
            AstraLoadingRow(title: "Odświeżam trasę…")
        } else if trip.refreshError != nil {
            Label("Trasa wymaga odświeżenia", systemImage: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.medium)).foregroundStyle(Color.astraWarning)
        } else if let estimate = trip.estimate {
            VStack(alignment: .leading, spacing: 3) {
                Label(TravelDurationFormatter.string(minutes: Int(ceil(estimate.travelSeconds / 60))), systemImage: "clock")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.naviTextPrimary)
                AstraFootnote("Obliczono \(PolishRegionalFormat.dateTime(estimate.updatedAt, timeZone: trip.calendar.timeZone))")
            }
        } else {
            AstraFootnote("Czas trasy nie został jeszcze obliczony")
        }
    }

    private func timeRow(_ date: Date) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        return layout {
            Text(PolishRegionalFormat.time(date, timeZone: trip.calendar.timeZone))
                .font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                .foregroundStyle(Color.naviTextPrimary)
            Text(trip.timing.title).font(.subheadline).foregroundStyle(Color.naviTextSecondary)
        }
    }
}

/// Start i cel połączone linią trasy, z opcjonalnymi punktami pośrednimi.
struct AstraTripEndpoints: View {
    let origin: String
    var stops: [String] = []
    let destination: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            point(origin, symbol: "circle.circle.fill", tint: .astraLocation)
            ForEach(Array(stops.enumerated()), id: \.offset) { index, stop in
                point(stop, symbol: "\(index + 1).circle.fill", tint: .naviTextSecondary)
            }
            point(destination, symbol: "flag.circle.fill", tint: .accentColor)
        }
    }

    private func point(_ name: String, symbol: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 22).accessibilityHidden(true)
            Text(name).foregroundStyle(Color.naviTextPrimary).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
    }
}
#endif
