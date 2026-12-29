import CalendarCore
import Foundation

/// What the widgets show: the next two weeks. The app writes it, because only
/// one process at a time can open the library.
public struct Glance: Codable, Sendable, Equatable {
    public static let fileName = "glance-1.sealed"
    public static let days = 14

    public struct Item: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
        public var place: String?
        public var start: Date
        public var end: Date
        public var firstDay: Day
        public var lastDay: Day
        public var isAllDay: Bool
        /// Which of the theme's colors. `nil` for an event of another app.
        public var color: Int?

        public init(id: String, title: String, place: String?, start: Date, end: Date, firstDay: Day, lastDay: Day, isAllDay: Bool, color: Int?) {
            (self.id, self.title, self.place, self.start, self.end) = (id, title, place, start, end)
            (self.firstDay, self.lastDay, self.isAllDay, self.color) = (firstDay, lastDay, isAllDay, color)
        }
    }

    public struct Birthday: Codable, Sendable, Equatable {
        public var day: Day
        public var name: String
        public init(day: Day, name: String) { (self.day, self.name) = (day, name) }
    }

    public var madeAt: Date
    public var items: [Item]
    public var birthdays: [Birthday]

    public init(madeAt: Date, items: [Item], birthdays: [Birthday]) { (self.madeAt, self.items, self.birthdays) = (madeAt, items, birthdays) }

    public init(_ occurrences: [Occurrence], birthdays: [Birthday], madeAt: Date, color: (Occurrence) -> Int?) {
        self.init(madeAt: madeAt, items: occurrences.filter { !$0.isCancelled && $0.myAnswer != .no }.map { occurrence in
            Item(id: occurrence.id, title: Phrases.title(occurrence.content), place: occurrence.content.place.filled,
                 start: occurrence.interval.start, end: occurrence.interval.end, firstDay: occurrence.days.lowerBound, lastDay: occurrence.days.upperBound, isAllDay: occurrence.isAllDay, color: color(occurrence))
        }, birthdays: birthdays)
    }

    /// What is left of a day, from a moment on.
    public func left(at now: Date, zone: TimeZone) -> [Item] {
        let today = Day(now, in: zone)
        return items.filter { $0.firstDay <= today && $0.lastDay >= today && ($0.isAllDay || $0.end > now || $0.start >= now) }
    }

    /// What comes next, also after today.
    public func next(at now: Date) -> Item? { items.filter { !$0.isAllDay && $0.start > now }.min { ($0.start, $0.id) < ($1.start, $1.id) } }

    /// The moments when a widget has to show something else until the end of the
    /// next day.
    public func changes(after now: Date, zone: TimeZone) -> [Date] {
        let today = Day(now, in: zone), midnight = LocalTime(day: today + 1, second: 0).date(in: zone), end = LocalTime(day: today + 2, second: 0).date(in: zone)
        return Set(items.filter { !$0.isAllDay }.flatMap { [$0.start, $0.end] } + [midnight]).filter { $0 > now && $0 < end }.sorted()
    }
}
