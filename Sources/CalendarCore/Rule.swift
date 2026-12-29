import Foundation

/// How an event repeats, as an iCalendar `RRULE`.
public struct Rule: Hashable, Sendable {
    public enum Frequency: String, Sendable, CaseIterable { case daily = "DAILY", weekly = "WEEKLY", monthly = "MONTHLY", yearly = "YEARLY" }

    public enum End: Hashable, Sendable {
        case never
        /// How often it is in all, with the first time.
        case after(Int)
        /// The last day it can be on, in the event's own time zone.
        case on(Day)
        /// The last moment it can start at. Files have this one.
        case at(Date)
    }

    /// A weekday, or with a number the first, second or last one of the month
    /// or year.
    public struct DayRule: Hashable, Sendable {
        public var weekday: Weekday
        public var number: Int?
        public init(_ weekday: Weekday, _ number: Int? = nil) { (self.weekday, self.number) = (weekday, number) }
    }

    public var frequency: Frequency
    public var interval = 1
    public var end = End.never
    public var weekdays: [DayRule] = []
    /// Counted from the end when negative.
    public var monthDays: [Int] = []
    public var yearDays: [Int] = []
    public var weeks: [Int] = []
    public var months: [Int] = []
    public var positions: [Int] = []
    public var weekStart = Weekday.monday

    public init(_ frequency: Frequency, every interval: Int = 1, on weekdays: [Weekday] = [], end: End = .never) {
        (self.frequency, self.interval, self.end) = (frequency, max(1, interval), end)
        self.weekdays = weekdays.map { DayRule($0) }
    }

