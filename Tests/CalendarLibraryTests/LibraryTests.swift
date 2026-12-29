import CalendarCore
@testable import CalendarLibrary
import Foundation
import SyncKit
import Testing

private final class MemorySecrets: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    func read(_ name: String) throws -> Data? { lock.withLock { values[name] } }
    func write(_ name: String, _ data: Data) throws { lock.withLock { values[name] = data } }
    func remove(_ name: String) throws { lock.withLock { values[name] = nil } }
}

private let appID = "com.example.localcal"
private func day(_ text: String) -> Day { Day(text)! }
private func when(_ text: String) -> When { When(text)! }

/// Devices of one person, with a folder to sync through.
private final class World {
    let folder = FileManager.default.temporaryDirectory.appending(path: "localcal-" + UUID().uuidString)
    private var secrets: [String: MemorySecrets] = [:]

    func device(_ name: String) async throws -> CalendarLibrary {
        let own = secrets[name] ?? MemorySecrets()
        secrets[name] = own
        let library = try CalendarLibrary(app: appID, folder: folder.appending(path: name), place: .other(FolderObjectStore(folder: folder.appending(path: "store"))), secrets: own, deviceName: name, deviceKind: "mac")
        try await library.load()
        return library
    }

    func pair(_ new: CalendarLibrary, with old: CalendarLibrary) async throws {
        let code = PairingCode(app: appID), offered = Date()
        try await new.engine.requestToJoin(with: code, keepingEdits: true)
        for _ in 0..<3 {
            _ = try await new.engine.continueJoining(with: code)
            if let request = try await old.engine.joinRequest(for: code, offeredAt: offered) {
                try await old.engine.approve(request, for: code, offeredAt: offered)
                break
            }
        }
        _ = try await new.engine.continueJoining(with: code)
        try await new.engine.confirmJoining(with: code)
        #expect(try await new.engine.continueJoining(with: code) == .joined)
        try await sync(new, old, new)
    }

    func sync(_ devices: CalendarLibrary...) async throws { for device in devices { _ = try await LibraryService(library: device).sync() } }

