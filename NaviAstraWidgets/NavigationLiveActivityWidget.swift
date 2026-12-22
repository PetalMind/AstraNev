import ActivityKit
import SwiftUI
import WidgetKit

@main
struct NaviAstraWidgets: WidgetBundle {
    var body: some Widget { NavigationLiveActivityWidget() }
}

struct NavigationLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NavigationActivityAttributes.self) { context in
            NavigationLockScreenView(presentation: .init(context: context))
                .environment(\.locale, Locale(identifier: "pl_PL"))
                // Bez własnego tła system układa aktywność na szkle ekranu blokady.
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            let presentation = NavigationActivityPresentation(context: context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    NavigationActivityLens(presentation: presentation, side: 48)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(presentation.maneuverLabel)
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    NavigationIslandGuidanceView(presentation: presentation)
                        .environment(\.locale, Locale(identifier: "pl_PL"))
                }
            } compactLeading: {
                NavigationActivityManeuver(presentation: presentation, size: 20)
                    .foregroundStyle(NavigationActivityStyle.accentBright)
            } compactTrailing: {
                Text(presentation.compactLabel)
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .accessibilityLabel(presentation.maneuverLabel)
            } minimal: {
                NavigationActivityManeuver(presentation: presentation, size: 20)
                    .foregroundStyle(NavigationActivityStyle.accentBright)
                    .accessibilityLabel(presentation.maneuverLabel)
            }
            .keylineTint(NavigationActivityStyle.accentBright)
        }
    }
}

/// Kolory marki dla osobnego celu widżetów; wartości odpowiadają `NaviAstraColorPalette`.
private enum NavigationActivityStyle {
    static let accent = Color(red: 0x8B / 255, green: 0x2F / 255, blue: 0xE0 / 255)
    static let accentBright = Color(red: 0xC0 / 255, green: 0x8B / 255, blue: 0xFF / 255)
    static let location = Color(red: 0x00 / 255, green: 0xB8 / 255, blue: 0xD9 / 255)
    static let warning = Color(red: 0xF5 / 255, green: 0xA5 / 255, blue: 0x24 / 255)

    static func route(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0x5A / 255, green: 0xA2 / 255, blue: 1)
            : Color(red: 0x1E / 255, green: 0x5F / 255, blue: 0xE0 / 255)
    }
}

/// One display policy for the Lock Screen and every Dynamic Island presentation.
private struct NavigationActivityPresentation {
    static let locale = Locale(identifier: "pl_PL")
    let state: NavigationActivityAttributes.ContentState
    let isPositionStale: Bool

    init(context: ActivityViewContext<NavigationActivityAttributes>) {
        state = context.state
        isPositionStale = context.isStale || context.state.gpsSignalLost
    }

    var hasCurrentGuidance: Bool { !isPositionStale && !state.isRerouting }
    var guidanceLine: String? {
        guard hasCurrentGuidance else { return nil }
        return state.roadName.isEmpty ? state.instruction : state.roadName
    }
    var maneuverLabel: String {
        if isPositionStale { return "Ustalanie pozycji" }
        if state.isRerouting { return "Przeliczanie trasy" }
        return state.maneuverDistance.map { Self.distance($0) } ?? "Do celu"
    }
    var compactLabel: String {
        isPositionStale ? "…" : state.isRerouting ? "…" : Self.distance(state.maneuverDistance)
    }
    var statusSymbol: String {
        isPositionStale ? "location.slash" : state.isRerouting ? "arrow.triangle.2.circlepath" : "map"
    }
    var statusDescription: String {
        if isPositionStale { return "Ustalanie bieżącej pozycji" }
        if state.isRerouting { return "Obliczanie nowej trasy…" }
        return "Odległość i czas trasy niedostępne"
    }
    var arrivalLabel: String? {
        state.arrivalTime?.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Self.locale))
    }
    var progress: Double { state.routeProgress.isFinite ? min(1, max(0, state.routeProgress)) : 0 }

    static func distance(_ meters: Double?) -> String {
        guard let meters, meters.isFinite, (0...400_000_000).contains(meters) else { return "—" }
        if meters >= 1_000 {
            return (meters / 1_000).formatted(.number.precision(.fractionLength(1)).locale(locale)) + " km"
        }
        return (Double(Int((meters / 10).rounded()) * 10)).formatted(.number.precision(.fractionLength(0)).locale(locale)) + " m"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, (0...31_536_000).contains(seconds) else { return "—" }
        let minutes = max(0, Int(ceil(seconds / 60)))
        return minutes >= 60 ? "\(minutes / 60) godz. \(minutes % 60) min" : "\(minutes) min"
    }
}

private struct NavigationLockScreenView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let presentation: NavigationActivityPresentation

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            if !dynamicTypeSize.isAccessibilitySize,
               presentation.hasCurrentGuidance, let sketch = presentation.state.routeSketch {
                NavigationActivityRouteDiagram(sketch: sketch)
                    .frame(width: 92, height: 112)
                    .privacySensitive()
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    NavigationActivityLens(presentation: presentation, side: 50)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(presentation.maneuverLabel)
                            .font(.system(.title2, design: .rounded, weight: .bold))
                            .monospacedDigit()
                        if let guidance = presentation.guidanceLine {
                            Text(guidance)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .privacySensitive()
                        }
                    }
                }
                NavigationActivitySummary(presentation: presentation)
                NavigationActivityProgress(presentation: presentation)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}

