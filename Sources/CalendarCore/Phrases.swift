import Foundation

/// Days, times and lengths in words. They're in English like the rest of the
/// app, and the clock and the order of a date are the device's.
public struct Phrases: Sendable {
    public let now: Date
    public let zone: TimeZone
    public let locale: Locale
    public var today: Day { Day(now, in: zone) }

    public init(now: Date, zone: TimeZone, locale: Locale) { (self.now, self.zone, self.locale) = (now, zone, locale) }

    public static let weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    public static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    public static func name(_ day: Weekday) -> String { weekdays[day.rawValue] }
    public static func short(_ day: Weekday) -> String { String(weekdays[day.rawValue].prefix(3)) }
    public static func month(_ day: Day) -> String { months[day.month - 1] }

    /// Whether the device writes the day before the month.
    public var isDayFirst: Bool { locale.region != .unitedStates }
    public var uses24Hours: Bool { [.zeroToTwentyThree, .oneToTwentyFour].contains(locale.hourCycle) }

    /// `Dec 29`, or with the year when it's another one.
    public func date(_ day: Day, isShort: Bool = true) -> String {
        let month = Self.month(day), name = isShort ? String(month.prefix(3)) : month, year = day.year == today.year ? "" : isDayFirst ? " \(day.year)" : ", \(day.year)"
        return (isDayFirst ? "\(day.day) \(name)" : "\(name) \(day.day)") + year
    }

    /// `Today`, `Tomorrow`, `Friday`, `Fri 8 Jan`
    public func day(_ day: Day) -> String {
        switch day - today {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        case 2...6: Self.name(day.weekday)
        default: "\(Self.short(day.weekday)) \(date(day))"
        }
    }

    public func time(_ time: LocalTime) -> String {
        let minute = Day.padded(time.minute, 2)
        if uses24Hours { return "\(Day.padded(time.hour, 2)):\(minute)" }
        let hour = time.hour % 12 == 0 ? 12 : time.hour % 12
        return "\(hour)" + (time.minute == 0 ? "" : ":\(minute)") + (time.hour < 12 ? " AM" : " PM")
    }

    public func time(_ date: Date) -> String { time(LocalTime(date, in: zone)) }

    /// `19:00 – 21:00`, `All day`, `19:00`
    public func hours(_ occurrence: Occurrence) -> String { hours(occurrence.content.when) }

    public func hours(_ when: When) -> String {
        guard !when.isAllDay else { return "All day" }
        let interval = when.interval(in: zone)
        guard interval.duration > 0 else { return time(interval.start) }
        let days = Day(interval.end, in: zone) - Day(interval.start, in: zone)
        return time(interval.start) + " – " + time(interval.end) + (days > 0 && interval.duration >= 86400 ? " (\(date(Day(interval.end, in: zone))))" : "")
    }

    /// `Thursday, 19:00 – 21:00`, `3 Jul – 12 Jul`
    public func whole(_ when: When) -> String {
        let days = when.days(in: zone)
        if when.isAllDay { return days.count == 1 ? "\(day(days.lowerBound)), all day" : "\(day(days.lowerBound)) – \(day(days.upperBound))" }
        return "\(day(days.lowerBound)), \(hours(when))"
    }

    /// The time where the event is, when the clock there shows another one.
    public func elsewhere(_ when: When) -> String? {
        guard case let .time(start, _, name?) = when, let there = TimeZone(identifier: name) else { return nil }
        let date = start.date(in: there)
        guard there.secondsFromGMT(for: date) != zone.secondsFromGMT(for: date) else { return nil }
        let city = name.split(separator: "/").last.map(String.init)?.replacing("_", with: " ") ?? name
        return "\(time(start)) in \(city)"
    }

    public static func length(_ seconds: Int) -> String {
        if seconds >= 86400, seconds % 86400 == 0 { return count(seconds / 86400, "day") }
        let hours = seconds / 3600, minutes = seconds / 60 % 60
        return [hours > 0 ? "\(hours) h" : nil, minutes > 0 || hours == 0 ? "\(minutes) min" : nil].compactMap(\.self).joined(separator: " ")
    }