    /// Reads an `RRULE`. `nil` for one that this app can't follow, such as one
    /// that repeats every hour.
    public init?(_ text: String) {
        var values: [String: String] = [:]
        for part in text.uppercased().split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { return nil }
            values[String(pair[0])] = String(pair[1])
        }
        guard let frequency = values.removeValue(forKey: "FREQ").flatMap(Frequency.init) else { return nil }
        self.frequency = frequency
        func numbers(_ key: String, _ range: ClosedRange<Int>, negative: Bool = true) -> [Int]? {
            guard let text = values.removeValue(forKey: key) else { return [] }
            let numbers = text.split(separator: ",", omittingEmptySubsequences: false).map { Int($0) }
            guard numbers.allSatisfy({ $0.map { range.contains(negative ? abs($0) : $0) } ?? false }) else { return nil }
            return numbers.compactMap(\.self)
        }
        if let text = values.removeValue(forKey: "INTERVAL") {
            guard let number = Int(text), (1...10_000).contains(number) else { return nil }
            interval = number
        }
        let count = values.removeValue(forKey: "COUNT"), until = values.removeValue(forKey: "UNTIL")
        if let count {
            guard let number = Int(count), number > 0 else { return nil }
            end = .after(number)
        } else if let until {
            switch Stamp(until) {
            case let .day(day): end = .on(day)
            case let .local(time): end = .on(time.day)
            case let .utc(date): end = .at(date)
            case nil: return nil
            }
        }
        if let text = values.removeValue(forKey: "WKST") {
            guard let day = Weekday(code: text) else { return nil }
            weekStart = day
        }
        if let text = values.removeValue(forKey: "BYDAY") {
            for part in text.split(separator: ",") {
                guard let weekday = Weekday(code: String(part.suffix(2))) else { return nil }
                let digits = part.dropLast(2)
                if digits.isEmpty { weekdays.append(DayRule(weekday)) } else {
                    guard let number = Int(digits), number != 0, abs(number) <= 53, frequency == .monthly || frequency == .yearly else { return nil }
                    weekdays.append(DayRule(weekday, number))
                }
            }
        }
        guard let monthDays = numbers("BYMONTHDAY", 1...31), let yearDays = numbers("BYYEARDAY", 1...366), let weeks = numbers("BYWEEKNO", 1...53),
              let months = numbers("BYMONTH", 1...12, negative: false), let positions = numbers("BYSETPOS", 1...366) else { return nil }
        (self.monthDays, self.yearDays, self.weeks, self.months, self.positions) = (monthDays, yearDays, weeks, months, positions)
        // BYHOUR and the like, or something newer.
        guard values.keys.allSatisfy({ $0.hasPrefix("X-") }) else { return nil }
        guard weeks.isEmpty || frequency == .yearly, yearDays.isEmpty || frequency == .yearly else { return nil }
        guard monthDays.isEmpty || frequency != .weekly else { return nil }
    }

    /// The `RRULE`. `utc` turns a last day into a moment, which a file needs for
    /// an event that has a time.
    public func text(until utc: ((Day) -> String)? = nil) -> String {
        var parts = ["FREQ=" + frequency.rawValue]
        if interval > 1 { parts.append("INTERVAL=\(interval)") }
        switch end {
        case .never: break
        case let .after(count): parts.append("COUNT=\(count)")
        case let .on(day): parts.append("UNTIL=" + (utc?(day) ?? Stamp.text(day)))
        case let .at(date): parts.append("UNTIL=" + Stamp.text(date))
        }
        func add(_ key: String, _ values: [Int]) { if !values.isEmpty { parts.append(key + "=" + values.map(String.init).joined(separator: ",")) } }
        add("BYMONTH", months)
        add("BYWEEKNO", weeks)
        add("BYYEARDAY", yearDays)
        add("BYMONTHDAY", monthDays)
        if !weekdays.isEmpty { parts.append("BYDAY=" + weekdays.map { ($0.number.map(String.init) ?? "") + $0.weekday.code }.joined(separator: ",")) }
        add("BYSETPOS", positions)
        if weekStart != .monday { parts.append("WKST=" + weekStart.code) }
        return parts.joined(separator: ";")
    }

    // MARK: Which days

    /// The days that an event which starts on `start` is on, in order, from
    /// `from` until `through`. The start always counts, also when the rule
    /// doesn't name it.
    ///
    /// `isInTime` says whether an occurrence on a day starts no later than a
    /// moment, for an end that is one.
    public func days(from start: Day, in range: ClosedRange<Day>, isInTime: (Day, Date) -> Bool = { _, _ in true }) -> [Day] {
        var result: [Day] = []
        guard range.upperBound >= start else { return [] }
        var limit = range.upperBound, left = Int.max, moment: Date?
        switch end {
        case .never: break
        case let .after(count): left = count
        case let .on(day): limit = min(limit, day)
        case let .at(date): moment = date
        }
        /// Returns whether to go on.
        func take(_ day: Day) -> Bool {
            guard left > 0 else { return false }
            if let moment, !isInTime(day, moment) { return false }
            left -= 1
            if day >= range.lowerBound, day <= range.upperBound { result.append(day) }
            return true
        }
        guard take(start) else { return [] }
        // Without a count, nothing before the range matters.
        var step = 0
        if left == Int.max - 1, range.lowerBound > start { step = max(0, periods(from: start, to: range.lowerBound) / interval - 1) }
        while true {
            let (first, days) = period(step * interval, from: start)
            guard first <= limit, first.number < 2_932_896 else { return result } // the year 9999
            for day in days where day > start {
                guard day <= limit, take(day) else { return result }
            }
            step += 1
        }
    }

    /// How many of the rule's periods lie between two days.
    private func periods(from start: Day, to day: Day) -> Int {
        switch frequency {
        case .daily: day - start
        case .weekly: (day.startOfWeek(weekStart) - start.startOfWeek(weekStart)) / 7
        case .monthly: (day.year - start.year) * 12 + day.month - start.month
        case .yearly: day.year - start.year
        }
    }

    /// The days of one period, and the first day it could have.
    private func period(_ offset: Int, from start: Day) -> (first: Day, days: [Day]) {
        switch frequency {
        case .daily:
            let day = start + offset
            return (day, fits(day) ? pick([day]) : [])
        case .weekly:
            let first = start.startOfWeek(weekStart) + offset * 7
            let named = weekdays.isEmpty ? [start.weekday] : weekdays.map(\.weekday)
            return (first, pick((0..<7).map { first + $0 }.filter { named.contains($0.weekday) && (months.isEmpty || months.contains($0.month)) }))
        case .monthly:
            let first = start.firstOfMonth.adding(months: offset), (year, month, _) = first.parts
            guard months.isEmpty || months.contains(month) else { return (first, []) }
            return (first, pick(days(ofMonth: month, year, default: start.day)))
        case .yearly:
            let year = start.year + offset
            guard let first = Day(year, 1, 1) else { return (Day(number: .max / 2), []) }
            // The first ISO week can begin in the year before.
            return (weeks.isEmpty ? first : first - 6, pick(days(ofYear: year, from: start)))
        }
    }

    private func fits(_ day: Day) -> Bool {
        let (year, month, number) = day.parts
        return (months.isEmpty || months.contains(month)) && (weekdays.isEmpty || weekdays.contains { $0.weekday == day.weekday })
            && (monthDays.isEmpty || monthDays.contains { ($0 > 0 ? $0 : Day.length(ofMonth: month, year) + $0 + 1) == number })
    }

    private func days(ofMonth month: Int, _ year: Int, default number: Int) -> [Day] {
        guard let first = Day(year, month, 1) else { return [] }
        let length = Day.length(ofMonth: month, year)
        if monthDays.isEmpty, weekdays.isEmpty { return number <= length ? [first + (number - 1)] : [] }
        return (0..<length).map { first + $0 }.filter { day in
            (monthDays.isEmpty || monthDays.contains { ($0 > 0 ? $0 : length + $0 + 1) == day - first + 1 }) && (weekdays.isEmpty || isNamed(day, first: first, length: length))
        }
    }

    /// Whether the weekday counts, with its number in the month or year that
    /// starts with `first`.
    private func isNamed(_ day: Day, first: Day, length: Int) -> Bool {
        weekdays.contains {
            guard $0.weekday == day.weekday else { return false }
            guard let number = $0.number else { return true }
            let place = day - first
            return number > 0 ? place / 7 + 1 == number : (length - 1 - place) / 7 + 1 == -number
        }
    }

    private func days(ofYear year: Int, from start: Day) -> [Day] {
        guard let first = Day(year, 1, 1) else { return [] }
        let length = Day.length(ofMonth: 2, year) == 29 ? 366 : 365
        if weeks.isEmpty, yearDays.isEmpty, monthDays.isEmpty, weekdays.isEmpty {
            return (months.isEmpty ? [start.month] : months).sorted().compactMap { Day(year, $0, start.day) }
        }
        if weeks.isEmpty, yearDays.isEmpty, !months.isEmpty || !monthDays.isEmpty {
            // As the months of it do.
            let named = months.isEmpty ? Array(1...12) : Set(months).sorted()
            return named.flatMap { self.days(ofMonth: $0, year, default: start.day) }
        }
        var days = (0..<length).map { first + $0 }
        if !weeks.isEmpty {
            let named = Set(weeks), weekOne = firstWeek(of: year), count = (firstWeek(of: year + 1) - weekOne) / 7
            let numbers = Set(named.map { $0 > 0 ? $0 : count + $0 + 1 }).filter { $0 >= 1 && $0 <= count }.sorted()
            days = numbers.flatMap { week -> [Day] in (0..<7).map { weekOne + ((week - 1) * 7 + $0) } }
            if weekdays.isEmpty, yearDays.isEmpty, monthDays.isEmpty { days = days.filter { $0.weekday == start.weekday } }
            days = days.filter { day in weekdays.isEmpty || weekdays.contains { $0.weekday == day.weekday } }
        } else if !weekdays.isEmpty { days = days.filter { isNamed($0, first: first, length: length) } }
        return days.filter { day in
            let (dayYear, month, number) = day.parts, place = day - first + 1, monthLength = Day.length(ofMonth: month, dayYear)
            guard months.isEmpty || months.contains(month) else { return false }
            guard yearDays.isEmpty || yearDays.contains(place) || yearDays.contains(place - length - 1) else { return false }
            return monthDays.isEmpty || monthDays.contains(number) || monthDays.contains(number - monthLength - 1)
        }
    }

    /// Where the week starts that has the year's first four days.
    private func firstWeek(of year: Int) -> Day {
        guard let day = Day(year, 1, 4) else { return Day(number: .max / 2) }
        return day.startOfWeek(weekStart)
    }

    private func pick(_ days: [Day]) -> [Day] {
        guard !positions.isEmpty else { return days }
        let places = Set(positions.map { $0 > 0 ? $0 - 1 : days.count + $0 })
        return days.indices.filter(places.contains).map { days[$0] }
    }
}

