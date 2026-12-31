import Automerge
import CalendarCore
import Foundation
import SyncKit

/// Everything that is in the library, as the screens show it.
public struct LibraryState: Sendable {
    public var agenda = Agenda([])
    /// In the person's order. The first one is always there.
    public var calendars: [CalendarInfo] = [.first]
    /// The person's notes about events of other apps, by the event's ID there.
    public var marks: [String: Mark] = [:]
    public var preferences = Preferences()
    /// Goes up with every change.
    public var version = 0

    public init() {}

    public func calendar(_ id: String) -> CalendarInfo { calendars.first { $0.id == id } ?? calendars[0] }
}

/// What the person wrote about an event that is in another app's calendar. It
/// stays in this library, and the event doesn't change.
public struct Mark: Hashable, Sendable {
    public let event: String
    public var notes: String
}

/// Settings that all devices share.
public struct Preferences: Hashable, Sendable {
    /// Who invitations come from.
    public var name = ""
    public var email = ""
    /// Minutes before a new event starts. `nil` for no alert.
    public var alert: Int? = 15
    public var allDayAlert: Int?
    /// Minutes.
    public var length = 60

    public init() {}

    init(_ fields: Fields) {
        name = fields["name"] ?? ""
        email = fields["email"] ?? ""
        if let text = fields["alert"] { alert = Int(text) }
        allDayAlert = fields["allDayAlert"].flatMap { Int($0) }
        length = fields["length"].flatMap { Int($0) }.map { max(5, min(1440, $0)) } ?? 60
    }

    var fields: [String: String] { ["name": name, "email": email, "alert": alert.map(String.init) ?? "none", "allDayAlert": allDayAlert.map(String.init) ?? "none", "length": String(length)] }

    public var sender: CalendarFile.Sender? { Guest.address(email).map { .init(name: name.filled ?? $0, email: $0) } }
}

