import CalendarCore
import CalendarShare
import Crypto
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

    /// The text is what People's own test says that it writes. A change here needs
    /// one there.
    @Test func readsWhatPeopleWrites() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let json = #"{"madeAt":"2026-12-22T09:00:00Z","people":[{"birthday":{"day":14,"month":2},"circle":"Close","detail":"Choir","dueSince":"2026-12-01T09:00:00Z","emails":["elise@example.com"],"id":"person:abc","lastContact":"2026-12-01T09:00:00Z","name":"Elise","note":"Likes tea","photo":"0123456789abcdef0123456789abcdef.sealed"},{"emails":[],"id":"person:def","name":"Jonas"}],"version":1}"#
        let key = Data(repeating: 7, count: 32), url = folder.appending(path: "people-1.sealed")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let box = try #require(try AES.GCM.seal(Data(json.utf8), using: SymmetricKey(data: key), authenticating: Data("people-1.sealed".utf8)).combined)
        try box.write(to: url)
        let day = try Date("2026-12-01T09:00:00Z", strategy: .iso8601)
        #expect(try PeopleSnapshot.read(SealedFile(url, key: key))?.people == [
            KnownPerson(id: "person:abc", name: "Elise", emails: ["elise@example.com"], detail: "Choir", birthday: Birthday(month: 2, day: 14), circle: "Close", lastContact: day, dueSince: day, note: "Likes tea", photo: "0123456789abcdef0123456789abcdef.sealed"),
            KnownPerson(id: "person:def", name: "Jonas"),
        ])
    }

    /// The text is what People's own test has to read. A change here needs one
    /// there.
    @Test func writesWhatPeopleReads() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var dinner = Content(title: "Dinner", when: try #require(When("2026-12-22T19:00/PT2H/Europe/Berlin")))
        (dinner.place, dinner.notes) = ("Lokal", "Secret")
        dinner.guests = [Guest(name: "Elise", email: "elise@example.com", person: "person:abc", answer: .yes), Guest(name: "Jonas"), Guest(name: "Mara", person: "contact:1")]
        var walk = Content(when: try #require(When("2026-12-20/P1D")))
        (walk.guests, walk.rule) = ([Guest(name: "Jonas", person: "-")], Rule(.weekly, end: .after(1)))
        func off(_ id: String, _ more: Fields) -> Event { Event(id: "event:" + id, own: [Field.title: "Off", Field.when: "2026-12-22/P1D"].merging(more) { $1 })! }
        let agenda = Agenda([.new(dinner, id: "event:a"), .new(walk, id: "event:b"), off("c", [Field.status: "CANCELLED"]), off("d", [Field.answer: "no"]), off("e", [Field.when: "2027-06-01/P1D"])])
        let now = try Date("2026-12-22T09:00:00Z", strategy: .iso8601), snapshot = EventsSnapshot(agenda, now: now, zone: berlin)
        let key = Data(repeating: 7, count: 32), file = SealedFile(folder.appending(path: EventsSnapshot.fileName), key: key)
        try file.write(snapshot)
        let json = try AES.GCM.open(AES.GCM.SealedBox(combined: Data(contentsOf: file.url)), using: SymmetricKey(data: key), authenticating: Data("events-1.sealed".utf8))
        #expect(String(decoding: json, as: UTF8.self).replacing("\\/", with: "/") == #"{"events":[{"day":"2026-12-20","end":"2026-12-20T23:00:00Z","event":"event:b","firstDay":"2026-12-20","guests":[{"name":"Jonas","person":"-"}],"isAllDay":true,"lastDay":"2026-12-20","repeats":"weekday","start":"2026-12-19T23:00:00Z","title":"With Jonas","uid":"b@days"},{"end":"2026-12-22T20:00:00Z","event":"event:a","firstDay":"2026-12-22","guests":[{"answer":"yes","email":"elise@example.com","name":"Elise","person":"person:abc"},{"name":"Jonas"},{"name":"Mara"}],"isAllDay":false,"lastDay":"2026-12-22","place":"Lokal","start":"2026-12-22T18:00:00Z","title":"Dinner","uid":"a@days"}],"from":"2022-12-19","madeAt":"2026-12-22T09:00:00Z","to":"2027-02-20","version":1}"#)
        #expect(try file.read(EventsSnapshot.self) == snapshot)
        // Nobody said that they don't know whoever invited them.
        let invited = Event(id: "event:k/f", own: [Field.when: "2026-12-22/P1D", Field.organizerName: "Priya", Field.organizerEmail: "priya@example.com"])!
        #expect(EventsSnapshot(Agenda([invited]), now: now, zone: berlin).events[0].guests.map { [$0.name, $0.email, $0.person] } == [["Priya", "priya@example.com", nil]])
        // One that moved is still the same to People.
        let moved = walk.when.moved(to: Day("2026-12-21")!), series = Event.new(walk, id: "event:b").applying([Field.change(walk.when.day, Field.when): moved.description])
        let item = EventsSnapshot(Agenda([series]), now: now, zone: berlin).events[0]
        #expect(item.day == walk.when.day)
        #expect(item.firstDay == moved.day)
        #expect(EventsSnapshot(agenda, now: now.addingTimeInterval(60), zone: berlin).says(snapshot))
    }

    @Test func aPhotoIsReadAsItIs() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = try #require(PeopleSnapshot.photoPath("0123456789abcdef0123456789abcdef.sealed")), photo = Data([0xFF, 0xD8, 0, 1, 2]), key = Data(repeating: 7, count: 32)
        let file = SealedFile(folder.appending(path: path), key: key)
        #expect(try file.readData() == nil)
        try file.write(data: photo)
        #expect(try file.readData() == photo)
        // The name in the seal is the file's own, without the folder.
        #expect(try AES.GCM.open(AES.GCM.SealedBox(combined: Data(contentsOf: file.url)), using: SymmetricKey(data: key), authenticating: Data("0123456789abcdef0123456789abcdef.sealed".utf8)) == photo)
        #expect(["", "../key", "0123456789abcdef.sealed", "0123456789ABCDEF0123456789abcdef.sealed", "../../../../../../../../../../../k.sealed", "0123456789abcdef0123456789abcdef.seale/"].allSatisfy { PeopleSnapshot.photoPath($0) == nil })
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
