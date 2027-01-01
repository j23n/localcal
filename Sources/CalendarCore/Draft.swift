import Foundation

/// An event while the person writes or changes it.
public struct Draft: Sendable, Identifiable {
    public enum Scope: String, Sendable, CaseIterable { case one, later, all }
    private enum Part { case when, guests, place, rule, title, alerts, length }

    public let id = UUID()
    /// `nil` for a new one.
    public let original: Event?
    /// Which day of a series was opened.
    public let day: Day?
    /// How it was when the person began.
    public let before: Content
    public private(set) var content: Content
    /// What was typed about a new one.
    public private(set) var line = ""
    /// Whether the invited guests get an email after it was saved.
    public var invites = false
    /// Those the person set by hand. What they type afterwards leaves them alone.
    private var touched: Set<Part> = []
    /// Who a typed name is, once the person said it.
    private var chosen: [String: Guest] = [:]
    private let zone: TimeZone
    private let preferences: (length: Int, alert: Int?, allDayAlert: Int?)

    /// A new one, on a day that the person looks at.
    public init(on day: Day?, at second: Int? = nil, calendar: String = Content.firstCalendar, length: Int = 60, alert: Int?, allDayAlert: Int?, now: Date, zone: TimeZone) {
        (original, self.day, self.zone, preferences) = (nil, nil, zone, (length, alert, allDayAlert))
        let time = LocalTime(now, in: zone), today = day ?? time.day
        let start = second.map { LocalTime(day: today, second: $0) } ?? (today == time.day ? LocalTime(day: today, hour: time.hour + 1) : LocalTime(day: today, hour: 12))
        content = Content(when: .time(start: start, length: length * 60, zone: zone.identifier))
        content.calendar = calendar
        content.alerts = Set([alert].compactMap(\.self))
        before = content
    }

    public init(editing event: Event, on day: Day?, zone: TimeZone) {
        original = event
        self.day = event.isRepeating ? day ?? event.content.when.day : nil
        content = self.day.map { event.content(on: $0) } ?? event.content
        before = content
        (self.zone, preferences) = (zone, (60, nil, nil))
    }

    public var isNew: Bool { original == nil }
    public var hasChanges: Bool { content != before }
    /// Something to save.
    public var canSave: Bool { isNew ? content.title.filled != nil || !content.guests.isEmpty : hasChanges }

    // MARK: Typing

    /// Reads the line again after each letter.
    public mutating func type(_ line: String, now: Date, isDayFirst: Bool, directory: Directory) {
        self.line = line
        let today = Day(now, in: zone), typed = TypedText(line, today: today, dayFirst: isDayFirst)
        if !touched.contains(.title) { content.title = typed.title }
        if !touched.contains(.place) { (content.place, content.spot) = (typed.place ?? "", nil) }
        if !touched.contains(.rule) { content.rule = typed.rule }
        if !touched.contains(.when) {
            if typed.day == nil, typed.start == nil, !typed.isAllDay {
                content.when = before.when
                if let length = typed.length, case let .time(start, _, zone) = before.when { content.when = .time(start: start, length: length, zone: zone) }
            } else {
                var typed = typed
                // On the day that the person looks at, unless the text says another.
                if typed.day == nil, before.when.day != today { typed.day = before.when.day }
                content.when = typed.when(now: now, zone: zone, usualLength: preferences.length * 60)
            }
            setUsualAlerts()
        }
        if !touched.contains(.guests) {
            var ids: Set<String> = []
            content.guests = typed.names.map { name in
                let guest = Guest(typed: name)
                if let guest = chosen[guest.name.folded] { return guest }
                // An address says more than the name beside it.
                if guest.email != nil { return directory.person(for: guest).map { guest.being($0) } ?? guest }
                if case let .one(person) = directory.match(name) { return person.guest }
                return guest
            }.filter { ids.insert($0.id).inserted }
        }
    }

    private mutating func setUsualAlerts() {
        guard isNew, !touched.contains(.alerts) else { return }
        content.alerts = Set([content.when.isAllDay ? preferences.allDayAlert : preferences.alert].compactMap(\.self))
    }

