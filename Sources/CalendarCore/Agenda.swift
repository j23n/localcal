import Foundation

/// One time that something is on, from the library or from a calendar that is
/// already on the device.
public struct Occurrence: Identifiable, Hashable, Sendable {
    public enum Origin: Hashable, Sendable {
        /// `day` is when the series has it, also after it was moved.
        case own(event: String, day: Day)
        /// An event of another app's calendar.
        case device(event: String, calendar: String)
    }

    public let origin: Origin
    public let content: Content
    public let interval: DateInterval
    /// The days it's on, as seen from the device's time zone.
    public let days: ClosedRange<Day>
    public let isRepeating: Bool
    public var isCancelled = false
    /// How the person answered an invitation. One they turned down shows faintly.
    public var myAnswer: Guest.Answer?

    public init(origin: Origin, content: Content, isRepeating: Bool, in zone: TimeZone) {
        (self.origin, self.content, self.isRepeating) = (origin, content, isRepeating)
        interval = content.when.interval(in: zone)
        days = content.when.days(in: zone)
    }

    public var id: String {
        switch origin {
        case let .own(event, day): "\(event)/\(day)"
        case let .device(event, _): "\(event)/\(Int(interval.start.timeIntervalSince1970))"
        }
    }

    public var event: String? { if case let .own(event, _) = origin { event } else { nil } }
    public var day: Day? { if case let .own(_, day) = origin { day } else { nil } }
    public var isAllDay: Bool { content.when.isAllDay }
    /// Whether it goes above the hours: it's for whole days, or fills one.
    public func isAbove(_ day: Day) -> Bool { isAllDay || (days.lowerBound < day && days.upperBound > day) }

    /// The order in which a day lists them.
    public static func isBefore(_ a: Occurrence, _ b: Occurrence) -> Bool {
        (a.isAllDay ? 0 : 1, a.interval.start, a.interval.end, a.content.title, a.id) < (b.isAllDay ? 0 : 1, b.interval.start, b.interval.end, b.content.title, b.id)
    }

    /// The order over several days: each day's events together.
    public static func isEarlier(_ a: Occurrence, _ b: Occurrence) -> Bool {
        a.days.lowerBound == b.days.lowerBound ? isBefore(a, b) : a.days.lowerBound < b.days.lowerBound
    }
}

/// Everything in the library, ready to be asked what is on when.
public struct Agenda: Sendable {
    public let events: [String: Event]
    private let single: [Event]
    private let series: [Event]
    /// The person's own email address, which tells which guest of an invitation they are.
    private let me: String?

    public init(_ events: [Event], me: String? = nil) {
        self.me = me.flatMap(Guest.address)
        // One that was joined into another shows as that one, as long as it's there.
        let ids = Set(events.map(\.id)), byID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let shown = events.filter { event in
            guard let other = event.joined, ids.contains(other) else { return true }
            // Two devices may have joined them the other way around.
            return byID[other]?.joined == event.id && event.id < other
        }
        self.events = byID
        single = shown.filter { !$0.isRepeating }
        series = shown.filter(\.isRepeating)
    }

    public var shown: [Event] { single + series }

