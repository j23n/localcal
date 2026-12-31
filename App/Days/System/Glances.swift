import CalendarCore
import CalendarShare
import CoreSpotlight
import WidgetKit

/// Leaves the next two weeks for the widgets.
enum Glances {
    private static var last: Glance?

    static func publish(_ glance: Glance) {
        // The time it was made doesn't count.
        if let last, last.items == glance.items, last.birthdays == glance.birthdays { return }
        do {
            guard let file = try SharePlace.widgets?.fileOrMake(Glance.fileName) else { return }
            try file.write(glance)
            last = glance
            WidgetCenter.shared.reloadAllTimelines()
        } catch { AppModel.log.error("The widgets didn’t get their events: \(String(describing: type(of: error)), privacy: .public)") }
    }
}

/// Leaves the events for the People app, or takes them away again.
enum PeopleEvents {
    private static var last: EventsSnapshot?

    /// - Parameter agenda: `nil` when the person doesn't share them.
    static func publish(_ agenda: Agenda?, now: Date, zone: TimeZone) async {
        do { last = try await write(agenda, unless: last, now: now, zone: zone) } catch {
            last = nil
            AppModel.log.error("People didn’t get the events: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// Four years of events take a moment, so this isn't on the main actor.
    @concurrent private static func write(_ agenda: Agenda?, unless last: EventsSnapshot?, now: Date, zone: TimeZone) async throws -> EventsSnapshot? {
        guard let place = SharePlace.events else { return nil }
        guard let agenda else {
            try place.file(EventsSnapshot.fileName)?.remove()
            return nil
        }
        let new = EventsSnapshot(agenda, now: now, zone: zone)
        if let last, last.says(new) { return last }
        try place.fileOrMake(EventsSnapshot.fileName).write(new)
        return new
    }
}

/// Finds events in the system's search. The index stays on the device.
enum Search {
    private static var last: Set<Occurrence> = []

    static func index(_ occurrences: [Occurrence]) async {
        // Of a series, only the next one.
        var seen: Set<String> = []
        let next = Set(occurrences.filter { !$0.isCancelled && seen.insert($0.event ?? $0.id).inserted })
        guard next != last else { return }
        let items = next.map { occurrence in
            let about = CSSearchableItemAttributeSet(contentType: .calendarEvent)
            about.title = Phrases.title(occurrence.content)
            about.startDate = occurrence.interval.start
            about.endDate = occurrence.interval.end
            about.allDay = occurrence.isAllDay as NSNumber
            about.namedLocation = occurrence.content.place.filled
            about.contentDescription = occurrence.content.place.filled
            return CSSearchableItem(uniqueIdentifier: occurrence.id, domainIdentifier: "events", attributeSet: about)
        }
        let index = CSSearchableIndex.default()
        do {
            try await index.deleteSearchableItems(withDomainIdentifiers: ["events"])
            try await index.indexSearchableItems(items)
            last = next
        } catch { AppModel.log.error("Couldn’t update the search: \(String(describing: type(of: error)), privacy: .public)") }
    }
}