    // MARK: Changing parts

    public mutating func set(title: String) { content.title = title; touched.insert(.title) }
    public mutating func set(place: String, at spot: Spot? = nil) { (content.place, content.spot) = (place, spot); touched.insert(.place) }
    public mutating func set(notes: String) { content.notes = notes }
    public mutating func set(link: String) { content.link = link }
    public mutating func set(calendar: String) { content.calendar = calendar }
    public mutating func set(rule: Rule?) { content.rule = rule; touched.insert(.rule) }
    public mutating func set(alerts: Set<Int>) { content.alerts = alerts; touched.insert(.alerts) }

    public mutating func add(_ guest: Guest) {
        touched.insert(.guests)
        if !content.guests.contains(where: { $0.id == guest.id }) { content.guests.append(guest) }
    }

    public mutating func remove(_ guest: Guest) {
        touched.insert(.guests)
        content.guests.removeAll { $0.id == guest.id }
    }

    /// Says who a name is. `nil` keeps only the name.
    public mutating func choose(_ person: KnownPerson?, for guest: Guest) {
        guard let index = content.guests.firstIndex(where: { $0.id == guest.id }) else { return }
        let new = guest.being(person)
        chosen[guest.name.folded] = new
        content.guests[index] = new
        // Two names can be the same person.
        var ids: Set<String> = []
        content.guests = content.guests.filter { ids.insert($0.id).inserted }
    }

    /// The time zone that the pickers show.
    public var pickerZone: TimeZone { content.when.timeZone(or: zone) }

    public var start: Date {
        get { content.when.isAllDay ? LocalTime(day: content.when.day, second: 0).date(in: zone) : content.when.interval(in: zone).start }
        set {
            touched.insert(.when)
            switch content.when {
            // The length stays.
            case let .time(_, length, name): content.when = .time(start: LocalTime(newValue, in: pickerZone), length: length, zone: name)
            case let .allDay(_, days): content.when = .allDay(start: Day(newValue, in: zone), days: days)
            }
        }
    }

    /// The last day, for one that lasts whole days.
    public var end: Date {
        get {
            if case let .allDay(start, days) = content.when { return LocalTime(day: start + (days - 1), second: 0).date(in: zone) }
            return content.when.interval(in: zone).end
        }
        set {
            touched.insert(.when)
            switch content.when {
            case let .time(start, length, name):
                let begin = start.date(in: pickerZone)
                // An end before the start moves the start, as in Apple's calendar.
                if newValue < begin { content.when = .time(start: LocalTime(newValue.addingTimeInterval(Double(-length)), in: pickerZone), length: length, zone: name) } else {
                    content.when = .time(start: start, length: min(Int(newValue.timeIntervalSince(begin)), When.longest * 86400), zone: name)
                }
            case let .allDay(start, days):
                let last = Day(newValue, in: zone)
                content.when = last < start ? .allDay(start: last - (days - 1), days: days) : .allDay(start: start, days: min(last - start + 1, When.longest))
            }
        }
    }

    public var isAllDay: Bool {
        get { content.when.isAllDay }
        set {
            guard newValue != isAllDay else { return }
            touched.insert(.when)
            if newValue {
                let days = content.when.days(in: pickerZone)
                content.when = .allDay(start: days.lowerBound, days: days.count)
            } else if case let .time(start, length, name) = before.when { content.when = .time(start: LocalTime(day: content.when.day, second: start.second), length: length, zone: name) } else {
                content.when = .time(start: LocalTime(day: content.when.day, hour: 12), length: preferences.length * 60, zone: zone.identifier)
            }
            setUsualAlerts()
        }
    }

    // MARK: Saving

    /// Whether to ask which days of the series it's about.
    public var asksForScope: Bool { day != nil && original?.content.rule != nil && hasChanges }

