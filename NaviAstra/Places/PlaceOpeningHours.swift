import Foundation

struct PlaceOpeningHours {
    let rawValue: String
    let coordinate: Coordinate?
    let countryCode: String?
    let timeZoneIdentifier: String?

    init(rawValue: String, coordinate: Coordinate? = nil,
         countryCode: String? = nil, timeZoneIdentifier: String? = nil) {
        self.rawValue = rawValue
        self.coordinate = coordinate
        self.countryCode = countryCode
        self.timeZoneIdentifier = timeZoneIdentifier
    }

    func presentation(at date: Date = Date(), calendar: Calendar = .current) async -> OpeningHoursPresentation {
        if coordinate != nil, timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) == nil {
            return .unavailable(.timeZoneUnavailable)
        }
        let localCalendar = targetCalendar(from: calendar)
        var weekCalendar = localCalendar
        weekCalendar.firstWeekday = 2
        weekCalendar.minimumDaysInFirstWeek = 4
        guard let weekStart = weekCalendar.dateInterval(of: .weekOfYear, for: date)?.start else {
            return .unavailable(.invalidDate)
        }
        var dayRanges: [[Double]] = []
        for offset in 0..<7 {
            guard let start = weekCalendar.date(byAdding: .day, value: offset, to: weekStart),
                  let end = weekCalendar.date(byAdding: .day, value: offset + 1, to: weekStart) else {
                return .unavailable(.invalidDate)
            }
            dayRanges.append([start.timeIntervalSince1970 * 1_000,
                              end.timeIntervalSince1970 * 1_000])
        }

        let result: OpeningHoursEvaluation
        do {
            result = try await OpeningHoursEngine.shared.evaluate(
                rawValue: rawValue,
                nowMilliseconds: date.timeIntervalSince1970 * 1_000,
                weekRanges: dayRanges,
                coordinate: coordinate,
                countryCode: countryCode,
                systemTimeZoneIdentifier: localCalendar.timeZone.identifier)
        } catch let failure as OpeningHoursFailure {
            return .unavailable(failure)
        } catch {
            return .unavailable(.invalidExpression)
        }

        let change = Self.nextChange(for: result, at: date, calendar: localCalendar)
        return OpeningHoursPresentation(
            isAvailable: true,
            isOpen: result.unknown ? nil : result.open,
            statusText: rawValue.trimmingCharacters(in: .whitespacesAndNewlines) == "24/7"
                ? "Otwarte całą dobę" : Self.statusText(for: result, change: change?.text),
            weeklyRows: Self.weeklyRows(from: result, calendar: localCalendar),
            failure: nil,
            nextChange: change?.date,
            nextChangeText: change?.text)
    }

    private func targetCalendar(from fallback: Calendar) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "pl_PL")
        calendar.timeZone = timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? fallback.timeZone
        return calendar
    }

    private static func weeklyRows(from result: OpeningHoursEvaluation, calendar: Calendar) -> [OpeningHoursDayRow] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "pl_PL")
        formatter.calendar = calendar
        let symbols = formatter.shortWeekdaySymbols!
        let labels = Array(symbols.dropFirst()) + [symbols[0]]
        return labels.enumerated().map { index, label in
            let intervals = index < result.days.count ? result.days[index] : []
            guard !intervals.isEmpty else { return OpeningHoursDayRow(day: label, hours: "Zamknięte") }
            let values = intervals.map { interval -> String in
                let start = intervalTimeString(interval.start, calendar: calendar,
                                               clippedStart: interval.clippedStart)
                let end = intervalTimeString(interval.end, calendar: calendar,
                                             clippedEnd: interval.clippedEnd)
                let value = "\(start)–\(end)"
                return interval.unknown ? "Niepewne · \(value)" : value
            }
            return OpeningHoursDayRow(day: label, hours: values.joined(separator: ", "))
        }
    }

    private static func statusText(for result: OpeningHoursEvaluation, change: String?) -> String? {
        guard !result.unknown else { return nil }
        guard let change else { return result.open ? "Otwarte teraz" : "Zamknięte teraz" }
        return (result.open ? "Otwarte · zamyka " : "Zamknięte · otwiera ") + change
    }

    private static func nextChange(for result: OpeningHoursEvaluation, at date: Date,
                                   calendar: Calendar) -> (date: Date, text: String)? {
        guard !result.unknown, let change = result.nextChange, !result.nextUnknown,
              result.nextOpen == !result.open else { return nil }
        if calendar.isDate(change, inSameDayAs: date) {
            return (change, "o " + clockTimeString(change, calendar: calendar))
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "pl_PL")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEE, HH:mm"
        return (change, formatter.string(from: change))
    }

    private static func intervalTimeString(_ date: Date, calendar: Calendar,
                                           clippedStart: Bool = false, clippedEnd: Bool = false) -> String {
        if clippedStart { return "00:00" }
        if clippedEnd { return "24:00" }
        return clockTimeString(date, calendar: calendar)
    }

    private static func clockTimeString(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = calendar.locale ?? Locale(identifier: "pl_PL")
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