    func two() async throws -> (CalendarLibrary, CalendarLibrary) {
        let a = try await device("a"), b = try await device("b")
        try await a.engine.start(savedCode: RecoveryCode(), syncs: false)
        try await sync(a)
        try await pair(b, with: a)
        return (a, b)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

private func dinner(_ more: (inout Content) -> Void = { _ in }) -> Event {
    var content = Content(title: "Dinner", when: when("2027-03-02T19:00/PT2H/Europe/Berlin"))
    more(&content)
    return .new(content)
}

extension CalendarLibrary {
    fileprivate func event(_ id: String) -> Event? { state.agenda.events[id] }
}

struct LibraryTests {
    @Test func whatWasSavedIsThereNextTime() async throws {
        let world = World(), event = dinner { $0.guests = [Guest(name: "Hanna", person: "person:1")]; $0.notes = "Bring wine" }
        do {
            let library = try await world.device("a")
            try await library.save(new: [event])
            try await library.save(CalendarInfo(name: "Work", color: 2, order: 1))
            try await library.mark("apple-1", notes: "Ask about the cat")
            var preferences = Preferences()
            preferences.alert = nil
            preferences.email = "me@example.com"
            try await library.save(preferences)
            await library.engine.close()
        }
        let state = try await world.device("a").state
        #expect(state.agenda.events[event.id]?.content == event.content)
        #expect(state.calendars.map(\.name) == ["Personal", "Work"])
        #expect(state.marks["apple-1"]?.notes == "Ask about the cat")
        #expect(state.preferences.alert == nil)
        #expect(state.preferences.sender?.email == "me@example.com")
        // Nothing of it is readable on the disk.
        let files = FileManager.default.enumerator(at: world.folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        #expect(!files.isEmpty)
        for file in files where !file.hasDirectoryPath { #expect(try Data(contentsOf: file).range(of: Data("Hanna".utf8)) == nil) }
    }

    @Test func editsOfTwoDevicesMerge() async throws {
        let world = World(), (a, b) = try await world.two(), event = dinner { $0.notes = "Bring wine" }
        try await a.save(new: [event])
        try await world.sync(a, b)
        let onA = try #require(await a.event(event.id)), onB = try #require(await b.event(event.id))
        #expect(onB.content == event.content)
        var first = onA.content, second = onB.content
        first.place = "Lokal"
        first.guests = [Guest(name: "Hanna")]
        first.notes = "Bring red wine"
        second.title = "Supper"
        second.guests = [Guest(name: "Owen")]
        second.notes = "Bring wine and cake"
        try await a.save(edits: [event.id: onA.edits(to: first)], from: [onA])
        try await b.save(edits: [event.id: onB.edits(to: second)], from: [onB])
        try await world.sync(a, b, a)
        let merged = try #require(await a.event(event.id))
        #expect(await b.event(event.id) == merged)
        #expect(merged.content.title == "Supper")
        #expect(merged.content.place == "Lokal")
        #expect(merged.content.guests.map(\.name) == ["Hanna", "Owen"])
        #expect(merged.content.notes == "Bring red wine and cake")
    }

    @Test func notesThatBothBeginAreKept() async throws {
        let world = World(), (a, b) = try await world.two(), event = dinner()
        try await a.save(new: [event])
        try await world.sync(a, b)
        try await a.save(edits: [event.id: [Field.notes: "From A. "]])
        try await b.save(edits: [event.id: [Field.notes: "From B. "]])
        try await world.sync(a, b, a)
        let notes = try #require(await a.event(event.id)).content.notes
        #expect(notes.contains("From A. ") && notes.contains("From B. "))
        #expect(await b.event(event.id)?.content.notes == notes)
    }

    @Test func twoTimesAreAsked() async throws {
        let world = World(), (a, b) = try await world.two(), event = dinner()
        try await a.save(new: [event])
        try await world.sync(a, b)
        try await a.save(edits: [event.id: [Field.when: "2027-03-02T20:00/PT2H/Europe/Berlin"]])
        try await b.save(edits: [event.id: [Field.when: "2027-03-03T19:00/PT2H/Europe/Berlin"]])
        try await world.sync(a, b, a)
        let onA = try #require(await a.event(event.id)), onB = try #require(await b.event(event.id))
        #expect(onA.times == onB.times)
        #expect(Set(onA.times.map(\.description)) == ["2027-03-02T20:00/PT2H/Europe/Berlin", "2027-03-03T19:00/PT2H/Europe/Berlin"])
        // Choosing the one that shows already settles it, too.
        try await a.save(edits: [event.id: [Field.when: onA.times[0].description]])
        #expect(await a.event(event.id)?.times.isEmpty == true)
        try await world.sync(a, b)
        #expect(await b.event(event.id)?.times.isEmpty == true)
    }

    @Test func aDeletedEventCanComeBack() async throws {
        let world = World(), library = try await world.device("a"), event = dinner()
        try await library.save(new: [event])
        let other = dinner { $0.title = "dinner" }
        try await library.save(new: [other])
        try await library.join(other.id, into: event.id)
        #expect(await library.state.agenda.shown.map(\.id) == [event.id])
        try await library.delete([event.id])
        #expect(await library.state.agenda.events.isEmpty)
        await #expect(throws: CalendarLibrary.Problem.isGone) { try await library.save(edits: [event.id: [Field.title: "x"]]) }
        try await library.restore([event])
        #expect(await library.state.agenda.shown.map(\.content.title) == ["Dinner"])
    }

    @Test func aCalendarGoesAndItsEventsStay() async throws {
        let library = try await World().device("a"), work = CalendarInfo(name: "Work"), event = dinner { $0.calendar = work.id }
        try await library.save(work)
        try await library.save(new: [event])
        try await library.deleteCalendar(work.id)
        #expect(await library.event(event.id)?.content.calendar == CalendarInfo.first.id)
        #expect(await library.state.calendars == [.first])
        try await library.deleteCalendar(CalendarInfo.first.id)
        #expect(await library.state.calendars == [.first])
    }

    private func file(_ sequence: Int, _ start: String, _ title: String = "Party", more: String = "", method: String = "PUBLISH") throws -> CalendarFile {
        try CalendarFile("BEGIN:VCALENDAR\r\nMETHOD:\(method)\r\nBEGIN:VEVENT\r\nUID:party@example.com\r\nSEQUENCE:\(sequence)\r\nDTSTART:\(start)\r\nSUMMARY:\(title)\r\n\(more)END:VEVENT\r\nEND:VCALENDAR\r\n")
    }

    @Test func aFileIsImportedOnce() async throws {
        let library = try await World().device("a"), first = try file(0, "20270302")
        #expect(await library.plan(first).new.count == 1)
        try await library.add(first.entries, to: nil)
        #expect(await library.plan(first).alreadyThere.count == 1)
        let event = try #require(await library.state.agenda.shown.first)
        try await library.save(edits: [event.id: [Field.title: "Mia’s party", Field.when: "2027-03-05/P1D"]])
        // The new version has another time, which counts. The person's title stays.
        let second = try file(1, "20270304", "PARTY!")
        #expect(await library.plan(second).updates.count == 1)
        try await library.add(second.entries)
        let updated = try #require(await library.event(event.id))
        #expect(updated.content.title == "Mia’s party")
        #expect(updated.content.when == when("2027-03-04/P1D"))
        #expect(await library.plan(first).alreadyThere.count == 1)
        // Once it's deleted, the app asks, and it comes back as the file has it.
        try await library.delete([event.id])
        #expect(await library.plan(first).deleted.count == 1)
        try await library.add(first.entries)
        #expect(await library.event(event.id)?.content.title == "Party")
        #expect(await library.plan(first).deleted.isEmpty)
    }

    @Test func undoBringsAFilesEventBack() async throws {
        let library = try await World().device("a"), first = try file(0, "20270302")
        try await library.add(first.entries)
        let event = try #require(await library.state.agenda.shown.first)
        try await library.delete([event.id])
        try await library.restore([event])
        #expect(await library.event(event.id) == event)
        #expect(await library.plan(first).alreadyThere.count == 1)
    }

    @Test func twoDevicesImportTheSameFile() async throws {
        let world = World(), (a, b) = try await world.two(), first = try file(0, "20270302")
        try await a.add(first.entries)
        try await b.add(first.entries)
        try await world.sync(a, b, a)
        #expect(await a.state.agenda.shown.count == 1)
        #expect(await b.state.agenda.shown.count == 1)
    }

    @Test func anInvitationThereAndBack() async throws {
        let mine = try await World().device("a"), theirs = try await World().device("b")
        let me = CalendarFile.Sender(name: "Me", email: "me@example.com"), hanna = CalendarFile.Sender(name: "Hanna", email: "hanna@example.com")
        let event = dinner { $0.guests = [Guest(name: "Hanna", email: "hanna@example.com"), Guest(name: "Owen")]; $0.rule = Rule(.weekly) }
        try await mine.save(new: [event])
        try await theirs.add(CalendarFile(CalendarFile.invitation(event, from: me, now: .now)).entries)
        try await mine.sent(event.id, to: Set(event.content.guests.filter { $0.email != nil }.map(\.id)))
        let received = try #require(await theirs.state.agenda.shown.first)
        #expect(received.organizer?.email == "me@example.com")
        let answer = try #require(try CalendarFile(CalendarFile.reply(to: received, .yes, from: hanna, now: .now)).replies.first)
        #expect(try await mine.take(answer)?.isOutdated == false)
        var known = try #require(await mine.event(event.id))
        #expect(known.content.guests.first { $0.name == "Hanna" }?.answer == .yes)
        // Then one evening moves, and only that one goes to her.
        var content = known.content(on: day("2027-03-09"))
        content.when = when("2027-03-10T19:00/PT2H/Europe/Berlin")
        try await mine.save(edits: [event.id: known.edits(to: content, on: day("2027-03-09"))])
        known = try #require(await mine.event(event.id))
        #expect(known.outdatedGuests.map(\.name) == ["Hanna"])
        let update = try CalendarFile(CalendarFile.invitation(known, on: day("2027-03-09"), from: me, now: .now))
        #expect(await theirs.plan(update).updates.count == 1)
        try await theirs.add(update.entries)
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        #expect(await theirs.state.agenda.occurrences(in: day("2027-03-01")...day("2027-03-16"), zone: berlin).map(\.content.when.day) == ["2027-03-02", "2027-03-10", "2027-03-16"].map(day))
        // An answer to the old time says so.
        #expect(try await mine.take(answer)?.isOutdated == true)
        // Cancelled, it stays and says so.
        let off = try CalendarFile(CalendarFile.cancellation(known, from: me, now: .now))
        try await theirs.cancel(try #require(off.entries.first))
        #expect(await theirs.state.agenda.shown.first?.isCancelled == true)
    }

    @Test func anAnswerFromAStrangerChangesNothing() async throws {
        let library = try await World().device("a"), event = dinner { $0.guests = [Guest(name: "Hanna", email: "hanna@example.com")] }
        try await library.save(new: [event])
        let answer = try CalendarFile(CalendarFile.reply(to: event, .no, from: .init(name: "Eve", email: "eve@example.com"), now: .now)).replies.first
        #expect(try await library.take(#require(answer)) == nil)
        #expect(await library.event(event.id) == event)
    }

    @Test func theExportReadsBack() async throws {
        let library = try await World().device("a"), event = dinner { $0.notes = "Wine" }
        try await library.save(new: [event])
        let file = try CalendarFile(await library.export())
        #expect(file.entries.map(\.title) == ["Dinner"])
        // On the same device nothing is new.
        #expect(await library.plan(file).alreadyThere.count == 1)
    }

    @Test func theBeginningOfNotesNeverChanges() throws {
        // Another hash here means that notes no longer merge with older ones.
        let hash = try SyncApp.notes.hash()
        #expect(hash == "97e7c8f622525ffebf31abecd386cf1f03ae876871ee24d2020ad715a6aec5a4")
    }
}
