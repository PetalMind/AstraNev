import SwiftUI

struct PlaceFuelPricesSection: View {
    let identity: PlaceIdentity
    @State private var quote: StationFuelPrices?
    @State private var isLoading = true
    @State private var failed = false
    @State private var retry = 0

    private var refreshKey: String {
        identity.cacheKey + "/" + (identity.brand ?? "") + "/" + (identity.operatorName ?? "") + "/\(retry)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AstraSectionHeader("Ceny paliw", subtitle: "Złote za litr", symbol: "fuelpump.fill") {
                if !isLoading, !failed, quote != nil {
                    AstraIconButton("Odśwież ceny paliw", symbol: "arrow.clockwise") { retry += 1 }
                }
            }

            if isLoading {
                AstraLoadingRow(title: "Pobieranie cen…")
            } else if failed {
                status("Nie udało się pobrać cen paliw.", symbol: "wifi.exclamationmark")
                AstraActionButton("Spróbuj ponownie", symbol: "arrow.clockwise", kind: .secondary) { retry += 1 }
            } else if let quote, quote.isClosed {
                status("PaliwoMapa oznacza tę stację jako zamkniętą.", symbol: "exclamationmark.triangle")
            } else if let quote, !quote.prices.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                    ForEach(StationFuel.allCases) { fuel in
                        priceTile(fuel, price: quote.prices.first { $0.fuel == fuel })
                    }
                }
                AstraFootnote("Ceny zgłaszane przez społeczność. Potwierdź cenę na stacji.")
            } else {
                status(quote == nil ? "Brak jednoznacznie dopasowanej stacji w PaliwoMapa."
                       : "Brak zgłoszonych cen dla tej stacji.", symbol: "fuelpump.slash")
            }

            Link(destination: quote?.sourceURL ?? URL(string: "https://paliwomapa.pl")!) {
                Label("PaliwoMapa.pl", systemImage: "arrow.up.right.square")
                    .font(.footnote.weight(.semibold))
            }
        }
        .astraCard()
        .task(id: refreshKey) {
            quote = nil
            failed = false
            isLoading = true
            do {
                let fetched = try await PaliwoMapaFuelPriceProvider.shared.prices(for: identity, forceRefresh: retry > 0)
                guard !Task.isCancelled else { return }
                quote = fetched
                isLoading = false
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                isLoading = false
            }
        }
    }

    private func status(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.subheadline)
            .foregroundStyle(Color.naviTextSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func priceTile(_ fuel: StationFuel, price: StationFuelPrice?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(fuel.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.naviTextSecondary)
            Text(price?.amount.formatted(.number.locale(PolishRegionalFormat.locale).precision(.fractionLength(2))) ?? "—")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(price == nil ? Color.naviTextInactive : Color.naviTextPrimary)
            if let price {
                Label(price.reportedAt?.formatted(.dateTime.day().month().year().locale(PolishRegionalFormat.locale)) ?? "Brak daty",
                      systemImage: price.isRecent ? "checkmark.circle.fill" : "clock")
                    .font(.caption)
                    .foregroundStyle(price.isRecent ? Color.astraSuccess : Color.astraWarning)
                    .accessibilityValue(price.isRecent ? "Ostatnie 5 dni" : "Starsza cena")
            } else {
                Text("Brak ceny").font(.caption).foregroundStyle(Color.naviTextSecondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .background(Color.accentColor.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: AstraGlass.Radius.small, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
