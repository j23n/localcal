import CalendarCore
import CalendarLibrary
import CalendarShare
import os
import SwiftUI
import SyncKit
import SyncKitUI

/// What the screens show, kept up to date with the library.
@Observable
final class AppModel {
    enum Opening { case loading, welcome, setup, app }

    /// What is on top of the day.
    enum Sheet: Identifiable {
        case event(Occurrence), draft(Draft), who(Guest, Occurrence), invite(event: String, day: Day?), file(OpenedFile), questions, settings, search

        var id: String {
            switch self {
            case let .event(occurrence): "event/" + occurrence.id
            case let .draft(draft): "draft/\(draft.id)"
            case let .who(guest, occurrence): "who/\(guest.id)/\(occurrence.id)"
            case let .invite(event, day): "invite/\(event)/\(day?.description ?? "")"
            case let .file(file): "file/\(file.id)"
            case .questions: "questions"
            case .settings: "settings"
            case .search: "search"
            }
        }
    }

    /// Something that was just done, and how to take it back.
    struct Undo: Identifiable {
        let id = UUID()
        let text: String
        let action: () async throws -> Void
    }

    nonisolated static let log = Logger(subsystem: "com.j23n.days", category: "app")

    let library: CalendarLibrary
    /// Runs sync, and has what SyncKit's screens show.
    let syncModel: SyncModel
    let device: DeviceCalendars
    let people: PeopleModel
    let isDemo: Bool
    private let defaults: UserDefaults

    var opening = Opening.loading
    private(set) var state = LibraryState()
    private(set) var directory = Directory()
    private(set) var questions: [Question] = [] { didSet { syncModel.appQuestions = conflicts } }
    /// Those that sync brought up. An event that was typed twice isn't one.
    var conflicts: Int { questions.count { if case .time = $0 { true } else { false } } }
    var day: Day { didSet { saved = nil } }
    /// The event that was just saved, for the day to show.
    private(set) var saved: Occurrence.ID?
    var sheet: Sheet?
    /// What came from outside while the person was writing. It shows once they're done.
    private var waiting: Sheet?
    /// The invite of the event that was just saved comes before it.
    private var isInviting = false
    var isImporting = false
    var undo: Undo?
    /// Set when something fails, and shown as an alert.
    var problem: String?
    /// Goes up every minute, for the line that says what time it is.
    private(set) var minute = 0
    private var cache: [Int: [Occurrence]] = [:]
    /// People the person doesn't want suggested today.
    private(set) var notNow: Set<String> = []
    private var publishing: Task<Void, Never>?
    private var sharing: Task<Void, Never>?
    /// Until then the library looks empty, and People would take that for deleted events.
    private var hasLoaded = false

    init(library: CalendarLibrary, defaults: UserDefaults, device: DeviceCalendars, people: PeopleModel, isDemo: Bool = false) {
        (self.library, self.defaults, self.device, self.people, self.isDemo) = (library, defaults, device, people, isDemo)
        #if DEBUG
        syncModel = SyncModel(library, defaults: defaults) { isDemo ? DemoData.now : Date() }
        day = Day(isDemo ? DemoData.now : Date(), in: isDemo ? DemoData.zone : .current)
        #else
        syncModel = SyncModel(library, defaults: defaults)
        day = Day(Date(), in: .current)
        #endif
    }

    // MARK: Now and here

    var now: Date {
        #if DEBUG
        if isDemo { return DemoData.now }
        #endif
        _ = minute
        return Date()
    }

    var zone: TimeZone {
        #if DEBUG
        if isDemo { return DemoData.zone }
        #endif
        return .current
    }

    var today: Day { Day(now, in: zone) }
    var phrases: Phrases { Phrases(now: now, zone: zone, locale: .current) }
    var weekStart: Weekday { Weekday(foundation: Calendar.current.firstWeekday) }

    static var isMac: Bool { device == "Mac" }

