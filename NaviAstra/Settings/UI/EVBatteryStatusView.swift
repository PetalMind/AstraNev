import SwiftUI

/// Shared by both iOS settings entry points so battery corrections behave alike.
struct EVBatteryStatusView: View {
    let navigation: NavigationStore
    let enteredPercent: Int
    @State private var confirming = false

    var body: some View {
        if let percent = navigation.state.evEstimatedBatteryPercent,
           let range = navigation.state.evEstimatedRangeKilometers {
            HStack(alignment: .top, spacing: 16) {
                AstraMetric(value: percent.formatted(.number.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale)) + "%",
                            caption: "Szacowany poziom teraz", symbol: "battery.75percent", tint: .astraSuccess)
                AstraMetric(value: range.formatted(.number.precision(.fractionLength(0)).locale(PolishRegionalFormat.locale)) + " km",
                            caption: "Szacowany zasięg teraz", symbol: "road.lanes")
            }
            .padding(.vertical, 6)
            Button("Potwierdź wskazanie auta: \(enteredPercent)%", systemImage: "checkmark.circle") {
                confirming = true
                Task {
                    await navigation.confirmEVBatteryPercent(enteredPercent)
                    confirming = false
                }
            }
            .disabled(confirming)
            AstraFootnote("Szacunek maleje wraz z przebytą drogą. Po ładowaniu wpisz i potwierdź poziom z samochodu; aplikacja nie odczytuje baterii automatycznie.")
        }
    }
}
