import CalendarCore
import Foundation

/// What this app leaves for the People app (docs/PEOPLE.md). This app writes
/// it, and People only reads it.
public struct EventsSnapshot: Codable, Sendable, Equatable {
    /// A reader leaves a newer version alone.
    public static let version = 1
    public static let fileName = "events-1.sealed"
    /// How many days before and after today it has: as far back as People reads
    /// a calendar, and further ahead than it does.
    static let before = 4 * 366, after = 60

    public enum Repeats: String, Codable, Sendable { case daily, weekday, weekly, monthly, yearly, other }

    public struct Person: Codable, Sendable, Equatable {
        public var name: String
        public var email: String?
        /// `person:…`, or ``Guest/nobody`` when the person said that it's nobody
        /// they know.
        public var person: String?
        public var answer: Guest.Answer?
    }

    /// One time that something is on. A series has one for each of its days.
    public struct Item: Codable, Sendable, Equatable {
        /// The same for all days of a series, and after it moved.
        public var event: String
        /// For a series: the day the rule has it on, also after that one moved.
        public var day: Day?
        /// What calendar files and other calendars call it.
        public var uid: String
        public var title: String
        public var place: String?
        public var start: Date
        public var end: Date
        public var firstDay: Day
        public var lastDay: Day
        public var isAllDay: Bool
        public var repeats: Repeats?
        public var guests: [Person]
    }

    public var version: Int
    public var madeAt: Date
    /// It has every event of these days, so one that isn't there is gone.
    public var from: Day
    public var to: Day
    public var events: [Item]

    /// Everything but what was called off or turned down. The person's notes
    /// stay here.
    public init(_ agenda: Agenda, now: Date, zone: TimeZone) {
        let today = Day(now, in: zone)
        (version, madeAt, from, to) = (Self.version, now, today - Self.before, today + Self.after)
        events = agenda.occurrences(in: from...to, zone: zone).compactMap { occurrence in
            guard !occurrence.isCancelled, occurrence.myAnswer != .no, let event = occurrence.event.flatMap({ agenda.events[$0] }) else { return nil }
            let content = occurrence.content
            return Item(
                event: event.id, day: event.isRepeating ? occurrence.day : nil, uid: event.uid, title: content.title.filled ?? Phrases.title(content), place: content.place.filled,
                start: occurrence.interval.start, end: occurrence.interval.end, firstDay: occurrence.days.lowerBound, lastDay: occurrence.days.upperBound, isAllDay: occurrence.isAllDay,
                repeats: event.isRepeating ? Repeats(event.content.rule) : nil,
                guests: content.guests.map { Person(name: $0.name, email: $0.email, person: Self.person(of: $0, in: event), answer: $0.answer) })
        }
    }

    /// An ID of Contacts means nothing to People. Whoever sent an invitation is
    /// marked as nobody by the agenda, not by the person.
    private static func person(of guest: Guest, in event: Event) -> String? {
        guard let person = guest.person else { return nil }
        if person == Guest.nobody { return event.organizer.map { $0.email == guest.email } ?? false ? nil : person }
        return person.hasPrefix("person:") ? person : nil
    }

    /// Whether People would read the same in both. The moment they were made
    /// doesn't count.
    public func says(_ other: EventsSnapshot) -> Bool { (from, to) == (other.from, other.to) && events == other.events }
}

extension EventsSnapshot.Repeats {
    init(_ rule: Rule?) {
        guard let rule, rule.interval == 1 else { self = .other; return }
        self = switch rule.frequency {
        case .daily: .daily
        case .weekly: rule.weekdays.count > 1 ? .weekly : .weekday
        case .monthly: .monthly
        case .yearly: .yearly
        }
    }
}
