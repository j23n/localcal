import Foundation

/// What a document holds: texts by name. An empty one says that there's nothing,
/// also where a file or the series has something (docs/DATA.md).
public typealias Fields = [String: String]

/// The names of an event's fields. They are in the documents of every device,
/// so what one means never changes.
public enum Field {
    public static let calendar = "calendar", title = "title", when = "when", place = "place", link = "link", notes = "notes", repeats = "repeats"
    /// Where ``place`` is on the map, with the place that it's for.
    public static let spot = "spot"
    /// The event in a file. ``source`` is all of it as it was.
    public static let uid = "uid", source = "source", fileNotes = "fileNotes"
    /// Which version of the event this is, as invitations count them.
    public static let sequence = "sequence"
    /// Who sent the invitation, and what the person answered.
    public static let organizerName = "organizer.name", organizerEmail = "organizer.email", answer = "answer", status = "status"
    /// The event that this one was joined into.
    public static let joined = "joined"
    /// The series that this one was cut from.
    public static let cutFrom = "cutFrom"

    static let extra = "extra.", skip = "skip.", change = "change.", guest = "guest.", alert = "alert.", distinct = "distinct."

    public static func extra(_ day: Day) -> String { extra + day.description }
    public static func skip(_ day: Day) -> String { skip + day.description }
    public static func change(_ day: Day, _ field: String) -> String { change + day.description + "." + field }
    public static func alert(_ minutes: Int) -> String { alert + String(minutes) }
    /// Says that an event only looks like this one.
    public static func distinct(_ event: String) -> String { distinct + event }

    /// Those that a single day of a series can have of its own.
    static func isForDay(_ key: String) -> Bool {
        [title, when, place, spot, link, notes, fileNotes, status].contains(key) || key.hasPrefix(guest) || key.hasPrefix(alert)
    }

    /// Those that several devices can edit word by word.
    public static func isText(_ key: String) -> Bool { key == notes }
}

/// What an event says: all of it, or how it is on one day of a series.
public struct Content: Hashable, Sendable {
    public var calendar = Content.firstCalendar
    public var title = ""
    public var when: When
    public var place = ""
    /// Where the place is on the map, if that's known.
    public var spot: Spot?
    public var link = ""
    public var notes = ""
    public var guests: [Guest] = []
    /// Minutes before it starts.
    public var alerts: Set<Int> = []
    public var rule: Rule?

    /// The calendar that is always there.
    public static let firstCalendar = "calendar:first"

    public init(title: String = "", when: When) { (self.title, self.when) = (title, when) }

    /// `nil` without a time, which every event has.
    init?(_ fields: Fields) {
        guard let when = fields[Field.when].flatMap(When.init) else { return nil }
        self.when = when
        calendar = fields[Field.calendar]?.filled ?? Self.firstCalendar
        title = fields[Field.title] ?? ""
        place = fields[Field.place] ?? ""
        spot = fields[Field.spot].flatMap { [place] in Spot($0, for: place) }
        link = fields[Field.link] ?? ""
        notes = fields[Field.notes] ?? ""
        rule = fields[Field.repeats].flatMap { Rule($0) }
        var parts: [String: Fields] = [:]
        for (key, value) in fields where !value.isEmpty {
            if key.hasPrefix(Field.alert) { if let minutes = Int(key.dropFirst(Field.alert.count)) { alerts.insert(minutes) } } else if key.hasPrefix(Field.guest) {
                let rest = key.dropFirst(Field.guest.count).split(separator: ".", maxSplits: 1)
                if rest.count == 2 { parts[String(rest[0]), default: [:]][String(rest[1])] = value }
            }
        }
        // One without a name was taken off on another device.
        guests = parts.compactMap { id, part in
            part["name"].map { Guest(id: id, name: $0, email: part["email"], person: part["person"], answer: part["answer"].flatMap(Guest.Answer.init), asked: part["asked"].flatMap { Int($0) }) }
        }.sorted { ($0.name.folded, $0.id) < ($1.name.folded, $1.id) }
    }