    /// "Mac", "iPhone" or "iPad"
    static var device: String {
        #if os(macOS)
        "Mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }

    // MARK: Opening

    /// - Parameter startsAgain: goes on after SyncKit's copy couldn't be read,
    ///   which stays beside the new one.
    static func make(startsAgain: Bool = false) throws -> AppModel {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") { return try DemoData.model() }
        #endif
        let bundle = Bundle.main.bundleIdentifier ?? "com.j23n.days"
        let secrets = KeychainSecretStore(service: bundle + ".sync", fallsBackToLoginKeychain: true)
        var folder = URL.applicationSupportDirectory.appending(path: bundle)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Without this device's keys the files are useless, so they stay out of backups.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let sync = folder.appending(path: "sync")
        if startsAgain { try CalendarLibrary.setAside(sync, now: Date()) }
        #if os(macOS)
        let name = Host.current().localizedName ?? "Mac"
        #else
        let name = UIDevice.current.name
        #endif
        var cloud: CloudKitObjectStore?
        // CloudKit stops an app that isn't signed for it.
        if let container = Bundle.main.object(forInfoDictionaryKey: "DaysCloudContainer") as? String, !container.isEmpty { cloud = CloudKitObjectStore(container: container, folder: sync, secrets: secrets) }
        let place = SyncPlace.make(cloud: cloud, folder: folder.appending(path: "service"), secrets: secrets, deviceName: name, defaults: .standard)
        // The ID goes into everything that syncs, so it isn't the bundle's:
        // a test build has another one of those.
        let library = try CalendarLibrary(app: "com.j23n.days", folder: sync, place: place, secrets: secrets, deviceName: name, deviceKind: device.lowercased())
        return AppModel(library: library, defaults: .standard, device: DeviceCalendars(defaults: .standard), people: PeopleModel())
    }

    /// Starts everything that runs on its own.
    func begin() {
        device.onChange = { [weak self] in self?.changed() }
        people.onChange = { [weak self] in self?.changed() }
        Task {
            do {
                try await library.load()
                hasLoaded = true
            } catch { fail(error) }
            state = await library.state
            #if DEBUG
            if isDemo { await DemoData.fill(self) }
            #endif
            await people.refresh()
            changed()
            if opening == .loading {
                let isNew = !defaults.bool(forKey: "hasOpened") && state.agenda.events.isEmpty, phase = await library.engine.phase
                opening = isNew && !isDemo && phase == .off ? .welcome : .app
            }
            if !isDemo { await startSync() }
            for await state in await library.states() {
                self.state = state
                changed()
            }
        }
        Task {
            while !Task.isCancelled {
                // To the next full minute.
                try? await Task.sleep(for: .seconds(60 - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)))
                minute += 1
            }
        }
    }

    private func startSync() async {
        await syncModel.start()
        guard let cloud = library.place.cloud else { return }
        try? await cloud.subscribe()
        #if os(macOS)
        NSApplication.shared.registerForRemoteNotifications()
        #else
        UIApplication.shared.registerForRemoteNotifications()
        #endif
    }

    func finishSetup() {
        defaults.set(true, forKey: "hasOpened")
        opening = .app
    }

    func setActive(_ isActive: Bool) {
        guard !isDemo else { return }
        syncModel.setActive(isActive)
        guard isActive else { return }
        device.refresh()
        Task { await people.refresh() }
        publish()
    }

    func syncAfterPush() async {
        await syncModel.syncWithFiles()
        // The alerts have to know about what came.
        state = await library.state
        changed()
        await publishing?.value
        await sharing?.value
    }

    /// Works out again what the screens show.
    private func changed() {
        cache = [:]
        state.agenda = state.agenda.naming(people.people)
        directory = Directory(people.people, source: people.source, events: state.agenda.shown)
        questions = Question.all(in: state.agenda, from: today)
        publish()
    }

