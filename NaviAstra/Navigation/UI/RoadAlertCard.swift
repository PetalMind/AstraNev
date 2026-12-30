import SwiftUI

/// Nadchodzące ostrzeżenie: znak, odległość i krótka nazwa, w tej samej kolejności co karta manewru.
/// Nic tu nie trzeba rozwijać, a pasek na dole wypełnia się w miarę zbliżania.
struct RoadAlertCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let alert: RoadSafetyAlert
    let distanceText: String
    let distance: Double

    /// Odległość z chwili pojawienia się karty. Zasięg ostrzeżenia zależy od prędkości i cofałby pasek.
    @State private var firstDistance: Double?

    private var tint: Color { alert.type.isEnforcement ? .astraDanger : .astraWarning }

    private var progress: Double {
        guard let firstDistance, firstDistance > 0 else { return 0 }
        return min(1, max(0, 1 - distance / firstDistance))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 13) {
                symbol
                VStack(alignment: .leading, spacing: 1) {
                    Text(distanceText)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(alert.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(Color.naviTextPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

                if alert.type.isEnforcement, let limit = alert.speedLimitKph {
                    RoadSignView(symbol: .speedLimit(limit), size: 38)
                }
            }
            Capsule()
                .fill(Color.primary.opacity(0.12))
                .frame(height: 4)
                .overlay(alignment: .leading) {
                    Capsule().fill(tint).scaleEffect(x: progress, anchor: .leading)
                }
                .clipShape(Capsule())
                .animation(reduceMotion ? nil : .linear(duration: 0.9), value: progress)
        }
        .padding(12)
        .onAppear { if firstDistance == nil { firstDistance = distance } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([distanceText, alert.title, limitText].compactMap { $0 }.joined(separator: ", "))
    }

    private var limitText: String? {
        guard alert.type.isEnforcement, let limit = alert.speedLimitKph else { return nil }
        return "limit \(limit) kilometrów na godzinę"
    }

    @ViewBuilder
    private var symbol: some View {
        // Znaki zachowują wygląd z drogi; pozostałe ostrzeżenia korzystają z soczewek interfejsu.
        let sign = alert.type.isTrafficSign || alert.type == .railwayCrossing ? RoadSignSymbol(alert) : nil
        if let sign, !sign.isUnknown {
            RoadSignView(symbol: sign, size: 44).frame(width: 48, height: 48)
        } else {
            AstraIconTile(symbol: alert.type.symbolName, tint: tint, size: 46, filled: true)
        }
    }
}

/// Wypadek lub zamknięcie na trasie, w układzie karty ostrzeżenia.
struct RouteHazardCard: View {
    let incident: TrafficIncident
    let distanceText: String

    private var category: TrafficIncidentCategory { incident.isRoadClosure ? .roadClosed : .accident }

    private var title: String {
        guard let delay = incident.routingDelaySeconds, delay >= 60 else { return category.mapLabel }
        return category.mapLabel + " · +\(TravelDurationFormatter.string(minutes: Int((Double(delay) / 60).rounded())))"
    }

    var body: some View {
        HStack(spacing: 13) {
            AstraIconTile(symbol: category.mapSymbolName, tint: .astraDanger, size: 42, filled: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(distanceText)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(Color.naviTextPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), za \(distanceText)")
    }
}