    /// All that isn't empty.
    var fields: Fields {
        var fields: Fields = [Field.calendar: calendar, Field.title: title, Field.when: when.description, Field.place: place, Field.link: link, Field.notes: notes]
        fields[Field.repeats] = rule?.text()
        fields[Field.spot] = spot?.saved(for: place)
        for minutes in alerts { fields[Field.alert(minutes)] = "1" }
        for guest in guests {
            let key = Field.guest + guest.id + "."
            fields[key + "name"] = guest.name
            fields[key + "email"] = guest.email
            fields[key + "person"] = guest.person
            fields[key + "answer"] = guest.answer?.rawValue
            fields[key + "asked"] = guest.asked.map(String.init)
        }
        return fields.filter { !$0.value.isEmpty }
    }

    /// Whom a day or a list shows it with.
    public var mainGuest: Guest? { guests.first }
}

/// An event, or a series of them.
public struct Event: Identifiable, Hashable, Sendable {
    /// Its name in SyncKit, such as `event:<UUID>`.
    public let id: String
    /// What the person entered. For an event from a file, only what they
    /// changed.
    public private(set) var own: Fields
    /// What its file says.
    public let file: Fields
    /// Other values that a device gave a field at the same moment.
    public let others: [String: [String]]
    private let all: Fields
    public let content: Content
    /// Days of a series that are different, with what is.
    let changes: [Day: Fields]
    let skips: Set<Day>
    let extras: Set<Day>

    /// `nil` for something that has no time.
    public init?(id: String, own: Fields, others: [String: [String]] = [:]) {
        let file = own[Field.source].flatMap { CalendarFile.fields(ofSource: $0) } ?? [:]
        self.init(id: id, own: own, file: file, others: others)
    }

    private init?(id: String, own: Fields, file: Fields, others: [String: [String]]) {
        (self.id, self.own, self.file, self.others) = (id, own, file, others)
        all = file.merging(own) { $1 }.filter { !$0.value.isEmpty }
        guard let content = Content(all) else { return nil }
        self.content = content
        var changes: [Day: Fields] = [:], skips: Set<Day> = [], extras: Set<Day> = []
        // An empty text in a change says that this day has nothing there.
        for (key, value) in file.merging(own, uniquingKeysWith: { $1 }) {
            if key.hasPrefix(Field.change) {
                let rest = key.dropFirst(Field.change.count)
                guard let day = Day(rest.prefix(10)), rest.dropFirst(10).first == "." else { continue }
                let field = String(rest.dropFirst(11))
                if Field.isForDay(field), field != Field.when || When(value) != nil { changes[day, default: [:]][field] = value }
            } else if value.isEmpty { continue } else if key.hasPrefix(Field.skip) { Day(key.dropFirst(Field.skip.count)).map { _ = skips.insert($0) } } else if key.hasPrefix(Field.extra) {
                Day(key.dropFirst(Field.extra.count)).map { _ = extras.insert($0) }
            }
        }
        (self.changes, self.skips, self.extras) = (changes, skips, extras)
    }

    public subscript(_ field: String) -> String? { all[field] }

    public var uid: String { all[Field.uid] ?? (id.split(separator: ":").last.map(String.init) ?? id) + "@days" }
    public var sequence: Int { all[Field.sequence].flatMap { Int($0) } ?? 0 }
    public var isRepeating: Bool { content.rule != nil || !extras.isEmpty }
    /// Whether its file repeats it in a way that this app can't follow, such as
    /// every hour. Then only the first time shows.
    public var hasUnknownRule: Bool { all[Field.repeats].map { Rule($0) == nil } ?? false }
    public var isFromFile: Bool { own[Field.source] != nil }
    public var isCancelled: Bool { all[Field.status] == "CANCELLED" }
    /// Someone else's event, which they invited the person to.
    public var organizer: Guest? {
        guard let email = all[Field.organizerEmail] else { return nil }
        return Guest(name: all[Field.organizerName] ?? email, email: email)
    }
    public var myAnswer: Guest.Answer? { all[Field.answer].flatMap(Guest.Answer.init) }
    /// What the file's author wrote. The person's own notes are apart from it.
    public var fileNotes: String { all[Field.fileNotes] ?? "" }
    public var joined: String? { all[Field.joined] }
    public func isDistinct(from other: Event) -> Bool { all[Field.distinct(other.id)] != nil || other.all[Field.distinct(id)] != nil }

    /// The times that two devices gave it at the same moment, the one that
    /// counts first.
    public var times: [When] {
        guard let others = others[Field.when] else { return [] }
        let found = Set(others.compactMap { When($0) }).subtracting([content.when])
        return found.isEmpty ? [] : [content.when] + found.sorted { $0.description < $1.description }
    }