    /// The answers that make sense: another rule can't be for one day only.
    public var scopes: [Scope] {
        guard let original, let day else { return [] }
        let isFirst = day <= original.content.when.day
        return (content.rule == before.rule && content.calendar == before.calendar ? [.one] : []) + (isFirst ? [] : [.later]) + [.all]
    }

    public struct Changes: Sendable {
        public var new: [Event] = []
        public var edits: [String: [String: String?]] = [:]
        /// The event that has what the person wrote, for inviting.
        public var event: String
        public var day: Day?
    }

    public func changes(_ scope: Scope = .all) -> Changes {
        guard let original else {
            let event = Event.new(content)
            return Changes(new: [event], event: event.id)
        }
        guard let day else { return Changes(edits: [original.id: original.edits(to: content)], event: original.id) }
        switch scope {
        case .one: return Changes(edits: [original.id: original.edits(to: content, on: day)], event: original.id, day: day)
        case .later:
            var usual = original.content
            usual.when = usual.when.moved(to: day)
            guard let (edits, rest) = original.cut(at: day, new: changed(usual)) else { return changes(.all) }
            return Changes(new: [rest.applying(special(rest))], edits: [original.id: edits], event: rest.id)
        case .all:
            var usual = original.content
            usual.when = usual.when.moved(to: day)
            let all = original.contentOfAll(from: changed(usual), on: day)
            let edits = original.movingDays(by: all.when.day - original.content.when.day).merging(original.edits(to: all)) { $1 }
            return Changes(edits: [original.id: edits.merging(special(original.applying(edits))) { $1 }], event: original.id)
        }
    }

    /// What the opened day still has of its own in the changed series, so that it
    /// says what the person saw when they saved.
    private func special(_ series: Event) -> [String: String?] {
        let day = content.when.day
        guard series.has(day) else { return [:] }
        return series.edits(to: content, on: day).filter { $0.key != Field.sequence }
    }

    /// Makes the person's changes to a day in how the series usually is, so that
    /// what is special about that day stays there.
    private func changed(_ usual: Content) -> Content {
        var result = usual
        func take<Value: Equatable>(_ path: WritableKeyPath<Content, Value>) { if content[keyPath: path] != before[keyPath: path] { result[keyPath: path] = content[keyPath: path] } }
        take(\.calendar)
        take(\.title)
        take(\.when)
        // A spot is only right with its place.
        if (content.place, content.spot) != (before.place, before.spot) { (result.place, result.spot) = (content.place, content.spot) }
        take(\.link)
        take(\.notes)
        take(\.alerts)
        take(\.rule)
        let kept = Set(content.guests.map(\.id)), old = Dictionary(before.guests.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        result.guests.removeAll { old[$0.id] != nil && !kept.contains($0.id) }
        for guest in content.guests where old[guest.id] != guest {
            if let index = result.guests.firstIndex(where: { $0.id == guest.id }) { result.guests[index] = guest } else { result.guests.append(guest) }
        }
        return result
    }

    /// What deleting it changes. `nil` when all of it goes.
    public static func deleting(_ event: Event, on day: Day?, _ scope: Scope) -> [String: String?]? {
        guard let day, event.isRepeating else { return nil }
        switch scope {
        case .one: return event.skipping(day)
        case .later:
            var content = event.content
            content.when = content.when.moved(to: day)
            return event.cut(at: day, new: content)?.edits
        case .all: return nil
        }
    }
}

extension Guest {
    /// What ``person`` is once the person said that it's nobody they know.
    public static let nobody = "-"

    /// The same guest, as someone that People or Contacts knows.
    public func being(_ known: KnownPerson?) -> Guest {
        guard let known else {
            var same = self
            same.person = Self.nobody
            return same
        }
        return Guest(name: known.name, email: email ?? known.emails.first, person: known.id, answer: answer, asked: asked)
    }
}

extension Directory {
    /// The people a guest could be, when that's a question.
    public func candidates(for guest: Guest) -> [KnownPerson] {
        guard guest.person == nil || isFromContacts(guest), person(for: guest) == nil, case let .several(people) = match(guest.name) else { return [] }
        return people
    }
}