    /// The same events, with guests called what People or Contacts calls them now.
    public func naming(_ people: [KnownPerson]) -> Agenda {
        // A guest who is linked to someone has an ID made from theirs.
        let names = Dictionary(people.map { ($0.guest.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return names.isEmpty ? self : Agenda(events.values.map { $0.naming(names) }, me: me)
    }

    /// What is on during these days, in order.
    public func occurrences(in range: ClosedRange<Day>, zone: TimeZone, hiding hidden: Set<String> = []) -> [Occurrence] {
        var result: [Occurrence] = []
        for event in single where !hidden.contains(event.content.calendar) {
            let first = event.content.when.day
            guard first <= range.upperBound + 2, let occurrence = occurrence(of: event, on: first, zone: zone), occurrence.days.overlaps(range) else { continue }
            result.append(occurrence)
        }
        for event in series where !hidden.contains(event.content.calendar) { result += occurrences(of: event, in: range, zone: zone) }
        return result.sorted(by: Occurrence.isEarlier)
    }

    public func occurrences(of event: Event, in range: ClosedRange<Day>, zone: TimeZone) -> [Occurrence] {
        // Another time zone may have it a day earlier or later.
        let length: Int = switch event.content.when { case let .time(_, length, _): length / 86400 + 1; case let .allDay(_, days): days }
        var days = event.days(in: (range.lowerBound - length - 1)...(range.upperBound + 2))
        // Days that were moved here from far away.
        let known = Set(days)
        days += event.changes.keys.filter { !known.contains($0) && event.changes[$0]?[Field.when] != nil && event.has($0) }
        return days.compactMap { occurrence(of: event, on: $0, zone: zone) }.filter { $0.days.overlaps(range) }
    }

    /// `nil` once the series doesn't have that day.
    public func occurrence(of event: Event, on day: Day, zone: TimeZone) -> Occurrence? {
        guard event.isRepeating ? event.has(day) : event.content.when.day == day else { return nil }
        var occurrence = Occurrence(origin: .own(event: event.id, day: day), content: seen(event.isRepeating ? event.content(on: day) : event.content, organizer: event.organizer), isRepeating: event.isRepeating, in: zone)
        occurrence.isCancelled = event.isCancelled(on: day)
        occurrence.myAnswer = event.myAnswer
        return occurrence
    }

    /// An invitation as the person sees it: with whoever invited them, and without
    /// themselves.
    private func seen(_ content: Content, organizer: Guest?) -> Content {
        guard var organizer, organizer.email != me || me == nil else { return content }
        // Nobody can say who it is in someone else's event.
        organizer.person = Guest.nobody
        var others = content.guests.filter { $0.email != organizer.email && (me == nil || $0.email != me) }
        // The only one who was invited is whoever has the invitation.
        if me == nil, others.count == 1 { others = [] }
        var result = content
        result.guests = [organizer] + others
        return result
    }

    /// The next time someone is at something, from a moment on.
    public func next(with person: String, after now: Date, zone: TimeZone, within days: Int = 366) -> Occurrence? {
        let today = Day(now, in: zone), withThem = Agenda(shown.filter { event in
            event.content.guests.contains { $0.person == person } || event.changes.values.contains { $0.contains { $0.key.hasSuffix(".person") && $0.value == person } }
        })
        return withThem.occurrences(in: today...(today + days), zone: zone).filter { occurrence in
            occurrence.interval.start > now && !occurrence.isCancelled && occurrence.content.guests.contains { $0.person == person }
        }.min { $0.interval.start < $1.interval.start }
    }

    /// Events whose title, place, notes or guests have all the words.
    public func search(_ text: String) -> [Event] {
        let words = text.folded.split(separator: " ")
        guard !words.isEmpty else { return [] }
        return shown.filter { event in
            let content = event.content
            let all = ([content.title, content.place, content.notes, event.fileNotes] + content.guests.map(\.name)).joined(separator: " ").folded
            return words.allSatisfy { all.contains($0) }
        }.sorted { ($0.content.when.day, $0.id) > ($1.content.when.day, $1.id) }
    }
}

/// Where a day's events go beside each other.
public enum DayLayout {
    public struct Place: Hashable, Sendable {
        public let occurrence: Occurrence
        /// Minutes since midnight, by the clock.
        public let start: Double, end: Double
        public let column: Int
        public let columns: Int
    }

    /// `shortest` is how many minutes the smallest box stands for.
    public static func places(_ occurrences: [Occurrence], on day: Day, zone: TimeZone, shortest: Double = 30) -> [Place] {
        func minute(_ date: Date) -> Double {
            let time = LocalTime(date, in: zone)
            return time.day < day ? 0 : time.day > day ? 1440 : Double(time.second) / 60
        }
        let boxes = occurrences.filter { !$0.isAbove(day) && $0.days.contains(day) }.map { occurrence -> (Occurrence, Double, Double) in
            let start = min(minute(occurrence.interval.start), 1440 - shortest)
            return (occurrence, start, max(start + shortest, minute(occurrence.interval.end)))
        }.sorted { ($0.1, -$0.2, $0.0.id) < ($1.1, -$1.2, $1.0.id) }
        var result: [Place] = [], group: [(Occurrence, Double, Double, Int)] = [], ends: [Double] = [], groupEnd = 0.0
        func close() {
            result += group.map { Place(occurrence: $0.0, start: $0.1, end: $0.2, column: $0.3, columns: ends.count) }
            (group, ends, groupEnd) = ([], [], 0)
        }
        for (occurrence, start, end) in boxes {
            if start >= groupEnd { close() }
            let column = ends.firstIndex { $0 <= start } ?? ends.count
            if column == ends.count { ends.append(end) } else { ends[column] = end }
            group.append((occurrence, start, end, column))
            groupEnd = max(groupEnd, end)
        }
        close()
        return result
    }

    /// The minute that the day shows first: at an event that was just saved, an hour before now, or at the first event.
    public static func top(_ places: [Place], now: Double?, saved: Occurrence.ID? = nil) -> Double {
        let start = places.first { $0.occurrence.id == saved }?.start ?? now.map { $0 - 30 } ?? places.first?.start ?? 540
        return max(0, start - 30)
    }
}
