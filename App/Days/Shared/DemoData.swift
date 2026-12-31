#if DEBUG
import CalendarCore
import CalendarLibrary
import Foundation
import SwiftUI
import SyncKit

/// Made-up people and events for trying the app and taking pictures. Start the
/// app with `-demo`. Nothing is read, kept or sent.
enum DemoData {
    nonisolated static let zone = TimeZone(identifier: "America/New_York") ?? .gmt
    nonisolated static let now = LocalTime(day: today, hour: 10, minute: 6).date(in: zone)
    private nonisolated static let today = day("2026-12-22")

    private nonisolated static func day(_ text: String) -> Day { Day(text) ?? Day(number: 0) }

    // These IDs give everyone the color they have in the design.
    static let people: [KnownPerson] = [
        KnownPerson(id: "person:ines-1000", name: "Ines Cardoso", emails: ["ines@example.com"], detail: "Friend from school", birthday: Birthday(month: 1, day: 3), circle: "Inner circle", note: "Starts the new job in February. Wants a second opinion on the contract.", photo: "ines"),
        KnownPerson(id: "person:owen-10", name: "Owen Achebe", emails: ["owen@example.com"], detail: "Hiking group", circle: "Close friends", dueSince: now.addingTimeInterval(-3 * 86400), note: "The bakery has been open since September.", photo: "owen"),
        KnownPerson(id: "person:jonas-10", name: "Jonas Moreau", emails: ["jonas@example.com"], detail: "14 Garden Row", birthday: Birthday(year: 1986, month: 12, day: 23), circle: "Inner circle"),
        KnownPerson(id: "person:mara-2000", name: "Mara Lindqvist", emails: ["mara@example.com"], detail: "Sister", birthday: Birthday(year: 1990, month: 12, day: 27), circle: "Family"),
        KnownPerson(id: "person:elise-9000", name: "Elise Fournier", emails: ["elise@example.com"], detail: "Neighbor"),
        KnownPerson(id: "person:priya", name: "Priya Raman", emails: ["priya@example.com"], detail: "Kestrel Studio", photo: "priya"),
        KnownPerson(id: "person:hanna", name: "Hanna Virtanen", detail: "Hiking group, met in September"),
    ] + [("Keller", "Works with Priya"), ("Sato", "Choir"), ("Brandt", "Book club"), ("Oliveira", "Neighbor of Mara"), ("Novak", "From the old office"), ("Lind", "Climbing"), ("Marsh", "Dentist"), ("Petrov", "School friend of Ines"), ("Akande", "Met at the harbor")].map { name, detail in
        KnownPerson(id: "person:hanna-\(name.lowercased())", name: "Hanna \(name)", emails: ["\(name.lowercased())@example.com"], detail: detail)
    }

