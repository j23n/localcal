import CalendarCore
import EventKit
import SwiftUI

/// The calendars that are on this device already, such as from an account. The
/// app shows them beside its own and copies nothing.
@Observable
final class DeviceCalendars {
    struct Info: Identifiable, Hashable {
        let id: String
        let name: String
        let account: String
        /// Which of the theme's colors is closest to its own.
        let color: Int?
    }

    enum Access { case notAsked, allowed, denied }

    private(set) var permission = Access.notAsked
    private(set) var calendars: [Info] = []
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored let store = EKEventStore()
    @ObservationIgnored private var following: Task<Void, Never>?
    private let defaults: UserDefaults
    /// Made-up events, in the demo.
    private let demo: [Occurrence]?

    init(defaults: UserDefaults, demo: [Occurrence]? = nil) {
        (self.defaults, self.demo) = (defaults, demo)
        hidden = Set(defaults.stringArray(forKey: "hiddenDeviceCalendars") ?? [])
        if demo != nil {
            (permission, calendars) = (.allowed, [Info(id: "work", name: "Work", account: "Exchange", color: 3), Info(id: "holidays", name: "Holidays", account: "Subscribed", color: 1)])
            return
        }
        readAccess()
        readCalendars()
        following = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged) { self?.refresh() }
        }
    }

    private func readAccess() {
        permission = switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func ask() async {
        guard demo == nil else { return }
        _ = try? await store.requestFullAccessToEvents()
        refresh()
    }

    func refresh() {
        guard demo == nil else { return }
        readAccess()
        readCalendars()
        onChange?()
    }

    private func readCalendars() {
        calendars = permission == .allowed ? store.calendars(for: .event).map { Info(id: $0.calendarIdentifier, name: $0.title, account: $0.source?.title ?? "", color: Self.color($0.cgColor)) }.sorted { ($0.account, $0.name) < ($1.account, $1.name) } : []
    }

    /// Those that the person doesn't want to see here.
    var hidden: Set<String> { didSet { defaults.set(hidden.sorted(), forKey: "hiddenDeviceCalendars"); onChange?() } }

    func name(of calendar: String) -> String { calendars.first { $0.id == calendar }?.name ?? "Another calendar" }

    func color(of calendar: String) -> Int? { calendars.first { $0.id == calendar }?.color }

    private static func color(_ color: CGColor?) -> Int? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let parts = color?.converted(to: space, intent: .defaultIntent, options: nil)?.components, parts.count >= 3 else { return nil }
        return CalendarColor.nearest(red: parts[0], green: parts[1], blue: parts[2])
    }

    // MARK: Events

    func occurrences(in range: ClosedRange<Day>, zone: TimeZone) -> [Occurrence] {
        if let demo { return demo.filter { $0.days.overlaps(range) } }
        guard permission == .allowed else { return [] }
        let hidden = hidden, shown = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        guard !shown.isEmpty else { return [] }
        let start = LocalTime(day: range.lowerBound, second: 0).date(in: zone), end = LocalTime(day: range.upperBound + 1, second: 0).date(in: zone)
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: shown)).compactMap { occurrence($0, zone: zone) }.filter { $0.days.overlaps(range) }
    }

    private func occurrence(_ event: EKEvent, zone: TimeZone) -> Occurrence? {
        guard let id = event.eventIdentifier, let calendar = event.calendar, let start = event.startDate, let end = event.endDate else { return nil }
        let when: When
        if event.isAllDay {
            let first = Day(start, in: zone)
            // It ends in the last second of its last day, or at the midnight after it.
            when = .allDay(start: first, days: max(1, Day(end.addingTimeInterval(-1), in: zone) - first + 1))
        } else { when = .time(start, end, in: event.timeZone ?? zone) }
        var content = Content(title: event.title ?? "", when: when)
        content.place = event.location ?? ""
        if let point = event.structuredLocation?.geoLocation?.coordinate, !content.place.isEmpty { content.spot = Spot(latitude: point.latitude, longitude: point.longitude) }
        content.link = event.url?.absoluteString ?? ""
        content.guests = (event.attendees ?? []).filter { !$0.isCurrentUser && $0.participantType != .room && $0.participantType != .resource }.map { person in
            let email = Guest.address(person.url.absoluteString.removingPercentEncoding ?? "")
            let answer: Guest.Answer? = switch person.participantStatus { case .accepted: .yes; case .declined: .no; case .tentative: .maybe; default: nil }
            return Guest(name: person.name ?? email ?? "Someone", email: email, answer: answer)
        }
        var occurrence = Occurrence(origin: .device(event: id, calendar: calendar.calendarIdentifier), content: content, isRepeating: event.hasRecurrenceRules, in: zone)
        occurrence.isCancelled = event.status == .canceled
        return occurrence
    }

    /// The event itself, for Apple's own page about it.
    func event(_ occurrence: Occurrence) -> EKEvent? {
        guard demo == nil, case let .device(id, _) = occurrence.origin else { return nil }
        let day = DateInterval(start: occurrence.interval.start.addingTimeInterval(-60), end: max(occurrence.interval.end, occurrence.interval.start.addingTimeInterval(60)))
        return store.events(matching: store.predicateForEvents(withStart: day.start, end: day.end, calendars: nil)).first { $0.eventIdentifier == id && $0.startDate == occurrence.interval.start } ?? store.event(withIdentifier: id)
    }

    /// What the event is called on all of the person's devices.
    func sharedID(_ occurrence: Occurrence) -> String? {
        guard case let .device(id, _) = occurrence.origin else { return nil }
        return demo != nil ? id : event(occurrence)?.calendarItemExternalIdentifier
    }
}
