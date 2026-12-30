import Foundation

/// Presentation uses Polish conventions; dates retain their actual time zone.
nonisolated enum PolishRegionalFormat {
    static let locale = Locale(identifier: "pl_PL")

    static func dateTime(_ date: Date,
                         dateStyle: Date.FormatStyle.DateStyle = .abbreviated,
                         timeStyle: Date.FormatStyle.TimeStyle = .shortened,
                         timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: dateStyle, time: timeStyle, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    static func time(_ date: Date, timeZone: TimeZone = .current) -> String {
        dateTime(date, dateStyle: .omitted, timeZone: timeZone)
    }

    /// Dzisiaj sama godzina, w innym dniu także data: „14:05” albo „czw., 31.12, 14:05”.
    static func dayTime(_ date: Date, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard !calendar.isDate(date, inSameDayAs: now) else { return time(date, timeZone: timeZone) }
        var style = Date.FormatStyle(locale: locale).weekday(.abbreviated).day().month(.abbreviated)
        style.timeZone = timeZone
        return date.formatted(style) + ", " + time(date, timeZone: timeZone)
    }

    /// Jedna zasada dla mapy, trasy i miejsc: do 100 m co metr, dalej co 10 m, od kilometra „1,2 km”.
    static func distance(_ meters: Double) -> String {
        guard meters.isFinite, meters >= 0 else { return "Odległość niedostępna" }
        let rounded = meters < 100 ? meters.rounded() : (meters / 10).rounded() * 10
        let kilometers = rounded >= 1_000
        let digits = kilometers && meters < 99_950 ? 1 : 0
        return (kilometers ? meters / 1_000 : rounded)
            .formatted(.number.precision(.fractionLength(digits)).locale(locale)) + (kilometers ? " km" : " m")
    }

    static func weekday(_ day: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        guard (1...7).contains(day) else { return "" }
        return calendar.weekdaySymbols[day - 1].capitalized(with: locale)
    }
}
