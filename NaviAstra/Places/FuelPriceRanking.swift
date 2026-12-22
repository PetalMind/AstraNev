import Foundation

/// Compares community prices of one fuel across the stations on the list.
nonisolated struct FuelPriceRanking: Sendable {
    let fuel: StationFuel
    let cheapest: Set<String>
    private let current: [String: Decimal]
    private let older: [String: Decimal]

    init(fuel: StationFuel, quotes: [String: StationFuelPrices]) {
        self.fuel = fuel
        var current: [String: Decimal] = [:], older: [String: Decimal] = [:]
        for (id, quote) in quotes where !quote.isClosed {
            guard let price = quote.price(for: fuel) else { continue }
            if price.isRecent { current[id] = price.amount } else { older[id] = price.amount }
        }
        // A typing mistake must not win the comparison, e.g. 0,59 instead of 5,99.
        let sorted = current.values.sorted()
        if sorted.count >= 3 {
            let median = sorted[sorted.count / 2]
            for (id, amount) in current where amount < median * Decimal(string: "0.7")! {
                current[id] = nil
                older[id] = amount
            }
        }
        self.current = current
        self.older = older
        // One priced station has nothing to be compared with.
        let lowest = current.count > 1 ? current.values.min() : nil
        cheapest = Set(current.filter { $0.value == lowest }.keys)
    }

    /// Recent prices first, then older ones, then stations without a price. Ties keep the list order.
    func sorted<Item>(_ items: [Item], id: (Item) -> String) -> [Item] {
        let groups: [[String: Decimal]] = [current, older]
        var result: [Item] = []
        for prices in groups {
            let priced: [(offset: Int, element: Item)] = items.enumerated().filter { prices[id($0.element)] != nil }
            let ordered = priced.sorted { left, right in
                let leftPrice: Decimal = prices[id(left.element)] ?? 0
                let rightPrice: Decimal = prices[id(right.element)] ?? 0
                return leftPrice == rightPrice ? left.offset < right.offset : leftPrice < rightPrice
            }
            result += ordered.map(\.element)
        }
        return result + items.filter { current[id($0)] == nil && older[id($0)] == nil }
    }
}

/// The price of one fuel as shown in a list row.
nonisolated struct FuelPriceLine: Equatable, Sendable {
    let text: String
    let age: String?
    let isRecent: Bool
    let isCheapest: Bool

    init(quote: StationFuelPrices?, fuel: StationFuel, isCheapest: Bool, at now: Date = Date()) {
        guard let quote, !quote.isClosed, let price = quote.price(for: fuel) else {
            text = quote?.isClosed == true ? "Stacja oznaczona jako zamknięta" : "Brak ceny \(fuel.title)"
            age = nil
            isRecent = false
            self.isCheapest = false
            return
        }
        let amount = price.amount.formatted(.number.locale(Locale(identifier: "pl_PL")).precision(.fractionLength(2)))
        text = "\(fuel.title) · \(amount) zł/l"
        age = Self.age(of: price.reportedAt, at: now)
        isRecent = price.isRecent
        self.isCheapest = isCheapest
    }

    static func age(of date: Date?, at now: Date) -> String {
        guard let date, date <= now else { return "Cena bez daty" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return "Cena z dzisiaj"
        case 1: return "Cena z wczoraj"
        default: return "Cena sprzed \(days) dni"
        }
    }
}
