import Foundation

/// When an event is: its start, its length and its time zone. They are one
/// value, because two devices that change one of them each would otherwise
/// make up a time that nobody chose.
public enum When: Hashable, Sendable, CustomStringConvertible {
    /// `length` is in seconds that pass, not by the clock. Without a zone, it is
    /// at that time wherever the person is.
    case time(start: LocalTime, length: Int, zone: String?)
    /// `days` is at least 1.
    case allDay(start: Day, days: Int)

    /// A day has no longer ones than this, so that a broken file can't fill the
    /// calendar.
    public static let longest = 3660

    public static func time(_ start: Date, _ end: Date, in zone: TimeZone) -> When {
        .time(start: LocalTime(start, in: zone), length: max(0, Int(end.timeIntervalSince(start).rounded())), zone: zone.identifier)
    }

    /// The day it starts on, in its own time zone.
    public var day: Day {
        switch self {
        case let .time(start, _, _): start.day
        case let .allDay(start, _): start
        }
    }

    public var isAllDay: Bool { if case .allDay = self { true } else { false } }

    public var zone: String? { if case let .time(_, _, zone) = self { zone } else { nil } }

    /// The time zone it is in: its own, or the given one when it has none or
    /// this device doesn't know it.
    public func timeZone(or current: TimeZone) -> TimeZone { zone.flatMap(TimeZone.init(identifier:)) ?? current }

    /// The same time on another day.
    public func moved(to day: Day) -> When {
        switch self {
        case let .time(start, length, zone): .time(start: LocalTime(day: day, second: start.second), length: length, zone: zone)
        case let .allDay(_, days): .allDay(start: day, days: days)
        }
    }

    /// From when to when it is. The end isn't part of it. An event for the whole
    /// day is on the same days everywhere, so it starts at the midnight of the
    /// given time zone.
    public func interval(in current: TimeZone) -> DateInterval {
        switch self {
        case let .time(start, length, _): return DateInterval(start: start.date(in: timeZone(or: current)), duration: Double(max(0, length)))
        case let .allDay(start, days):
            let from = LocalTime(day: start, second: 0).date(in: current), to = LocalTime(day: start + max(1, days), second: 0).date(in: current)
            return DateInterval(start: from, end: max(from, to))
        }
    }

    /// The days it is on, as seen from a time zone. Something that ends at
    /// midnight isn't on the next day.
    public func days(in current: TimeZone) -> ClosedRange<Day> {
        switch self {
        case let .allDay(start, days): return start...(start + (max(1, days) - 1))
        case .time:
            let interval = interval(in: current), first = Day(interval.start, in: current)
            guard interval.duration > 0 else { return first...first }
            return first...max(first, Day(interval.end.addingTimeInterval(-1), in: current))
        }
    }

    // MARK: As text

    /// `2027-03-02T19:00/PT2H/Europe/Berlin`, `2027-03-02T19:00/PT2H` without a
    /// zone, or `2027-03-02/P1D`.
    public var description: String {
        switch self {
        case let .time(start, length, zone): "\(start)/\(Duration.text(length))" + (zone.map { "/" + $0 } ?? "")
        case let .allDay(start, days): "\(start)/P\(days)D"
        }
    }

    public init?(_ text: String) {
        let parts = text.split(separator: "/", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2, let length = Duration.seconds(String(parts[1])), length >= 0, length <= Self.longest * 86400 else { return nil }
        if let start = LocalTime(parts[0]) {
            guard parts.count == 2 || !parts[2].isEmpty else { return nil }
            self = .time(start: start, length: length, zone: parts.count == 3 ? String(parts[2]) : nil)
        } else if let day = Day(parts[0]), parts.count == 2, length >= 86400, length % 86400 == 0 {
            self = .allDay(start: day, days: length / 86400)
        } else { return nil }
    }
}

extension When: Codable {
    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let when = When(text) else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a time")) }
        self = when
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// Lengths as iCalendar and ISO 8601 write them, such as `PT1H30M`, `P2D`, `-PT15M`.
public enum Duration {
    public static func seconds(_ text: String) -> Int? {
        var rest = text.uppercased()[...], sign = 1
        if rest.first == "-" { sign = -1; rest.removeFirst() } else if rest.first == "+" { rest.removeFirst() }
        guard rest.first == "P" else { return nil }
        rest.removeFirst()
        var total = 0, isTime = false, digits = "", hasPart = false
        for character in rest {
            if character == "T" { guard !isTime, digits.isEmpty else { return nil }; isTime = true; continue }
            if character.isASCII, character.isNumber { digits.append(character); continue }
            guard digits.count <= 9, let count = Int(digits) else { return nil }
            digits = ""
            switch (character, isTime) {
            case ("W", false): total += count * 604_800
            case ("D", false): total += count * 86400
            case ("H", true): total += count * 3600
            case ("M", true): total += count * 60
            case ("S", true): total += count
            default: return nil
            }
            hasPart = true
        }
        return hasPart && digits.isEmpty ? sign * total : nil
    }

    public static func text(_ seconds: Int) -> String {
        let sign = seconds < 0 ? "-" : "", all = abs(seconds)
        if all > 0, all % 86400 == 0 { return "\(sign)P\(all / 86400)D" }
        let parts = [(all / 3600, "H"), (all / 60 % 60, "M"), (all % 60, "S")].filter { $0.0 > 0 }.map { "\($0.0)\($0.1)" }
        return sign + "PT" + (parts.isEmpty ? "0S" : parts.joined())
    }
}