    public static func count(_ number: Int, _ word: String) -> String { "\(number) \(word)\(number == 1 ? "" : "s")" }

    public static func alert(_ minutes: Int, isAllDay: Bool = false) -> String {
        if isAllDay { return minutes == 0 ? "On the day, 9:00" : minutes % 1440 == 0 ? "\(count(minutes / 1440, "day")) before, 9:00" : "\(length(minutes * 60)) before 9:00" }
        if minutes == 0 { return "When it starts" }
        if minutes % 10080 == 0 { return "\(count(minutes / 10080, "week")) before" }
        return "\(length(minutes * 60)) before"
    }

    /// `Every 2 weeks on Tuesday, until 31 Mar`
    public func rule(_ rule: Rule, from start: Day) -> String {
        let unit = switch rule.frequency { case .daily: "day"; case .weekly: "week"; case .monthly: "month"; case .yearly: "year" }
        var text = rule.interval == 1 ? "Every \(unit)" : "Every \(rule.interval) \(unit)s"
        let names = rule.weekdays.map { day in
            guard let number = day.number else { return Self.name(day.weekday) }
            let place = switch number { case 1: "first"; case 2: "second"; case 3: "third"; case 4: "fourth"; case 5: "fifth"; case -1: "last"; default: "\(number)." }
            return "the \(place) \(Self.name(day.weekday))"
        }
        if rule.frequency == .weekly, Set(rule.weekdays.map(\.weekday)) == [.monday, .tuesday, .wednesday, .thursday, .friday], rule.interval == 1 { text = "Every weekday" } else if !names.isEmpty {
            if rule.interval == 1, rule.frequency == .weekly { text = "Every " + Self.list(names) } else { text += " on " + Self.list(names) }
        } else if rule.frequency == .weekly { text = rule.interval == 1 ? "Every \(Self.name(start.weekday))" : text + " on \(Self.name(start.weekday))" }
        if !rule.monthDays.isEmpty { text += " on " + Self.list(rule.monthDays.map { $0 == -1 ? "the last day" : "day \($0)" }) }
        switch rule.end {
        case .never: break
        case let .after(count): text += ", \(Self.count(count, "time"))"
        case let .on(day): text += ", until \(date(day))"
        case let .at(moment): text += ", until \(date(Day(moment, in: zone)))"
        }
        return text
    }

    public static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: ""
        case 1: names[0]
        default: names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        }
    }

    /// `with Hanna and Owen`, `with Hanna, Owen and 3 more`
    public static func with(_ guests: [Guest], most: Int = 3) -> String? {
        guard !guests.isEmpty else { return nil }
        let names = guests.count <= most ? guests.map(\.firstName) : guests.prefix(most - 1).map(\.firstName) + ["\(guests.count - most + 1) more"]
        return "with " + list(names)
    }

    /// `Lunch with Ines`: the title, and who is there unless it says so already.
    public static func title(_ content: Content) -> String {
        let title = content.title.filled, words = Set((title ?? "").folded.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let others = content.guests.filter { !words.contains($0.firstName.folded) }
        guard let with = with(others) else { return title ?? "Event" }
        guard let title else { return with.prefix(1).uppercased() + with.dropFirst() }
        // A long list says less than the title alone.
        return others.count > 2 || others.count < content.guests.count ? title : title + " " + with
    }

    /// `2 weeks ago`
    public func ago(_ date: Date) -> String {
        let days = today - Day(date, in: zone)
        return switch days {
        case ...0: "today"
        case 1: "yesterday"
        case 2..<14: "\(days) days ago"
        case 14..<60: "\(days / 7) weeks ago"
        case 60..<730: "\(days / 30) months ago"
        default: "\(days / 365) years ago"
        }
    }
}