    /// Alerts, widgets and search, a moment after the last change.
    private func publish() {
        guard !isDemo else { return }
        share()
        publishing?.cancel()
        publishing = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            let own = state.agenda.occurrences(in: (today - 1)...(today + 366), zone: zone)
            await Alerts.plan(own, now: Date(), phrases: phrases)
            let last = today + Glance.days
            let shown = occurrences(in: today...last), birthdays = directory.birthdays(in: today...last).map { Glance.Birthday(day: $0.day, name: $0.person.name) }
            Glances.publish(Glance(shown, birthdays: birthdays, madeAt: Date()) { color(of: $0) })
            await Search.index(own)
            #if os(iOS)
            await LockScreen.plan(showsOnLockScreen ? shown.filter { $0.event != nil } : [], now: Date()) { color(of: $0) }
            #endif
        }
    }

    /// The file for People. On its own, because the system's search can take
    /// minutes, and a file that the person took back has to go now.
    private func share() {
        let before = sharing
        before?.cancel()
        sharing = Task {
            // Two at once could leave the older file.
            await before?.value
            if sharesWithPeople { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled, hasLoaded || !sharesWithPeople else { return }
            await PeopleEvents.publish(sharesWithPeople ? state.agenda : nil, now: Date(), zone: zone)
        }
    }

    // MARK: Reading

    /// What is on, from the library and from the calendars on this device.
    func occurrences(on day: Day) -> [Occurrence] { month(of: day).filter { $0.days.contains(day) }.sorted(by: Occurrence.isBefore) }

    func occurrences(in range: ClosedRange<Day>) -> [Occurrence] {
        (state.agenda.occurrences(in: range, zone: zone, hiding: hidden) + device.occurrences(in: range, zone: zone)).sorted(by: Occurrence.isEarlier)
    }

    /// A whole month at once, because a day and its neighbors are asked for often.
    private func month(of day: Day) -> [Occurrence] {
        let first = day.firstOfMonth
        if let known = cache[first.number] { return known }
        let found = occurrences(in: first...(first.adding(months: 1) - 1))
        cache[first.number] = found
        return found
    }

    /// Calendars of the library that this device doesn't show.
    var hidden: Set<String> {
        get { Set(defaults.stringArray(forKey: "hiddenCalendars") ?? []) }
        set { defaults.set(newValue.sorted(), forKey: "hiddenCalendars"); changed() }
    }

    /// Whether People may read the events (docs/PEOPLE.md).
    var sharesWithPeople: Bool = UserDefaults.standard.bool(forKey: "sharesWithPeople") {
        didSet { defaults.set(sharesWithPeople, forKey: "sharesWithPeople"); publish() }
    }

    #if os(iOS)
    /// Whether the next event shows on the lock screen before it starts.
    var showsOnLockScreen: Bool = UserDefaults.standard.bool(forKey: "showsOnLockScreen") {
        didSet { defaults.set(showsOnLockScreen, forKey: "showsOnLockScreen"); publish() }
    }
    #endif

    /// The color of its calendar.
    func color(of occurrence: Occurrence) -> Int? {
        if case let .device(_, calendar) = occurrence.origin { return device.color(of: calendar) }
        return color(of: occurrence.content)
    }

    func color(of content: Content) -> Int? { state.calendar(content.calendar).color }

    func calendarName(of occurrence: Occurrence) -> String {
        if case let .device(_, calendar) = occurrence.origin { return device.name(of: calendar) }
        return state.calendar(occurrence.content.calendar).name
    }

    func event(_ occurrence: Occurrence) -> Event? { occurrence.event.flatMap { state.agenda.events[$0] } }

    /// The first free hour of today that suits seeing someone.
    var freeHour: Int? {
        let taken = DayLayout.places(occurrences(on: today), on: today, zone: zone), hour = LocalTime(now, in: zone).hour
        return [17, 18, 19, 16, 15, 12, 13, 14, 20].first { start in start > hour && !taken.contains { $0.start < Double(start + 1) * 60 && $0.end > Double(start) * 60 } }
    }

    /// Someone it's time to see, on a day without much in it.
    var suggestion: KnownPerson? {
        guard day == today, occurrences(on: day).count < 6 else { return nil }
        return directory.toSee(state.agenda, now: now, zone: zone, skipping: notNow)
    }

    /// Where the latest event with a map is. Places near it are likelier.
    var usualSpot: Spot? { state.agenda.shown.filter { $0.content.spot != nil }.max { ($0.content.when.day, $0.id) < ($1.content.when.day, $1.id) }?.content.spot }

    func skip(_ person: KnownPerson) { notNow.insert(person.id) }

    // MARK: Going places

    func goToToday() { day = today }
    func move(by days: Int) { day = day + days }

    func newEvent(on day: Day? = nil, at second: Int? = nil, with person: KnownPerson? = nil, text: String? = nil) {
        let preferences = state.preferences
        var draft = Draft(on: day ?? self.day, at: second, length: preferences.length, alert: preferences.alert, allDayAlert: preferences.allDayAlert, now: now, zone: zone)
        if let text { draft.type(text, now: now, isDayFirst: phrases.isDayFirst, directory: directory) }
        if let person { draft.add(person.guest) }
        sheet = .draft(draft)
    }

    private var isWriting: Bool { if case .draft = sheet { true } else { false } }

    private func show(_ new: Sheet) { if isWriting { waiting = new } else { sheet = new } }

    /// Once the sheet before has closed. One that is set earlier gets lost.
    func showWaiting() {
        guard !isInviting, sheet == nil, let next = waiting else { return }
        waiting = nil
        sheet = next
    }

    func open(_ url: URL) {
        if url.isFileURL { return read(url) }
        switch AppLink.read(url) {
        case .new: if !isWriting { newEvent() }
        case let .day(text): if let day = Day(text) { self.day = day; if !isWriting { sheet = nil } }
        case let .event(id): open(event: id)
        case nil: break
        }
    }

    /// Opens an occurrence by its ID, or an event.
    func open(event id: String) {
        Task {
            // The app may have been started for this.
            while opening == .loading { try? await Task.sleep(for: .milliseconds(50)) }
            let parts = id.split(separator: "/")
            if let last = parts.last, let day = Day(last), let event = state.agenda.events[parts.dropLast().joined(separator: "/")] { return open(event, on: day) }
            if let event = state.agenda.events[id] { return open(event, on: event.next(from: today) ?? event.content.when.day) }
            if let occurrence = occurrences(in: (today - 1)...(today + Glance.days)).first(where: { $0.id == id }) { open(occurrence) }
        }
    }

    func open(_ event: Event, on day: Day) { if let occurrence = state.agenda.occurrence(of: event, on: day, zone: zone) { open(occurrence) } }

    func open(_ occurrence: Occurrence) {
        if !occurrence.days.contains(day) { day = occurrence.days.lowerBound }
        show(.event(occurrence))
    }

    // MARK: Changing

    /// Runs an edit, and says so when it didn't work.
    @discardableResult
    func perform(_ work: () async throws -> Void) async -> Bool {
        do {
            try await work()
            state = await library.state
            changed()
            syncModel.requestSync()
            return true
        } catch {
            fail(error)
            return false
        }
    }

    func fail(_ error: any Error) {
        Self.log.error("\(String(describing: type(of: error)), privacy: .public)")
        problem = switch error {
        case CalendarLibrary.Problem.isGone, SyncError.deleted: "This event was deleted on another device."
        case SyncError.notReady: "Your calendar is still arriving from another device. Try again in a moment."
        case CalendarFile.Problem.notACalendar: "This isn’t a calendar file."
        case CalendarFile.Problem.tooLarge: "This file is too large."
        default: error.localizedDescription
        }
    }

    func save(_ draft: Draft, _ scope: Draft.Scope = .all) async {
        let changes = draft.changes(scope)
        guard await perform({ try await library.save(new: changes.new, edits: changes.edits, from: [draft.original].compactMap(\.self)) }) else { return }
        if !draft.content.when.days(in: zone).contains(day) { day = draft.content.when.days(in: zone).lowerBound }
        saved = occurrences(on: day).first { $0.event == changes.event }?.id
        // The sheet of the editor closes first.
        isInviting = draft.invites
        sheet = nil
        guard draft.invites else { return }
        try? await Task.sleep(for: .milliseconds(600))
        isInviting = false
        sheet = .invite(event: changes.event, day: changes.day)
    }

    func delete(_ occurrence: Occurrence, _ scope: Draft.Scope) async {
        guard let event = event(occurrence) else { return }
        if let edits = Draft.deleting(event, on: occurrence.day, scope) {
            guard await perform({ try await library.save(edits: [event.id: edits]) }) else { return }
            let before = edits.keys.reduce(into: [String: String?]()) { $0[$1] = .some(event.own[$1]) }
            undo = Undo(text: "Deleted") { [library] in try await library.save(edits: [event.id: before]) }
        } else {
            guard await perform({ try await library.delete([event.id]) }) else { return }
            undo = Undo(text: "Deleted") { [library] in try await library.restore([event]) }
        }
        sheet = nil
    }

    func takeBack(_ undo: Undo) async {
        self.undo = nil
        await perform(undo.action)
    }

    /// Says who a guest is.
    func choose(_ person: KnownPerson?, for guest: Guest, in occurrence: Occurrence) async {
        guard let event = event(occurrence) else { return }
        var content = event.content
        // The same name on all days is the same person.
        guard let index = content.guests.firstIndex(where: { $0.id == guest.id }) else { return }
        content.guests[index] = guest.being(person)
        await perform { try await library.save(edits: [event.id: event.edits(to: content)], from: [event]) }
    }

    // MARK: Questions

    func answer(_ question: Question, isSame: Bool) async {
        guard case let .same(a, b) = question else { return }
        if isSame {
            await perform { try await library.join(b.id, into: a.id) }
            let edits = Question.joining(b, into: a).keys.reduce(into: [String: String?]()) { $0[$1] = .some(a.own[$1]) }
            undo = Undo(text: "Joined into one event") { [library] in try await library.save(edits: [a.id: edits, b.id: [Field.joined: nil]]) }
        } else {
            await perform { try await library.save(edits: [a.id: [Field.distinct(b.id): "1"]]) }
            undo = Undo(text: "Kept as two events") { [library] in try await library.save(edits: [a.id: [Field.distinct(b.id): nil]]) }
        }
    }

    func answer(_ event: Event, _ when: When) async {
        let before = event.content.when
        await perform { try await library.save(edits: [event.id: [Field.when: when.description]]) }
        undo = Undo(text: "Time chosen") { [library] in try await library.save(edits: [event.id: [Field.when: before.description]]) }
    }

    // MARK: Files

    /// A file that was opened, and what it would change.
    struct OpenedFile: Identifiable {
        enum Kind {
            case events(CalendarLibrary.ImportPlan)
            /// Someone else's event.
            case invitation(CalendarFile.Entry, known: Event?)
            case cancelled(CalendarFile.Entry, Event)
            case answers([CalendarFile.Reply])
        }
        let id = UUID()
        let name: String
        let file: CalendarFile
        let kind: Kind
    }

    func read(_ url: URL) {
        Task {
            do {
                let isScoped = url.startAccessingSecurityScopedResource()
                defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
                let file = try await Task.detached { try CalendarFile(Data(contentsOf: url)) }.value
                while opening == .loading { try? await Task.sleep(for: .milliseconds(50)) }
                show(.file(await opened(file, name: url.lastPathComponent)))
                // Mail and Messages leave a copy in the app's own folder.
                if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
            } catch { fail(error) }
        }
    }

    private func opened(_ file: CalendarFile, name: String) async -> OpenedFile {
        if !file.replies.isEmpty { return OpenedFile(name: name, file: file, kind: .answers(file.replies)) }
        if let entry = file.entries.first, file.entries.count == 1 {
            let known = await library.event(withUID: entry.uid)
            if file.method == .cancel || entry.isCancelled, let known { return OpenedFile(name: name, file: file, kind: .cancelled(entry, known)) }
            if file.method == .request, entry.fields[Field.organizerEmail] != nil { return OpenedFile(name: name, file: file, kind: .invitation(entry, known: known)) }
        }
        return OpenedFile(name: name, file: file, kind: .events(await library.plan(file)))
    }
}