extension Rule: Codable {
    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let rule = Rule(text) else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a rule")) }
        self = rule
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text())
    }
}

/// A day or a time as an iCalendar file writes it.
public enum Stamp: Hashable, Sendable {
    case day(Day), local(LocalTime), utc(Date)

    /// Reads `20270302`, `20270302T190000` and `20270302T190000Z`.
    public init?(_ text: some StringProtocol) {
        var digits = text.uppercased()
        let isUTC = digits.hasSuffix("Z")
        if isUTC { digits.removeLast() }
        let halves = digits.split(separator: "T", omittingEmptySubsequences: false)
        func number(_ text: Substring, _ from: Int, _ count: Int) -> Int? {
            let part = text.dropFirst(from).prefix(count)
            return part.utf8.allSatisfy { (48...57).contains($0) } ? Int(part) : nil
        }
        guard (1...2).contains(halves.count), halves[0].count == 8, let year = number(halves[0], 0, 4), let month = number(halves[0], 4, 2), let date = number(halves[0], 6, 2),
              let day = Day(year, month, date) else { return nil }
        guard halves.count == 2 else {
            if isUTC { return nil }
            self = .day(day)
            return
        }
        // 60 is a leap second.
        guard halves[1].count == 6, let hour = number(halves[1], 0, 2), let minute = number(halves[1], 2, 2), let second = number(halves[1], 4, 2), hour < 24, minute < 60, second <= 60 else { return nil }
        let time = LocalTime(day: day, second: hour * 3600 + minute * 60 + min(second, 59))
        self = isUTC ? .utc(time.date(in: .gmt)) : .local(time)
    }

    public static func text(_ day: Day) -> String { day.description.replacing("-", with: "") }
    public static func text(_ time: LocalTime) -> String {
        text(time.day) + "T" + Day.padded(time.hour, 2) + Day.padded(time.minute, 2) + Day.padded(time.second % 60, 2)
    }
    public static func text(_ date: Date) -> String { text(LocalTime(date, in: .gmt)) + "Z" }
}