    /// Guests who were asked, and don't have the event as it is now.
    public var outdatedGuests: [Guest] { content.guests.filter { $0.asked.map { $0 < sequence } ?? false } }
    public var wasSent: Bool { content.guests.contains { $0.asked != nil } }

    /// The same event with the names that its guests have now. What is saved keeps
    /// the old ones, for a device that doesn't know the people.
    func naming(_ names: [String: String]) -> Event {
        var new = own
        for (key, value) in own where !value.isEmpty && key.hasSuffix(".name") {
            // Also a guest of one day: `change.<day>.guest.<id>.name`.
            let parts = key.split(separator: ".")
            guard parts.count >= 3, parts[parts.count - 3] == "guest", let name = names[String(parts[parts.count - 2])] else { continue }
            new[key] = name
        }
        return new == own ? self : Event(id: id, own: new, file: file, others: others) ?? self
    }

    // MARK: Days of a series

    /// How it is on one day of a series: `day` is when the rule has it.
    public func content(on day: Day) -> Content {
        var fields = all.filter { !$0.key.hasPrefix(Field.change) }
        fields[Field.when] = content.when.moved(to: day).description
        if let change = changes[day] { fields.merge(change) { $1 } }
        guard var content = Content(fields.filter { !$0.value.isEmpty }) else { return content }
        content.rule = self.content.rule
        return content
    }

    public func isChanged(on day: Day) -> Bool { changes[day] != nil }
    public func isCancelled(on day: Day) -> Bool { isCancelled || changes[day]?[Field.status] == "CANCELLED" }
    public func fileNotes(on day: Day) -> String { changes[day]?[Field.fileNotes] ?? fileNotes }

    /// The days that the rule and its exceptions name, before single days were
    /// moved.
    public func days(in range: ClosedRange<Day>) -> [Day] {
        let start = content.when.day, zone = content.when.timeZone(or: .gmt)
        var days = content.rule?.days(from: start, in: range) { day, end in
            guard case let .time(time, _, _) = content.when else { return LocalTime(day: day, second: 0).date(in: .gmt) <= end }
            return LocalTime(day: day, second: time.second).date(in: zone) <= end
        } ?? (range.contains(start) ? [start] : [])
        let more = extras.filter { range.contains($0) && !days.contains($0) }
        if !more.isEmpty { days = (days + more).sorted() }
        return skips.isEmpty ? days : days.filter { !skips.contains($0) }
    }

    /// Whether the series has this day.
    public func has(_ day: Day) -> Bool { days(in: day...day) == [day] }

    /// The first day from `day` on that it is on.
    public func next(from day: Day) -> Day? {
        // Most rules have a day within a few years.
        for years in [1, 12, 60] { if let next = days(in: day...(day + years * 366)).first { return next } }
        return nil
    }

    // MARK: Editing

    /// An event that isn't saved yet.
    public static func new(_ content: Content, id: String = "event:" + UUID().uuidString.lowercased()) -> Event {
        guard let event = Event(id: id, own: content.fields) else { preconditionFailure("content always has a time") }
        return event
    }

    /// What to write so that it says `new`, or so that one day of the series
    /// does. `nil` takes a field away. Only what differs is written, so another
    /// device's edit of something else stays.
    public func edits(to new: Content, on day: Day? = nil) -> [String: String?] {
        var edits: [String: String?] = [:]
        let old = day.map { content(on: $0) } ?? content
        var from = old.fields, to = new.fields
        if day != nil { (from, to) = (from.filter { Field.isForDay($0.key) }, to.filter { Field.isForDay($0.key) }) }
        // A rule that the app can't follow stays unless the person sets one.
        if hasUnknownRule, day == nil, new.rule == nil { from[Field.repeats] = nil }
        for key in Set(from.keys).union(to.keys) where from[key] != to[key] {
            let name = day.map { Field.change($0, key) } ?? key
            var below = file[name]
            if let day, below == nil { below = key == Field.when ? content.when.moved(to: day).description : all[key] }
            let value = to[key] ?? ""
            edits[name] = .some(value == (below ?? "") ? nil : value)
        }
        // Guests have to learn about another time or place.
        let matters = [Field.when, Field.place, Field.repeats], isNews = edits.keys.contains { key in matters.contains { key == $0 || key.hasSuffix("." + $0) } }
        if isNews, wasSent { edits[Field.sequence] = String(sequence + 1) }
        return edits
    }

