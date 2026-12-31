import Foundation

/// Something only the person can decide.
public enum Question: Hashable, Sendable, Identifiable {
    /// Two events that look like the same one, such as when it was typed on two
    /// devices.
    case same(Event, Event)
    /// Two devices gave it another time at the same moment.
    case time(Event, [When])

    public var id: String {
        switch self {
        case let .same(a, b): "same/\(a.id)/\(b.id)"
        case let .time(event, _): "time/\(event.id)"
        }
    }

    public static func all(in agenda: Agenda, from today: Day) -> [Question] {
        let times = agenda.shown.filter { !$0.times.isEmpty }.map { Question.time($0, $0.times) }
        // Only what is still to come is worth a question.
        var groups: [String: [Event]] = [:]
        for event in agenda.shown where event.isRepeating || event.content.when.days(in: event.content.when.timeZone(or: .gmt)).upperBound >= today {
            let title = event.content.title.folded
            guard !title.isEmpty else { continue }
            let when = event.content.when, start = when.isAllDay ? when.day.description : String(when.interval(in: .gmt).start.timeIntervalSince1970)
            groups["\(title)|\(start)|\(event[Field.repeats] ?? "")", default: []].append(event)
        }
        let same = groups.values.flatMap { events -> [Question] in
            let events = events.sorted { ($0.isFromFile ? 0 : 1, $0.id) < ($1.isFromFile ? 0 : 1, $1.id) }
            guard let first = events.first else { return [] }
            return events.dropFirst().filter { !$0.isDistinct(from: first) }.map { .same(first, $0) }
        }
        return times.sorted { $0.id < $1.id } + same.sorted { $0.id < $1.id }
    }

    /// What `kept` gets so that nothing of `other` is lost, once they're one.
    public static func joining(_ other: Event, into kept: Event) -> [String: String?] {
        var content = kept.content
        if content.place.isEmpty { (content.place, content.spot) = (other.content.place, other.content.spot) }
        if content.link.isEmpty { content.link = other.content.link }
        let known = Set(content.guests.map(\.id)), names = Set(content.guests.map(\.name.folded))
        content.guests += other.content.guests.filter { !known.contains($0.id) && !names.contains($0.name.folded) }
        content.alerts.formUnion(other.content.alerts)
        if let notes = other.content.notes.filled, !content.notes.contains(notes) { content.notes = [content.notes.filled, notes].compactMap(\.self).joined(separator: "\n\n") }
        return kept.edits(to: content)
    }
}

/// Notifications for what comes next. The system keeps 64 of an app at most, so
/// the app plans the nearest ones and does so again whenever it runs.
public enum AlertPlan {
    public struct Item: Hashable, Sendable, Identifiable {
        public let id: String
        public let at: Date
        public let occurrence: Occurrence
        public let minutes: Int
    }

    public static let most = 60

    public static func next(_ occurrences: [Occurrence], after now: Date, zone: TimeZone, allDayAt second: Int = 9 * 3600, limit: Int = most) -> [Item] {
        let items = occurrences.filter { !$0.isCancelled && $0.myAnswer != .no }.flatMap { occurrence in
            occurrence.content.alerts.map { minutes in
                // One for the whole day counts from the morning, not from midnight.
                let start = occurrence.isAllDay ? LocalTime(day: occurrence.content.when.day, second: second).date(in: zone) : occurrence.interval.start
                return Item(id: "\(occurrence.id)/\(minutes)", at: start.addingTimeInterval(Double(-minutes) * 60), occurrence: occurrence, minutes: minutes)
            }
        }
        return Array(items.filter { $0.at > now }.sorted { ($0.at, $0.id) < ($1.at, $1.id) }.prefix(limit))
    }
}