private struct NavigationIslandGuidanceView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let presentation: NavigationActivityPresentation

    var body: some View {
        HStack(spacing: 12) {
            if !dynamicTypeSize.isAccessibilitySize,
               presentation.hasCurrentGuidance, let sketch = presentation.state.routeSketch {
                NavigationActivityRouteDiagram(sketch: sketch)
                    .frame(width: 76, height: 76)
                    .privacySensitive()
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 8) {
                if let guidance = presentation.guidanceLine {
                    Text(guidance)
                        .font(.headline)
                        .lineLimit(2)
                        .privacySensitive()
                }
                NavigationActivitySummary(presentation: presentation)
                NavigationActivityProgress(presentation: presentation)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct NavigationActivityManeuver: View {
    let presentation: NavigationActivityPresentation
    let size: CGFloat

    var body: some View {
        ManeuverIcon(type: presentation.hasCurrentGuidance ? presentation.state.maneuver : nil,
                     fallbackSymbol: presentation.hasCurrentGuidance ? presentation.state.symbolName : presentation.statusSymbol,
                     size: size,
                     roundabout: presentation.hasCurrentGuidance ? presentation.state.roundabout : nil)
    }
}

/// Soczewka manewru w kolorze marki; przy braku pozycji lub przeliczaniu zmienia kolor na ostrzegawczy.
private struct NavigationActivityLens: View {
    let presentation: NavigationActivityPresentation
    let side: CGFloat

    var body: some View {
        let current = presentation.hasCurrentGuidance
        NavigationActivityManeuver(presentation: presentation, size: side * 0.6)
            .foregroundStyle(current ? Color.white : Color.black)
            .frame(width: side, height: side)
            .background((current ? NavigationActivityStyle.accent : NavigationActivityStyle.warning).gradient, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
    }
}

private struct NavigationActivitySummary: View {
    let presentation: NavigationActivityPresentation

    var body: some View {
        if presentation.hasCurrentGuidance,
           let remaining = presentation.state.remainingDistance,
           let time = presentation.state.remainingTime {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    remainingSummary(time: time, distance: remaining)
                    Spacer(minLength: 0)
                    arrival
                }
                VStack(alignment: .leading, spacing: 3) {
                    remainingSummary(time: time, distance: remaining)
                    arrival
                }
            }
            .font(.system(.footnote, design: .rounded, weight: .semibold))
            .monospacedDigit()
        } else {
            Label(presentation.statusDescription, systemImage: presentation.statusSymbol)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func remainingSummary(time: TimeInterval, distance: Double) -> some View {
        Text("\(NavigationActivityPresentation.duration(time)) · \(NavigationActivityPresentation.distance(distance))")
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var arrival: some View {
        if let arrival = presentation.arrivalLabel {
            Text("Przyjazd \(arrival)")
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }
}

private struct NavigationActivityProgress: View {
    @Environment(\.colorScheme) private var colorScheme
    let presentation: NavigationActivityPresentation

    var body: some View {
        if presentation.hasCurrentGuidance {
            ProgressView(value: presentation.progress)
                .tint(NavigationActivityStyle.route(colorScheme))
                .accessibilityLabel("Postęp podróży")
                .accessibilityValue(presentation.progress.formatted(.percent.precision(.fractionLength(0))
                    .locale(NavigationActivityPresentation.locale)))
        }
    }
}

private struct NavigationActivityRouteDiagram: View {
    @Environment(\.colorScheme) private var colorScheme
    let sketch: NavigationActivityRouteSketch

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.primary.opacity(0.08))
                path(in: size).stroke(.background.opacity(0.7), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                path(in: size).stroke(NavigationActivityStyle.route(colorScheme), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                if let maneuver = sketch.maneuver {
                    Circle().fill(NavigationActivityStyle.accent).frame(width: 11, height: 11)
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                        .position(point(maneuver, in: size))
                }
                Image(systemName: "location.north.fill")
                    .font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    .padding(6).background(NavigationActivityStyle.location, in: Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .position(point(sketch.puck, in: size))
            }.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .accessibilityLabel("Schemat trasy, bieżąca pozycja i najbliższy manewr")
    }

    private func point(_ point: NavigationActivityRouteSketch.Point, in size: CGSize) -> CGPoint {
        CGPoint(x: Double(point.x) / 1_000 * size.width, y: Double(point.y) / 1_000 * size.height)
    }

    private func path(in size: CGSize) -> Path {
        Path { path in
            guard let first = sketch.points.first else { return }
            path.move(to: point(first, in: size))
            for coordinate in sketch.points.dropFirst() { path.addLine(to: point(coordinate, in: size)) }
        }
    }
}
