import Foundation

/// What a line such as "Dinner with Hanna Thu 7pm at Lokal" says.
public struct TypedText: Hashable, Sendable {
    public var title = ""
    /// Names as they were typed. Each can end with an email address, or be one.
    public var names: [String] = []
    public var place: String?
    public var day: Day?
    /// The last day, for something that lasts several.
    public var lastDay: Day?
    /// Seconds since midnight.
    public var start: Int?
    /// Seconds.
    public var length: Int?
    public var isAllDay = false
    public var rule: Rule?

    /// When it is, with what the text leaves open. Without a time, it's for the
    /// whole day.
    public func when(now: Date, zone: TimeZone, usualLength: Int = 3600) -> When {
        let today = Day(now, in: zone)
        guard let start, !isAllDay else {
            if day != nil || isAllDay { return .allDay(start: day ?? today, days: max(1, (lastDay ?? day ?? today) - (day ?? today) + 1)) }
            // The next full hour.
            let next = LocalTime(day: today, hour: LocalTime(now, in: zone).hour + 1)
            return .time(start: next, length: length ?? usualLength, zone: zone.identifier)
        }
        var time = LocalTime(day: day ?? today, second: start)
        if day == nil, time < LocalTime(now, in: zone) { time.day = time.day + 1 }
        let days = lastDay.map { max(0, $0 - time.day) } ?? 0
        return .time(start: time, length: (length ?? usualLength) + days * 86400, zone: zone.identifier)
    }

    /// - Parameter dayFirst: whether 3/4 is April 3.
    public init(_ text: String, today: Day, weekStart: Weekday = .monday, dayFirst: Bool = true) {
        var reader = Reader(text, today: today, dayFirst: dayFirst)
        reader.read()
        self = reader.result
        // It starts on the first of the days that it repeats on.
        if let rule, day == nil, !rule.weekdays.isEmpty { day = (0..<7).map { today + $0 }.first { day in rule.weekdays.contains { $0.weekday == day.weekday } } }
    }

    fileprivate init() {}
}

private struct Reader {
    /// As typed, without the punctuation around it, and in lower case.
    struct Word { let typed: String, plain: String, low: String; var isUsed = false; var endsList: Bool }

    var words: [Word]
    let today: Day
    let dayFirst: Bool
    var result = TypedText()

    init(_ text: String, today: Day, dayFirst: Bool) {
        (self.today, self.dayFirst) = (today, dayFirst)
        let spaced = text.replacing("–", with: "-").replacing("—", with: "-").split(whereSeparator: \.isWhitespace).flatMap { word -> [Substring] in
            guard word.contains("@") else { return [word] }
            // An @ inside an address isn't "at".
            return word.replacing(",", with: ", ").replacing(";", with: "; ").split(separator: " ").flatMap { part in
                Self.address(String(part)) != nil ? [part] : part.replacing("@", with: " @ ").split(separator: " ")
            }
        }
        words = spaced.map { word in
            let plain = Self.address(String(word)) ?? word.trimmingCharacters(in: CharacterSet(charactersIn: ",;!?()\"“”"))
            let bare = plain.hasSuffix(".") && plain.contains(where: \.isLetter) ? String(plain.dropLast()) : plain
            return Word(typed: String(word), plain: bare, low: bare.lowercased(), endsList: false)
        }
    }

    /// The email address that a word is, without what is around it.
    static func address(_ word: String) -> String? { word.contains("@") ? Guest.address(word.trimmingCharacters(in: CharacterSet(charactersIn: ",;.!?()<>\"“”"))) : nil }

    // MARK: Words

