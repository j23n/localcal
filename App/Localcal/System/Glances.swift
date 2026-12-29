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