    /// What to write so that a day of the series is left out.
    public func skipping(_ day: Day) -> [String: String?] {
        var edits: [String: String?] = [Field.skip(day): "1"]
        if wasSent { edits[Field.sequence] = String(sequence + 1) }
        return edits
    }

    public func applying(_ edits: [String: String?]) -> Event {
        var own = own
        for (key, value) in edits { own[key] = value }
        return Event(id: id, own: own, file: edits.keys.contains(Field.source) ? own[Field.source].flatMap { CalendarFile.fields(ofSource: $0) } ?? [:] : file, others: others.filter { !edits.keys.contains($0.key) }) ?? self
    }

    /// Ends the series before `day` and starts another one there. The new one
    /// says `new`, and keeps the later days that differ when it's on the same
    /// days as before. `nil` when `day` is its first.
    public func cut(at day: Day, new: Content) -> (edits: [String: String?], rest: Event)? {
        let start = content.when.day
        guard day > start, var rule = content.rule else { return nil }
        let before = days(in: start...(day - 1))
        guard let last = before.last else { return nil }
        var restContent = new
        let isSameRule = new.rule == rule
        if isSameRule, case let .after(count) = rule.end {
            // Days that were left out count too.
            var open = rule
            open.end = .after(count)
            restContent.rule?.end = .after(max(1, count - open.days(from: start, in: start...(day - 1)).count))
        }
        rule.end = .on(day - 1)
        _ = last
        var edits = edits(to: { var old = content; old.rule = rule; return old }())
        var own = restContent.fields
        own[Field.cutFrom] = id
        let shift = new.when.day - day, keepsDays = isSameRule && shift == 0
        for (key, value) in file.merging(self.own, uniquingKeysWith: { $1 }) {
            for prefix in [Field.skip, Field.extra, Field.change] where key.hasPrefix(prefix) {
                guard let other = Day(key.dropFirst(prefix.count).prefix(10)), other >= day else { continue }
                if keepsDays, other > day || prefix != Field.change { own[key] = value }
                // They would be left behind after the end of the series.
                if prefix != Field.skip { edits[key] = .some(file[key] == nil ? nil : "") }
            }
        }
        if keepsDays { own = own.filter { !($0.key.hasPrefix(Field.skip) && $0.value.isEmpty) } }
        guard let rest = Event(id: "event:" + UUID().uuidString.lowercased(), own: own) else { return nil }
        return (edits, rest)
    }

    /// Moves all of a series after one of its days was edited: the series starts
    /// as much earlier or later as that day does now.
    public func contentOfAll(from new: Content, on day: Day) -> Content {
        var all = new
        let shift = new.when.day - day
        all.when = new.when.moved(to: content.when.day + shift)
        if shift % 7 != 0, var rule = new.rule, rule == content.rule, rule.weekdays.count == 1, rule.weekdays[0].number == nil, rule.weekdays[0].weekday == day.weekday {
            rule.weekdays[0].weekday = new.when.day.weekday
            all.rule = rule
        }
        return all
    }

    /// What of `old` differs on single days, once the series moved by `shift`
    /// days: those days move along.
    public func movingDays(by shift: Int) -> [String: String?] {
        guard shift != 0 else { return [:] }
        var edits: [String: String?] = [:], added: [String: String] = [:]
        for (key, value) in file.merging(own, uniquingKeysWith: { $1 }) {
            for prefix in [Field.skip, Field.extra, Field.change] where key.hasPrefix(prefix) {
                let rest = key.dropFirst(prefix.count)
                guard let day = Day(rest.prefix(10)) else { continue }
                edits[key] = .some(file[key] == nil ? nil : "")
                let field = rest.dropFirst(11)
                let moved = field == Field.when ? When(value).map { $0.moved(to: $0.day + shift).description } ?? value : value
                added[prefix + (day + shift).description + rest.dropFirst(10)] = moved
            }
        }
        for (key, value) in added { edits[key] = value }
        return edits
    }
}

/// One of the person's calendars.
public struct CalendarInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    /// Which of the theme's colors it has. `nil` is plum.
    public var color: Int?
    public var order: Double

    public init(id: String = "calendar:" + UUID().uuidString.lowercased(), name: String, color: Int? = nil, order: Double = 0) {
        (self.id, self.name, self.color, self.order) = (id, name, color, order)
    }

    public static let first = CalendarInfo(id: Content.firstCalendar, name: "Personal")
}