    /// Drawn, so that no real face is in a picture.
    private static var photos: [String: Image] {
        func face(_ wall: Color, _ skin: Color, _ hair: Color, _ shirt: Color) -> Image {
            Image(size: CGSize(width: 128, height: 128)) { context in
                func oval(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ color: Color) { context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: width, height: height)), with: .color(color)) }
                context.fill(Path(CGRect(x: 0, y: 0, width: 128, height: 128)), with: .color(wall))
                oval(32, 18, 64, 72, hair)
                oval(16, 92, 96, 80, shirt)
                oval(40, 32, 48, 58, skin)
            }
        }
        return ["ines": face(.teal, .brown, .black, .orange), "owen": face(.gray, .orange, .brown, .blue), "priya": face(.yellow, .brown, .black, .purple)]
    }

    private static func person(_ name: String) -> Guest { people.first { $0.name.hasPrefix(name) }?.guest ?? Guest(name: name) }

    static func model() throws -> AppModel {
        let folder = URL.temporaryDirectory.appending(path: "demo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let library = try CalendarLibrary(app: "com.j23n.days.demo", folder: folder.appending(path: "sync"), place: .other(FolderObjectStore(folder: folder.appending(path: "store"))), secrets: DemoSecrets(),
                                          deviceName: AppModel.device, deviceKind: AppModel.device.lowercased(), clock: { now })
        let suite = "demo", defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return AppModel(library: library, defaults: defaults, device: DeviceCalendars(defaults: defaults, demo: others), people: PeopleModel(demo: people, photos: photos), isDemo: true)
    }

    /// What the calendars of the device have.
    private static var others: [Occurrence] {
        func occurrence(_ id: String, _ title: String, _ when: When, _ guests: [Guest] = [], calendar: String = "work") -> Occurrence {
            var content = Content(title: title, when: when)
            content.guests = guests
            return Occurrence(origin: .device(event: id, calendar: calendar), content: content, isRepeating: false, in: zone)
        }
        return [
            occurrence("design-review", "Design review", when("2026-12-22", 10.5, 1), [person("Priya"), Guest(name: "Tobias Reyes")]),
            occurrence("planning", "Planning", when("2026-12-17", 14, 1), [person("Priya")]),
            occurrence("christmas", "Christmas Day", .allDay(start: day("2026-12-25"), days: 1), calendar: "holidays"),
        ]
    }

    private static func when(_ date: String, _ hour: Double, _ hours: Double) -> When { .time(start: LocalTime(day: day(date), second: Int(hour * 3600)), length: Int(hours * 3600), zone: zone.identifier) }

    private static func event(_ id: String, _ title: String, _ when: When, _ guests: [Guest] = [], place: String = "", rule: Rule? = nil, notes: String = "", alerts: Set<Int> = [30], calendar: String = Content.firstCalendar, spot: Spot? = nil) -> Event {
        var content = Content(title: title, when: when)
        (content.calendar, content.spot) = (calendar, spot)
        (content.guests, content.place, content.rule, content.notes, content.alerts) = (guests, place, rule, notes, alerts)
        return Event.new(content, id: "event:" + id)
    }

    private static let lunch = "5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b911", brunch = "5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b912", choir = "5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b913"

    private static let club = CalendarInfo(id: "calendar:5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b930", name: "Clubs", color: 0, order: 1)

    private static var events: [Event] {
        let hanna = Guest(name: "Hanna")
        var asked = person("Owen")
        asked.asked = 0
        return [
            event(lunch, "Lunch", when("2026-12-22", 12.5, 1), [person("Ines")], place: "Café Linde", notes: "Bring the contract.", spot: Spot(latitude: 40.7359, longitude: -73.9911)),
            event("5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b921", "Coffee", when("2026-12-22", 15.5, 0.75), [hanna], place: "Harbor café"),
            event("5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b922", "Train", when("2026-12-22", 18, 1.5), [person("Mara")], place: "Central station"),
            event(choir, "Choir", when("2026-12-02", 17, 1.5), place: "Town hall", rule: Rule(.weekly), alerts: [60], calendar: club.id),
            event("5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b923", "Dinner at Jonas’s", when("2026-12-23", 19, 3), [person("Jonas")], place: "14 Garden Row"),
            event("5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b924", "Dinner at Jonas’s", when("2026-12-23", 19, 3), [person("Jonas")], notes: "Bring the sea chart."),
            event(brunch, "Brunch", when("2026-12-27", 11, 2), [person("Owen"), person("Hanna Virtanen")], calendar: club.id),
            event("5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b925", "Walk", when("2026-12-26", 11, 1.5), [person("Elise")]),
            event("5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b926", "Movie", when("2026-12-11", 20, 2), [person("Mara")], place: "Odeon"),
            event("5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b927", "Hike", .allDay(start: day("2026-12-05"), days: 2), [person("Owen"), person("Elise")], calendar: club.id),
            event("5d0a2c1e-7f43-4b7e-9a51-3c8e6f20b928", "Dentist", when("2026-12-15", 9, 0.5)),
        ]
    }

    /// Puts the events in, and opens what a picture asks for.
    static func fill(_ model: AppModel) async {
        do {
            try await model.library.save(club)
            try await model.library.save(new: events)
            var you = Preferences()
            (you.name, you.email) = ("Alex Example", "alex@example.com")
            if !UserDefaults.standard.bool(forKey: "nameless") { try await model.library.save(you) }
        } catch { model.fail(error) }
        await model.perform {}
        Task {
            // Once the first page is there.
            try? await Task.sleep(for: .milliseconds(700))
            show(UserDefaults.standard.string(forKey: "show") ?? "", in: model)
            // Tells Scripts/pictures.sh that everything is there.
            try? await Task.sleep(for: .milliseconds(1500))
            if let file = UserDefaults.standard.string(forKey: "ready") { try? Data().write(to: URL(filePath: file)) }
        }
    }

    private static func show(_ name: String, in model: AppModel) {
        func occurrence(_ id: String, _ date: String) -> Occurrence? { model.state.agenda.events["event:" + id].flatMap { model.state.agenda.occurrence(of: $0, on: day(date), zone: zone) } }
        func draft(_ id: String, _ date: String) -> Draft? { model.state.agenda.events["event:" + id].map { Draft(editing: $0, on: day(date), zone: zone) } }
        switch name {
        case "event": model.sheet = occurrence(lunch, "2026-12-22").map { .event($0) }
        case "series": model.sheet = occurrence(choir, "2026-12-23").map { .event($0) }
        case "device": model.sheet = others.first.map { .event($0) }
        case "new": model.newEvent(text: "Brunch with Hanna and Owen Sunday 11am-1pm")
        case "empty": model.newEvent()
        case "edit": model.sheet = draft(lunch, "2026-12-22").map { .draft($0) }
        case "repeat": model.sheet = draft(choir, "2026-12-23").map { .draft($0) }
        case "who": model.sheet = model.occurrences(on: today).first { $0.content.title == "Coffee" }.map { .who(Guest(name: "Hanna"), $0) }
        case "invite": model.sheet = .invite(event: "event:" + brunch, day: nil)
        case "questions": model.sheet = .questions
        case "settings": model.sheet = .settings
        case "search": model.sheet = .search
        case "setup": model.opening = .setup
        case "welcome": model.opening = .welcome
        case "import", "answer": open(name == "import" ? series : invitation, in: model)
        case let date where Day(date) != nil: model.day = day(date)
        default: break
        }
    }

    private static func open(_ text: String, in model: AppModel) {
        let url = URL.temporaryDirectory.appending(path: "Choir spring.ics")
        do {
            try Data(text.utf8).write(to: url)
            model.read(url)
        } catch { model.fail(error) }
    }

    private static let series = """
    BEGIN:VCALENDAR
    VERSION:2.0
    BEGIN:VEVENT
    UID:sectional@example.com
    SUMMARY:Sectional rehearsal
    DTSTART;TZID=America/New_York:20270111T180000
    DTEND;TZID=America/New_York:20270111T193000
    RRULE:FREQ=WEEKLY
    END:VEVENT
    BEGIN:VEVENT
    UID:weekend@example.com
    SUMMARY:Rehearsal weekend
    DTSTART;VALUE=DATE:20270206
    DTEND;VALUE=DATE:20270208
    END:VEVENT
    BEGIN:VEVENT
    UID:concert@example.com
    SUMMARY:Spring concert
    LOCATION:Town hall
    DTSTART;TZID=America/New_York:20270320T190000
    DTEND;TZID=America/New_York:20270320T210000
    END:VEVENT
    END:VCALENDAR
    """

    private static let invitation = """
    BEGIN:VCALENDAR
    VERSION:2.0
    METHOD:REQUEST
    BEGIN:VEVENT
    UID:workshop@example.com
    SEQUENCE:0
    SUMMARY:Design workshop
    LOCATION:Kestrel Studio
    ORGANIZER;CN=Priya Raman:mailto:priya@example.com
    ATTENDEE;CN=Alex Example:mailto:alex@example.com
    DTSTART;TZID=America/New_York:20270114T093000
    DTEND;TZID=America/New_York:20270114T120000
    END:VEVENT
    END:VCALENDAR
    """
}

private nonisolated final class DemoSecrets: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    func read(_ name: String) throws -> Data? { lock.withLock { values[name] } }
    func write(_ name: String, _ data: Data) throws { lock.withLock { values[name] = data } }
    func remove(_ name: String) throws { lock.withLock { values[name] = nil } }
}
#endif
