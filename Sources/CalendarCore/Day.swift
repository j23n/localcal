import Foundation

/// A day of the calendar, without a time or a time zone.
public struct Day: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    /// Days since January 1, 1970.
    public let number: Int

    public init(number: Int) { self.number = number }

    /// `nil` for a day that doesn't exist, such as February 30.
    public init?(_ year: Int, _ month: Int, _ day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month), day >= 1, day <= Self.length(ofMonth: month, year) else { return nil }
        number = Self.number(year, month, day)
    }

    /// Reads `2027-03-02`.
    public init?(_ text: some StringProtocol) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2, parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        self.init(year, month, day)
    }

    /// The day that a moment is on in a time zone.
    public init(_ date: Date, in zone: TimeZone) {
        let seconds = date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))
        number = Int((seconds / 86400).rounded(.down))
    }

    // Howard Hinnant's algorithms, for the Gregorian calendar.
    private static func number(_ year: Int, _ month: Int, _ day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400, yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
    }

    public var parts: (year: Int, month: Int, day: Int) {
        let z = number + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100), shifted = (5 * dayOfYear + 2) / 153
        let month = shifted < 10 ? shifted + 3 : shifted - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, dayOfYear - (153 * shifted + 2) / 5 + 1)
    }

    public var year: Int { parts.year }
    public var month: Int { parts.month }
    public var day: Int { parts.day }
    public var weekday: Weekday { Weekday(rawValue: ((number + 3) % 7 + 7) % 7) ?? .monday }

    public static func length(ofMonth month: Int, _ year: Int) -> Int {
        switch month {
        case 2: year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    public static func + (day: Day, count: Int) -> Day { Day(number: day.number + count) }
    public static func - (day: Day, count: Int) -> Day { Day(number: day.number - count) }
    public static func - (a: Day, b: Day) -> Int { a.number - b.number }
    public static func < (a: Day, b: Day) -> Bool { a.number < b.number }

    /// The same day some months later, or the month's last one.
    public func adding(months: Int) -> Day {
        let (year, month, day) = parts, index = year * 12 + month - 1 + months
        let newYear = Int((Double(index) / 12).rounded(.down)), newMonth = index - newYear * 12 + 1
        return Day(number: Self.number(newYear, newMonth, min(day, Self.length(ofMonth: newMonth, newYear))))
    }

    public var firstOfMonth: Day { self - (day - 1) }

    /// The first day of the week that this day is in.
    public func startOfWeek(_ first: Weekday) -> Day { self - (weekday.rawValue - first.rawValue + 7) % 7 }

    public var description: String {
        let (year, month, day) = parts
        return Self.padded(year, 4) + "-" + Self.padded(month, 2) + "-" + Self.padded(day, 2)
    }

    static func padded(_ number: Int, _ length: Int) -> String {
        let digits = String(number)
        return String(repeating: "0", count: max(0, length - digits.count)) + digits
    }

    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let day = Day(text) else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a day")) }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

extension Day: Strideable {
    public func distance(to other: Day) -> Int { other - self }
    public func advanced(by count: Int) -> Day { self + count }
}

public enum Weekday: Int, Sendable, Codable, CaseIterable, Comparable {
    case monday, tuesday, wednesday, thursday, friday, saturday, sunday

    static let codes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
    /// As in an iCalendar file.
    public var code: String { Self.codes[rawValue] }
    public init?(code: String) {
        guard let index = Self.codes.firstIndex(of: code.uppercased()) else { return nil }
        self.init(rawValue: index)
    }

    /// From Foundation's number, where Sunday is 1.
    public init(foundation number: Int) { self = Weekday(rawValue: (number + 5) % 7) ?? .monday }
    /// Its place in Foundation's lists of names, where Sunday is first.
    public var foundationIndex: Int { (rawValue + 1) % 7 }

    public static func < (a: Weekday, b: Weekday) -> Bool { a.rawValue < b.rawValue }
}

/// A day and a time on the clock, in no time zone.
public struct LocalTime: Hashable, Comparable, Sendable, CustomStringConvertible {
    public var day: Day
    /// Seconds since midnight, by the clock.
    public var second: Int

    public init(day: Day, second: Int) {
        let extra = Int((Double(second) / 86400).rounded(.down))
        (self.day, self.second) = (day + extra, second - extra * 86400)
    }

    public init(day: Day, hour: Int, minute: Int = 0) { self.init(day: day, second: hour * 3600 + minute * 60) }

    /// Reads `2027-03-02T19:00` and `2027-03-02T19:00:30`.
    public init?(_ text: some StringProtocol) {
        let halves = text.split(separator: "T", omittingEmptySubsequences: false)
        guard halves.count == 2, let day = Day(halves[0]) else { return nil }
        let parts = halves[1].split(separator: ":", omittingEmptySubsequences: false).map { $0.count == 2 ? Int($0) : nil }
        guard parts.count == 2 || parts.count == 3, let hour = parts[0], let minute = parts[1], let second = parts.count == 3 ? parts[2] : 0,
              (0..<24).contains(hour), (0..<60).contains(minute), (0..<60).contains(second) else { return nil }
        self.init(day: day, second: hour * 3600 + minute * 60 + second)
    }

    public init(_ date: Date, in zone: TimeZone) {
        let seconds = Int(date.timeIntervalSince1970.rounded(.down)) + zone.secondsFromGMT(for: date)
        self.init(day: Day(number: 0), second: seconds)
    }

    public var hour: Int { second / 3600 }
    public var minute: Int { second / 60 % 60 }

    /// When the clock shows this in a time zone. A time that the clock skips in
    /// spring counts from before the change, so 2:30 becomes 3:30. One that it
    /// shows twice in autumn is the first. RFC 5545 asks for both.
    public func date(in zone: TimeZone) -> Date {
        let naive = Double(day.number) * 86400 + Double(second)
        // The offset before any change that is near.
        let before = zone.secondsFromGMT(for: Date(timeIntervalSince1970: naive - 86400))
        let first = Date(timeIntervalSince1970: naive - Double(before))
        if zone.secondsFromGMT(for: first) == before { return first }
        let after = zone.secondsFromGMT(for: Date(timeIntervalSince1970: naive + 86400))
        let second = Date(timeIntervalSince1970: naive - Double(after))
        return zone.secondsFromGMT(for: second) == after ? second : first
    }

    public static func < (a: LocalTime, b: LocalTime) -> Bool { (a.day, a.second) < (b.day, b.second) }
    public static func + (time: LocalTime, seconds: Int) -> LocalTime { LocalTime(day: time.day, second: time.second + seconds) }

    public var description: String {
        let text = "\(day)T\(Day.padded(hour, 2)):\(Day.padded(minute, 2))"
        return second % 60 == 0 ? text : text + ":" + Day.padded(second % 60, 2)
    }
}
