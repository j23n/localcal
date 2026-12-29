import CalendarCore
import CalendarShare
import Foundation
import Testing

struct ShareTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let berlin = TimeZone(identifier: "Europe/Berlin")!

    @Test func onlyTheKeyOpensAFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let place = ShareKey.file(folder.appending(path: "key"))
        #expect(try place.read() == nil)
        let key = try place.readOrMake()
        #expect(try place.readOrMake() == key)
        #expect(key.count == 32)
        let file = SealedFile(folder.appending(path: PeopleSnapshot.fileName), key: key)
        #expect(try PeopleSnapshot.read(file) == nil)
        let snapshot = PeopleSnapshot(madeAt: Date(timeIntervalSince1970: 1_798_000_000), people: [KnownPerson(id: "person:1", name: "Hanna Weber", birthday: Birthday(month: 3, day: 2))])
        try file.write(snapshot)
        #expect(try PeopleSnapshot.read(file) == snapshot)
        #expect(try !String(decoding: Data(contentsOf: file.url), as: UTF8.self).contains("Hanna"))
        #expect(throws: (any Error).self) { try PeopleSnapshot.read(SealedFile(file.url, key: Data(repeating: 1, count: 32))) }
        // Under another name it's another file.
        let moved = folder.appending(path: "other")
        try FileManager.default.copyItem(at: file.url, to: moved)
        #expect(throws: (any Error).self) { try SealedFile(moved, key: key).read(PeopleSnapshot.self) }
    }

    @Test func aWidgetKnowsWhenToChange() throws {
        let events = ["2026-12-29T10:00/PT1H", "2026-12-29T19:00/PT2H", "2026-12-29/P2D", "2026-12-31T09:00/PT1H"].enumerated().map { Event(id: "event:\($0)", own: [Field.title: "\($0)", Field.when: $1])! }
        let now = try Date("2026-12-29T10:30:00Z", strategy: .iso8601), today = Day(now, in: berlin)
        let glance = Glance(Agenda(events).occurrences(in: today...(today + Glance.days), zone: berlin), birthdays: [], madeAt: now) { _ in 3 }
        #expect(glance.left(at: now, zone: berlin).map(\.title) == ["2", "1"])
        #expect(glance.next(at: now)?.title == "1")
        #expect(glance.changes(after: now, zone: berlin).map { LocalTime($0, in: berlin).description } == ["2026-12-29T19:00", "2026-12-29T21:00", "2026-12-30T00:00"])
    }
}