/// The person's calendar on this device. SyncKit holds it, encrypted, and syncs
/// it once that is on. Everything works without a connection.
public actor CalendarLibrary {
    public let engine: SyncEngine
    public nonisolated let place: SyncPlace
    private let clock: @Sendable () -> Date
    private var events: [String: Event] = [:]
    private var calendars: [String: CalendarInfo] = [:]
    private var marks: [SyncKit.EntityID: Mark] = [:]
    private var gone: Set<SyncKit.EntityID> = []
    private var preferences = Preferences()
    private var version = 0
    private var listeners: [UUID: AsyncStream<LibraryState>.Continuation] = [:]

    /// - Parameters:
    ///   - app: the ``SyncApp``'s ID, which never changes.
    ///   - folder: SyncKit's own copy, encrypted. Only this app opens it.
    public init(app: String, folder: URL, place: SyncPlace, secrets: any SecretStore, deviceName: String, deviceKind: String, clock: @escaping @Sendable () -> Date = { Date() }) throws {
        engine = try SyncEngine(app: .days(id: app), folder: folder, store: place.objects, secrets: secrets, deviceName: deviceName, deviceKind: deviceKind)
        (self.place, self.clock) = (place, clock)
    }

    /// Moves a copy that can't be opened out of the way, and keeps it.
    public static func setAside(_ folder: URL, now: Date) throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.moveItem(at: folder, to: folder.deletingLastPathComponent().appending(path: "unreadable-\(Int(now.timeIntervalSince1970))"))
    }

    // MARK: Reading

    /// Reads the library, and again after another device's changes.
    public func load() async throws {
        let ids = try await engine.entities(), all = try await engine.readAll(ids) { id, document in try Item(id, EntityDocument.read(document)) }
        (events, calendars, marks, gone, preferences) = ([:], [:], [:], [], Preferences())
        for (id, item) in zip(ids, all) { put(item, at: id) }
        let report = try await engine.unhandledChanges()
        try await engine.handled(report)
        publish()
    }

    public var isEmpty: Bool { events.isEmpty && marks.isEmpty }

    /// Reads these again after an edit or a sync.
    func refresh(_ ids: Set<SyncKit.EntityID>) async throws {
        guard !ids.isEmpty else { return }
        for id in ids { put(try await engine.read(id) { try Item(id, EntityDocument.read($0)) }, at: id) }
        publish()
    }

    private enum Item: Sendable {
        case event(Event), calendar(CalendarInfo), mark(Mark), gone, preferences(Preferences), unknown

        init(_ id: SyncKit.EntityID, _ content: (fields: Fields, others: [String: [String]])) {
            let fields = content.fields
            switch id.kind {
            // One without a time was made by a newer version of the app.
            case Kind.event: self = Event(id: id.description, own: fields, others: content.others).map(Item.event) ?? .unknown
            case Kind.calendar: self = .calendar(CalendarInfo(id: id.description, name: fields["name"]?.filled ?? CalendarInfo.first.name, color: fields["color"].flatMap { Int($0) }, order: fields["order"].flatMap { Double($0) } ?? 0))
            case Kind.mark: self = fields["event"].map { .mark(Mark(event: $0, notes: fields[Field.notes] ?? "")) } ?? .unknown
            case Kind.gone: self = .gone
            case Kind.setting: self = .preferences(Preferences(fields))
            default: self = .unknown
            }
        }
    }

    private func put(_ item: Item?, at id: SyncKit.EntityID) {
        switch item {
        case let .event(event): events[id.description] = event
        case let .calendar(calendar): calendars[id.description] = calendar
        case let .mark(mark): marks[id] = mark
        case .gone: gone.insert(id)
        case let .preferences(new): preferences = new
        case .unknown, nil:
            events[id.description] = nil
            calendars[id.description] = nil
            marks[id] = nil
            gone.remove(id)
        }
    }

    public var state: LibraryState {
        var state = LibraryState()
        state.agenda = Agenda(Array(events.values), me: preferences.email)
        var all = calendars
        if all[CalendarInfo.first.id] == nil { all[CalendarInfo.first.id] = .first }
        // The first calendar leads, so that something always does.
        state.calendars = all.values.sorted { ($0.id == CalendarInfo.first.id ? 0 : 1, $0.order, $0.name, $0.id) < ($1.id == CalendarInfo.first.id ? 0 : 1, $1.order, $1.name, $1.id) }
        state.marks = Dictionary(marks.values.map { ($0.event, $0) }, uniquingKeysWith: { a, _ in a })
        state.preferences = preferences
        state.version = version
        return state
    }

    private func publish() {
        version += 1
        guard !listeners.isEmpty else { return }
        let state = state
        for listener in listeners.values { listener.yield(state) }
    }

    /// The library now, and after every change.
    public func states() -> AsyncStream<LibraryState> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { listener in
            listeners[id] = listener
            listener.onTermination = { [weak self] _ in Task { await self?.stop(id) } }
            listener.yield(state)
        }
    }

    private func stop(_ id: UUID) { listeners[id] = nil }

    // MARK: Editing

    public enum Problem: Error, Equatable { case isGone }

    private typealias Change = (id: SyncKit.EntityID, change: @Sendable (Document) throws -> Void)

    private func change(_ id: SyncKit.EntityID, _ edits: [String: String?], was: String = "") -> Change {
        (id, { try EntityDocument.write(edits, was: was, to: $0) })
    }

    private func run(_ changes: [Change], deleting deleted: [SyncKit.EntityID] = []) async throws {
        guard !changes.isEmpty || !deleted.isEmpty else { return }
        try await engine.edit(changes.map { (id: $0.id, change: $0.change) }, deleting: deleted)
        try await refresh(Set(changes.map(\.id) + deleted))
    }

    private func entity(_ id: String) throws -> SyncKit.EntityID {
        guard let entity = SyncKit.EntityID(id) else { throw Problem.isGone }
        return entity
    }

    /// Saves new events, and what others say from now on: all of it or nothing.
    ///
    /// - Parameter from: how the edited events were when the person began, so
    ///   that notes that another device changed meanwhile keep both.
    public func save(new: [Event] = [], edits: [String: [String: String?]] = [:], from: [Event] = []) async throws {
        let before = Dictionary(from.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var changes: [Change] = [], back: [SyncKit.EntityID] = []
        for event in new {
            let id = try entity(event.id)
            changes.append(change(id, event.own.mapValues { $0 }))
            let gone = Self.gone(id)
            if self.gone.contains(gone) { back.append(gone) }
        }
        for (id, edits) in edits where !edits.isEmpty {
            // It may have been deleted on another device while the person edited it.
            guard let known = events[id] else { throw Problem.isGone }
            changes.append(change(try entity(id), edits, was: (before[id] ?? known).content.notes))
        }
        try await run(changes, deleting: back)
    }

    /// Deletes events, and what was joined into them.
    public func delete(_ ids: [String]) async throws {
        let all = Set(ids).union(events.values.filter { $0.joined.map(ids.contains) ?? false }.map(\.id)).filter { events[$0] != nil }
        let entities = try all.map(entity)
        // An event from a file could come back with the next import.
        let notes = entities.filter { !$0.isRandom }.map { change(Self.gone($0), ["at": String(Int(clock().timeIntervalSince1970))]) }
        try await run(notes, deleting: entities)
    }

    /// Takes a deletion back. SyncKit erases what had a random name, so that gets
    /// another one.
    public func restore(_ events: [Event]) async throws {
        try await save(new: events.compactMap { event in event.isFromFile ? event : Event(id: "event:" + UUID().uuidString.lowercased(), own: event.own) })
    }

    private static func gone(_ id: SyncKit.EntityID) -> SyncKit.EntityID { NaturalKey.known(Kind.gone, id.name) }

    public func save(_ calendar: CalendarInfo) async throws {
        try await run([change(try entity(calendar.id), ["name": calendar.name, "color": calendar.color.map(String.init), "order": String(calendar.order)])])
    }

    /// Its events go to the first calendar.
    public func deleteCalendar(_ id: String) async throws {
        guard id != CalendarInfo.first.id else { return }
        let moved = try events.values.filter { $0.content.calendar == id }.map { change(try entity($0.id), [Field.calendar: CalendarInfo.first.id]) }
        try await run(moved, deleting: [try entity(id)])
    }

    public func save(_ new: Preferences) async throws {
        let old = preferences.fields, edits = new.fields.filter { old[$0.key] != $0.value }
        try await run(edits.isEmpty ? [] : [change(NaturalKey.known(Kind.setting, "app"), edits.mapValues { $0 })])
    }

    /// - Parameter event: what the other app calls it on every device.
    public func mark(_ event: String, notes: String, was: String = "") async throws {
        let id = NaturalKey.id(Kind.mark, event)
        if notes.filled == nil { return try await run([], deleting: marks[id] == nil ? [] : [id]) }
        try await run([change(id, ["event": event, Field.notes: notes], was: marks[id] == nil ? "" : was)])
    }

    /// Makes one event of two. The other stays, hidden, so that this can be taken
    /// back.
    public func join(_ other: String, into kept: String) async throws {
        guard let a = events[kept], let b = events[other] else { throw Problem.isGone }
        try await save(edits: [kept: Question.joining(b, into: a), other: [Field.joined: kept]], from: [a, b])
    }

    // MARK: Files

    /// What a file would change.
    public struct ImportPlan: Sendable {
        public var new: [CalendarFile.Entry] = []
        /// Newer versions of events that are there.
        public var updates: [CalendarFile.Entry] = []
        /// The person deleted these.
        public var deleted: [CalendarFile.Entry] = []
        public var alreadyThere: [CalendarFile.Entry] = []
        public var isEmpty: Bool { new.isEmpty && updates.isEmpty && deleted.isEmpty }
    }

    static func id(ofUID uid: String) -> SyncKit.EntityID { NaturalKey.id(Kind.event, uid) }

    /// The event of the library that a file means.
    public func event(withUID uid: String) -> Event? {
        // One that this app exported or sent.
        if uid.hasSuffix("@days"), let own = events["event:" + uid.dropLast("@days".count)] { return own }
        return events[Self.id(ofUID: uid).description]
    }

    public func plan(_ file: CalendarFile) -> ImportPlan {
        var plan = ImportPlan()
        for entry in file.entries {
            if let known = event(withUID: entry.uid) {
                let old = known[Field.source].flatMap(CalendarFile.entry(ofSource:))
                // A file never changes what the person entered themselves.
                if let old, known.isFromFile, entry.isNewer(than: old), entry.sequence >= known.sequence { plan.updates.append(entry) } else { plan.alreadyThere.append(entry) }
            } else if entry.isCancelled || file.method == .cancel { plan.alreadyThere.append(entry) } else if gone.contains(Self.gone(Self.id(ofUID: entry.uid))) { plan.deleted.append(entry) } else { plan.new.append(entry) }
        }
        return plan
    }

    /// Puts events of a file into the library. What the person changed in one
    /// that is there stays, except for its time: that one is the file's.
    public func add(_ entries: [CalendarFile.Entry], to calendar: String? = nil) async throws {
        var changes: [Change] = [], back: [SyncKit.EntityID] = []
        for entry in entries {
            if let known = event(withUID: entry.uid) {
                changes.append(change(try entity(known.id), entry.onlyDays.isEmpty ? Self.replacing(known, with: entry) : Self.changing(known, with: entry)))
                continue
            }
            let id = Self.id(ofUID: entry.uid)
            var fields: [String: String?] = [Field.source: entry.source]
            fields[Field.calendar] = calendar
            if gone.contains(Self.gone(id)) { back.append(Self.gone(id)) }
            changes.append((id, { [fields] document in
                // One that was deleted comes back with what it held.
                var edits = fields
                for key in try EntityDocument.read(document).fields.keys where edits[key] == nil { edits[key] = .some(nil) }
                try EntityDocument.write(edits, to: document)
            }))
        }
        // SyncKit takes many at once, but one that is too large stops them all.
        for start in stride(from: 0, to: changes.count, by: 500) { try await engine.edit(changes[start..<min(start + 500, changes.count)].map { (id: $0.id, change: $0.change) }) }
        for id in back { try await engine.delete(id) }
        try await refresh(Set(changes.map(\.id) + back))
    }

    private static func replacing(_ known: Event, with entry: CalendarFile.Entry) -> [String: String?] {
        var edits: [String: String?] = [Field.source: entry.source]
        for key in known.own.keys where [Field.when, Field.repeats, Field.sequence, Field.status].contains(key) || ["skip.", "extra.", "change."].contains(where: { key.hasPrefix($0) }) { edits[key] = .some(nil) }
        return edits
    }

    /// An update to some days of a series.
    private static func changing(_ known: Event, with entry: CalendarFile.Entry) -> [String: String?] {
        var edits: [String: String?] = [Field.sequence: String(max(entry.sequence, known.sequence))]
        guard let day = entry.onlyDays.first, entry.onlyDays.count == 1 else { return edits }
        for key in [Field.when, Field.title, Field.place, Field.spot, Field.status, Field.fileNotes] {
            if let value = entry.fields[key] { edits[Field.change(day, key)] = value }
        }
        return edits
    }

    /// Takes an invitation back that its sender cancelled.
    public func cancel(_ entry: CalendarFile.Entry) async throws {
        guard let known = event(withUID: entry.uid), known.isFromFile, entry.sequence >= known.sequence else { return }
        let days = entry.onlyDays.map { (Field.change($0, Field.status), Optional("CANCELLED")) }
        try await save(edits: [known.id: Dictionary(days.isEmpty ? [(Field.status, "CANCELLED")] : days, uniquingKeysWith: { a, _ in a })])
    }

    /// Notes a guest's answer. `nil` when no event or no guest fits.
    public func take(_ reply: CalendarFile.Reply) async throws -> (event: Event, guest: Guest, isOutdated: Bool)? {
        guard let event = event(withUID: reply.uid) else { return nil }
        let day = reply.day.flatMap { event.isRepeating && event.has($0) ? $0 : nil }
        var content = day.map { event.content(on: $0) } ?? event.content
        guard let index = content.guests.firstIndex(where: { $0.email == reply.email }) else { return nil }
        content.guests[index].answer = reply.answer
        try await save(edits: [event.id: event.edits(to: content, on: day)], from: [event])
        return (event, content.guests[index], reply.sequence < event.sequence)
    }

    /// Notes that guests have the event as it is now.
    public func sent(_ id: String, to guests: Set<String>, on day: Day? = nil) async throws {
        guard let event = events[id] else { throw Problem.isGone }
        var content = day.map { event.content(on: $0) } ?? event.content
        for index in content.guests.indices where guests.contains(content.guests[index].id) { content.guests[index].asked = event.sequence }
        try await save(edits: [id: event.edits(to: content, on: day)], from: [event])
    }

    /// Everything as one iCalendar file.
    public func export() -> Data { CalendarFile.export(events.values.filter { $0.joined == nil }.sorted { ($0.content.when.day, $0.id) < ($1.content.when.day, $1.id) }, name: "Days", now: clock()) }

    func title(of id: SyncKit.EntityID) async -> String? {
        if let event = events[id.description] { return event.content.title.filled ?? "An event" }
        if let calendar = calendars[id.description] { return calendar.name }
        return marks[id] == nil ? nil : "Your notes about an event"
    }

    var counts: (events: Int, calendars: Int) { (events.count, max(1, calendars.count)) }
}
