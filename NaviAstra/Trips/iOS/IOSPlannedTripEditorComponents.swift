#if os(iOS)
import SwiftUI

struct IOSPlannedTripTimeSummary: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let departure: Date
    let arrival: Date
    let timeZone: TimeZone

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 24))
        layout {
            time("Wyjazd około", date: departure, emphasized: true)
            time("Przyjazd około", date: arrival, emphasized: false)
        }
    }

    private func time(_ title: String, date: Date, emphasized: Bool) -> some View {
        AstraMetric(value: PolishRegionalFormat.time(date, timeZone: timeZone), caption: title,
                    tint: emphasized ? .accentColor : nil, emphasis: .hero)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }
}

struct IOSPlannedTripWeekdayPicker: View {
    @Binding var weekdays: Set<Int>
    @ScaledMetric(relativeTo: .body) private var minimumDayWidth: CGFloat = 44

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumDayWidth), spacing: 6)], spacing: 8) {
            ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                Button {
                    if weekdays.contains(day) { weekdays.remove(day) }
                    else { weekdays.insert(day) }
                } label: {
                    let isSelected = weekdays.contains(day)
                    Text(String(PolishRegionalFormat.weekday(day).prefix(2))).font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: AstraGlass.target)
                        .foregroundStyle(isSelected ? Color.astraOnAccent : Color.naviTextPrimary)
                        .background { if isSelected { Capsule().fill(Color.accentColor.gradient) } }
                        .background(Color.primary.opacity(0.06), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.astraPress)
                .accessibilityLabel(PolishRegionalFormat.weekday(day))
                .accessibilityAddTraits(weekdays.contains(day) ? .isSelected : [])
            }
        }
    }
}

struct IOSPlannedTripRouteOption: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let route: NavigationRoute
    let index: Int
    let selected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Label {
                    Text("Wariant \(index + 1)").foregroundStyle(Color.naviTextPrimary)
                } icon: {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : Color.naviTextSecondary)
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 4) {
                    Text(TravelDurationFormatter.string(minutes: Int(ceil(route.expectedTravelTime / 60))))
                        .font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                        .foregroundStyle(Color.naviTextPrimary)
                    Text(String(format: "%.1f km", locale: PolishRegionalFormat.locale, route.distance / 1_000))
                        .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                }
            }
            .padding(14).frame(minHeight: 64).contentShape(Rectangle())
            .background(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: AstraGlass.Radius.small, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: AstraGlass.Radius.small, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2)
            }
        }
        .buttonStyle(.astraPress)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
#endif
