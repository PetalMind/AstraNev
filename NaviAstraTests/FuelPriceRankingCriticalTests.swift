import Foundation
import Testing
@testable import NaviAstra

struct FuelPriceRankingCriticalTests {
    private func quote(_ id: String, _ amount: String, daysOld: Double = 0, closed: Bool = false) -> StationFuelPrices {
        StationFuelPrices(stationID: id, prices: [StationFuelPrice(
            fuel: .diesel, amount: Decimal(string: amount)!,
            reportedAt: Date().addingTimeInterval(-daysOld * 86_400 - 60))], isClosed: closed)
    }

    @Test func onlyCurrentPlausiblePricesOfOpenStationsWin() {
        let ranking = FuelPriceRanking(fuel: .diesel, quotes: [
            "a": quote("a", "6.29"), "b": quote("b", "6.09"), "c": quote("c", "6.39"),
            "pomyłka": quote("p", "0.61"), "stara": quote("s", "5.49", daysOld: 9),
            "zamknięta": quote("z", "5.99", closed: true)])
        #expect(ranking.cheapest == ["b"])
        #expect(ranking.sorted(["bez ceny", "stara", "zamknięta", "a", "c", "pomyłka", "b"], id: { $0 })
                == ["b", "a", "c", "pomyłka", "stara", "bez ceny", "zamknięta"])
        #expect(FuelPriceRanking(fuel: .lpg, quotes: ["a": quote("a", "6.29")]).cheapest.isEmpty)
        #expect(FuelPriceRanking(fuel: .diesel, quotes: ["a": quote("a", "6.29")]).cheapest.isEmpty)
    }

    @Test func batchResponseKeepsPricesWithTheirStations() throws {
        let data = Data("""
        [{"doc_id":"2","data":{"on":"6,19","ud_on":"2026-12-20T10:00:00Z"}},
         {"doc_id":"1","data":{"on":6.49,"closed":true}}]
        """.utf8)
        let result = try PaliwoMapaFuelPriceProvider.parsePrices(data, stationIDs: ["1", "2", "3"])
        #expect(result["2"]?.price(for: .diesel)?.amount == Decimal(string: "6.19"))
        #expect(result["1"]?.isClosed == true)
        #expect(result["3"] == nil)
        #expect(throws: (any Error).self) {
            try PaliwoMapaFuelPriceProvider.parsePrices(data, stationIDs: ["1"])
        }
    }
}