    static let weekdays: [String: Weekday] = {
        var result: [String: Weekday] = [:]
        let names = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        let short = [["mon"], ["tue", "tues"], ["wed", "weds"], ["thu", "thur", "thurs"], ["fri"], ["sat"], ["sun"]]
        for day in Weekday.allCases { for name in [names[day.rawValue]] + short[day.rawValue] { result[name] = day } }
        return result
    }()
    static let months: [String: Int] = {
        let names = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
        var result: [String: Int] = ["sept": 9]
        for (index, name) in names.enumerated() { result[name] = index + 1; result[String(name.prefix(3))] = index + 1 }
        return result
    }()
    static let numbers = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]

    func low(_ index: Int) -> String { words.indices.contains(index) && !words[index].isUsed ? words[index].low : "" }
    mutating func use(_ range: Range<Int>) { for index in range where words.indices.contains(index) { words[index].isUsed = true } }
    func number(_ index: Int) -> Int? { Int(low(index)) ?? Self.numbers[low(index)] }

    mutating func read() {
        for index in words.indices where !words[index].isUsed { readRepeats(index) }
        // "Every Monday at 7 until March"
        for index in words.indices where result.rule?.end == .never && ["until", "till"].contains(low(index)) {
            guard let (day, end) = date(index + 1) else { continue }
            result.rule?.end = .on(day)
            use(index..<end)
        }
        for index in words.indices where !words[index].isUsed { readLength(index) }
        for index in words.indices where !words[index].isUsed { readDay(index) }
        for index in words.indices where !words[index].isUsed { readTime(index) }
        for index in words.indices where !words[index].isUsed { readBareTime(index) }
        for index in words.indices where low(index) == "all" && low(index + 1) == "day" || low(index) == "all-day" {
            result.isAllDay = true
            use(index..<(low(index) == "all" ? index + 2 : index + 1))
        }
        readRest()
    }

    // MARK: Repeats

    mutating func readRepeats(_ index: Int) {
        guard result.rule == nil else { return }
        let units: [String: Rule.Frequency] = ["day": .daily, "days": .daily, "week": .weekly, "weeks": .weekly, "month": .monthly, "months": .monthly, "year": .yearly, "years": .yearly]
        let workdays: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday]
        if let frequency: Rule.Frequency = ["daily": .daily, "weekly": .weekly, "monthly": .monthly, "yearly": .yearly, "annually": .yearly][low(index)] {
            result.rule = Rule(frequency)
            return use(index..<index + 1)
        }
        guard low(index) == "every" || low(index) == "each" else { return }
        var next = index + 1, interval = 1
        if low(next) == "other" || low(next) == "second" { interval = 2; next += 1 } else if let count = Int(low(next)), (1...99).contains(count) { interval = count; next += 1 }
        if let frequency = units[low(next)] {
            result.rule = Rule(frequency, every: interval)
            next += 1
        } else if low(next) == "weekday" || low(next) == "workday" {
            result.rule = Rule(.weekly, on: workdays)
            next += 1
        } else {
            var days: [Weekday] = []
            while let day = Self.weekdays[low(next)] ?? Self.weekdays[String(low(next).dropLast())] {
                if !days.contains(day) { days.append(day) }
                next += 1
                if low(next) == "and" || low(next) == "&", Self.weekdays[low(next + 1)] != nil { next += 1 }
            }
            guard !days.isEmpty else { return }
            result.rule = Rule(.weekly, every: interval, on: days.sorted())
        }
        use(index..<next)
        if low(next) == "until" || low(next) == "till", let (day, end) = date(next + 1) {
            result.rule?.end = .on(day)
            use(next..<end)
        } else if let count = number(next), low(next + 1) == "times", count > 0 {
            result.rule?.end = .after(count)
            use(next..<next + 2)
        }
    }

    // MARK: Lengths

    mutating func readLength(_ index: Int) {
        guard low(index) == "for", result.length == nil else { return }
        var next = index + 1
        guard let (seconds, end) = length(next) else { return }
        next = end
        if low(next) == "and", let (more, last) = length(next + 1) { result.length = seconds + more; next = last } else { result.length = seconds }
        if let days = result.length, days % 86400 == 0 {
            result.isAllDay = true
            result.lastDay = Day(number: days / 86400 - 1) // counted from the first day, below
            result.length = nil
        }
        use(index..<next)
    }

    func length(_ index: Int) -> (Int, Int)? {
        func unit(_ word: String) -> Int? {
            switch word {
            case "h", "hr", "hrs", "hour", "hours": 3600
            case "m", "min", "mins", "minute", "minutes": 60
            case "day", "days": 86400
            case "week", "weeks": 604_800
            default: nil
            }
        }
        let word = low(index)
        if word == "half", low(index + 1) == "an", low(index + 2) == "hour" { return (1800, index + 3) }
        let digits = word.prefix { $0.isNumber || $0 == "." || $0 == "," }
        if !digits.isEmpty, digits.count < word.count, let count = Double(digits.replacing(",", with: ".")), let unit = unit(String(word.dropFirst(digits.count))), count > 0, count < 1000 { return (Int(count * Double(unit)), index + 1) }
        guard let count = Double(word.replacing(",", with: ".")) ?? Self.numbers[word].map(Double.init), count > 0, count < 1000, let unit = unit(low(index + 1)) else { return nil }
        return (Int(count * Double(unit)), index + 2)
    }

    // MARK: Days

    mutating func readDay(_ index: Int) {
        guard result.day == nil else { return }
        var start = index
        if ["on", "from", "by"].contains(low(index)) { start += 1 }
        guard let (day, end) = date(start) else { return }
        var next = end
        result.day = day
        if low(end) == "-" || low(end) == "to" || low(end) == "until" || low(end) == "till", let (last, end) = date(end + 1), last > day { result.lastDay = last; next = end } else if let days = result.lastDay?.number { result.lastDay = day + days }
        if low(start) == "tonight" || low(start) == "tomorrow" && low(end) == "night" || low(start) == "tomorrow" && low(end) == "evening" { if result.start == nil { evening = true } }
        use(index..<next)
    }

    /// Whether a bare hour means the evening.
    var evening = false

    /// The day that starts at a word, and where the text goes on.
    func date(_ index: Int) -> (Day, Int)? {
        let word = low(index)
        switch word {
        case "today", "tonight": return (today, index + 1)
        case "tomorrow", "tmrw": return (today + 1, ["night", "evening"].contains(low(index + 1)) ? index + 2 : index + 1)
        case "in":
            guard let count = number(index + 1), count < 1000 else { return nil }
            switch low(index + 2) {
            case "day", "days": return (today + count, index + 3)
            case "week", "weeks": return (today + count * 7, index + 3)
            case "month", "months": return (today.adding(months: count), index + 3)
            default: return nil
            }
        case "next", "this":
            if let weekday = Self.weekdays[low(index + 1)] {
                let coming = self.coming(weekday)
                // "Next Friday" is the one of next week.
                let isThisWeek = coming.startOfWeek(.monday) == today.startOfWeek(.monday)
                return (word == "next" && isThisWeek ? coming + 7 : coming, index + 2)
            }
            guard word == "next" else { return nil }
            if low(index + 1) == "week" { return (today.startOfWeek(.monday) + 7, index + 2) }
            if low(index + 1) == "month" { return (today.firstOfMonth.adding(months: 1), index + 2) }
            return nil
        default: break
        }
        if let weekday = Self.weekdays[word], isWeekday(index) {
            // "Thu 24 Dec" says the same day twice.
            if let (day, end) = calendarDate(index + 1), day.weekday == weekday { return (day, end) }
            return (coming(weekday), index + 1)
        }
        return calendarDate(index)
    }

    /// "Sat" and "sun" are also words. Those two count with a capital letter, or
    /// where nothing but the time comes after them.
    func isWeekday(_ index: Int) -> Bool {
        guard ["sat", "sun", "mon", "wed"].contains(low(index)) else { return true }
        guard low(index - 1) != "the" else { return false }
        return words[index].plain.first?.isUppercase ?? false || index == words.count - 1 || low(index + 1).first?.isNumber ?? false || ["at", "on", "from"].contains(low(index + 1)) || ["on", "every", "next"].contains(low(index - 1))
    }

    func coming(_ weekday: Weekday) -> Day { today + (weekday.rawValue - today.weekday.rawValue + 7) % 7 }

    func ordinal(_ word: String) -> Int? {
        for end in ["st", "nd", "rd", "th", "."] where word.hasSuffix(end) { if let number = Int(word.dropLast(end.count)) { return number } }
        return Int(word)
    }

    func calendarDate(_ index: Int) -> (Day, Int)? {
        let word = low(index)
        func year(_ index: Int) -> Int? { Int(low(index)).flatMap { (1900...2200).contains($0) ? $0 : nil } }
        func day(_ month: Int, _ number: Int, _ yearIndex: Int) -> (Day, Int)? {
            if let year = year(yearIndex) { return Day(year, month, number).map { ($0, yearIndex + 1) } }
            // The next time there is such a day.
            return (0...8).lazy.compactMap { Day(today.year + $0, month, number) }.first { $0 >= today }.map { ($0, yearIndex) }
        }
        if let day = Day(word) { return (day, index + 1) }
        // Dec 24, December 24th 2027. "May" and "march" are words, too.
        if let month = Self.months[word], let number = ordinal(low(index + 1)), (1...31).contains(number) { return day(month, number, index + 2) }
        // 24 Dec, 24th of December
        if let number = ordinal(word), (1...31).contains(number) {
            let next = low(index + 1) == "of" ? index + 2 : index + 1
            if let month = Self.months[low(next)] { return day(month, number, next + 1) }
        }
        // 24.12., 24.12.2027, 12/24, 24/12/27
        for separator in ["/", "."] where word.contains(separator) {
            let parts = word.split(separator: Character(separator), omittingEmptySubsequences: true).map { Int($0) }
            // 7.30 can be a time.
            guard parts.count == 3 || parts.count == 2 && (separator == "/" || word.hasSuffix(".")), let a = parts[0], let b = parts[1] else { continue }
            let isDayFirst = separator == "." || (a > 12 ? true : b > 12 ? false : dayFirst), (number, month) = isDayFirst ? (a, b) : (b, a)
            if parts.count == 3 {
                guard let year = parts[2], let day = Day(year < 100 ? 2000 + year : year, month, number) else { return nil }
                return (day, index + 1)
            }
            return day(month, number, words.count).map { ($0.0, index + 1) }
        }
        return nil
    }

    // MARK: Times

    struct Clock { var second: Int; var isExact: Bool; var end: Int }

    /// A time such as `7pm`, `19:30`, `7`, `7.30`, `noon`.
    func clock(_ index: Int, word: String? = nil) -> Clock? {
        var text = word ?? low(index), end = index + 1, half: Int?
        switch text {
        case "noon", "midday": return Clock(second: 43200, isExact: true, end: end)
        case "midnight": return Clock(second: 0, isExact: true, end: end)
        default: break
        }
        for (suffix, value) in [("a.m", 0), ("p.m", 12), ("am", 0), ("pm", 12)] where text.hasSuffix(suffix) { text = String(text.dropLast(suffix.count)); half = value; break }
        if half == nil, word == nil { if ["am", "a.m"].contains(low(end)) { half = 0; end += 1 } else if ["pm", "p.m"].contains(low(end)) { half = 12; end += 1 } }
        let isGerman = text.hasSuffix("h") || half == nil && word == nil && ["uhr", "o'clock", "o’clock"].contains(low(end))
        if text.hasSuffix("h") { text.removeLast() } else if isGerman { end += 1 }
        let parts = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == ":" || $0 == "." })
        guard (1...2).contains(parts.count), (1...2).contains(parts[0].count), let hour = Int(parts[0]), hour >= 0, parts.count == 1 || parts[1].count == 2, let minute = parts.count == 2 ? Int(parts[1]) : 0, (0..<60).contains(minute) else { return nil }
        if let half {
            guard (1...12).contains(hour) else { return nil }
            return Clock(second: (hour % 12 + half) * 3600 + minute * 60, isExact: true, end: end)
        }
        guard hour < 24 else { return nil }
        return Clock(second: hour * 3600 + minute * 60, isExact: parts.count == 2 || hour > 12 || isGerman, end: end)
    }

    /// 7 is in the evening, and 9 in the morning.
    func likely(_ clock: Clock) -> Int {
        guard !clock.isExact else { return clock.second }
        let hour = clock.second / 3600
        return hour > 0 && (hour < 8 || evening && hour < 12) ? clock.second + 43200 : clock.second
    }

    /// A start, and an end where there is one: `7-9pm`, `from 7 to 9`, `19:00 - 21:30`.
    func span(_ index: Int) -> (start: Clock, end: Clock?, next: Int)? {
        let word = low(index)
        if word.contains("-"), !word.hasPrefix("-"), !word.hasSuffix("-") {
            let halves = word.split(separator: "-", maxSplits: 1).map(String.init)
            guard halves.count == 2, let start = clock(index, word: halves[0]) else { return nil }
            // `7-9 pm` has the half in the next word.
            let isSplit = ["am", "pm"].contains(low(index + 1))
            guard let end = clock(index, word: halves[1] + (isSplit ? low(index + 1) : "")) else { return nil }
            return (start, end, isSplit ? index + 2 : index + 1)
        }
        guard let start = clock(index) else { return nil }
        if ["-", "to", "until", "till"].contains(low(start.end)), let end = clock(start.end + 1) { return (start, end, end.end) }
        return (start, nil, start.end)
    }

    mutating func take(_ span: (start: Clock, end: Clock?, next: Int), from index: Int) {
        var start = likely(span.start)
        if let end = span.end {
            var last = likely(end)
            // `7-9pm` is in the evening from the start, and `11-1pm` begins before noon.
            if !span.start.isExact, end.isExact {
                let hour = span.start.second
                start = hour < 43200 && hour + 43200 < last ? hour + 43200 : hour
            } else if span.start.isExact, !end.isExact, end.second < 43200 { last = end.second <= start ? end.second + 43200 : end.second }
            result.length = ((last - start) % 86400 + 86400) % 86400
        }
        result.start = start
        use(index..<span.next)
    }

    mutating func readTime(_ index: Int) {
        guard result.start == nil else { return }
        if ["at", "from", "@"].contains(low(index)), let span = span(index + 1), span.start.isExact || span.end != nil || isEndOfPart(span.next) { return take(span, from: index) }
        if let span = span(index), span.start.isExact || span.end?.isExact ?? false { take(span, from: index) }
    }

    /// "Dinner Thursday 7": a number right after the day, or at the end.
    mutating func readBareTime(_ index: Int) {
        guard result.start == nil, index > 0, words[index - 1].isUsed, let span = span(index), isEndOfPart(span.next) else { return }
        take(span, from: index)
    }

    /// "At 7 Main Street" is a place.
    func isEndOfPart(_ index: Int) -> Bool { index >= words.count || words[index].isUsed || ["with", "at", "in", "on", "for", "@", "and"].contains(low(index)) || words[index - 1].typed.hasSuffix(",") }

    // MARK: The rest

    mutating func readRest() {
        enum Part { case title, names, place }
        var part = Part.title, title: [String] = [], names: [[String]] = [], place: [String] = []
        let little: Set = ["at", "on", "from", "in", "the"]
        for index in words.indices {
            let word = words[index]
            if word.isUsed {
                // What comes after a day or a time isn't the place any more.
                if part != .title, index + 1 < words.count, !words[index + 1].isUsed, !["with", "at", "@", "and"].contains(low(index + 1)) { part = .title }
                continue
            }
            // An address is a guest wherever it is. It ends a name before it.
            if let address = Self.address(word.plain) {
                if part == .names, !names.isEmpty { names[names.count - 1].append(address); names.append([]) } else { names.append([address]) }
                continue
            }
            switch word.low {
            case "with", "w/": part = .names; names.append([])
            case "at", "@": 
                // "Meet at" with nothing after it isn't a place.
                guard index + 1 < words.count, !words[index + 1].isUsed else { continue }
                if place.isEmpty { part = .place } else { place.append(word.plain) }
            case "and", "&", "+":
                if part == .names { if index + 1 < words.count, words[index + 1].plain.first?.isUppercase ?? false || !(names.last?.isEmpty ?? true) { names.append([]) } } else if part == .place { place.append(word.plain) } else { title.append(word.plain) }
            case let low:
                let isLast = !words[(index + 1)...].contains { !$0.isUsed }
                if isLast, little.contains(low), title.count + names.count + place.count > 0 { continue }
                switch part {
                case .title: title.append(word.typed)
                case .place: place.append(word.typed)
                case .names:
                    names[names.count - 1].append(word.plain)
                    if word.typed.hasSuffix(",") { names.append([]) }
                }
            }
        }
        func joined(_ words: [String]) -> String { words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;-")) }
        result.names = names.map(joined).filter { !$0.isEmpty }
        result.place = joined(place).filled
        result.title = joined(title)
        if let first = result.title.first, first.isLowercase { result.title = first.uppercased() + result.title.dropFirst() }
        if result.day == nil, let days = result.lastDay?.number, days < 5000 { (result.day, result.lastDay) = (today, today + days) }
    }
}
