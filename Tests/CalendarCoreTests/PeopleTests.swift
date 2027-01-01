import CalendarCore
import Foundation
import Testing

private let now = moment("2026-12-29T09:06:00Z")

struct PeopleTests {
    private let people = [
        KnownPerson(id: "person:1", name: "Hanna Weber", emails: ["hanna@example.com"], detail: "Choir", birthday: Birthday(year: 1990, month: 12, day: 30), dueSince: moment("2026-12-01T00:00:00Z")),
        KnownPerson(id: "person:2", name: "Hanna Lind", detail: "Aurora GmbH", lastContact: moment("2026-12-20T00:00:00Z")),
        KnownPerson(id: "person:3", name: "Johanna Berg"),
        KnownPerson(id: "person:4", name: "Owen Marsh", nickname: "Oz", birthday: Birthday(month: 2, day: 29), dueSince: moment("2026-12-10T00:00:00Z")),
        KnownPerson(id: "person:5", name: "André Lopez"),
    ]

    @Test func aNameIsAQuestionWhenTwoHaveIt() {
        let directory = Directory(people, source: .people)
        #expect(directory.match("Hanna") == .several([people[1], people[0]]))
        #expect(directory.match("Hanna Weber") == .one(people[0]))
        #expect(directory.match("oz") == .one(people[3]))
        #expect(directory.match("andre") == .one(people[4]))
        // The start of a name isn't one.
        #expect(directory.match("Han") == .nobody)
        #expect(directory.match("Mia") == .nobody)
    }

    @Test func theOnesSeenMostComeFirst() {
        var content = Content(title: "Choir", when: when("2026-12-01/P1D"))
        content.guests = [people[0].guest]
        let directory = Directory(people, source: .people, events: [.new(content)])
        #expect(directory.find("hanna").map(\.id) == ["person:1", "person:2"])
        #expect(directory.find("hanna aur").map(\.id) == ["person:2"])
        #expect(directory.find("").first?.id == "person:1")
        #expect(directory.find("hanna@ex").map(\.id) == ["person:1"])
        #expect(directory.person(for: Guest(name: "H", email: "Hanna@example.com"))?.id == "person:1")
    }

    /// The colors that Apple's calendar offers, a red of its own and a gray.
    @Test func anotherCalendarHasTheClosestColor() {
        let found = [0xFF9500, 0x63DA38, 0xFFCC00, 0x007AFF, 0xFF2968, 0xCC73E1, 0x1BADF8, 0xA2845E, 0xFF3B30, 0x8E8E93, 0x000000].map { hex in
            CalendarColor.nearest(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
        }
        #expect(found == [0, 1, 2, 3, 4, 6, 7, 0, 4, nil, nil])
    }

    @Test func birthdays() {
        let found = Directory(people).birthdays(in: day("2026-12-29")...day("2027-03-01"))
        #expect(found.map { "\($0.day) \($0.person.firstName) \($0.age ?? 0)" } == ["2026-12-30 Hanna 36", "2027-02-28 Oz 0"])
    }

    @Test func someoneWithAPlanIsNotSuggested() {
        let directory = Directory(people)
        #expect(directory.toSee(Agenda([]), now: now, zone: berlin)?.id == "person:1")
        var content = Content(title: "Choir", when: when("2027-01-05/P1D"))
        content.guests = [people[0].guest]
        #expect(directory.toSee(Agenda([.new(content)]), now: now, zone: berlin)?.id == "person:4")
        #expect(directory.toSee(Agenda([]), now: now, zone: berlin, skipping: ["person:1", "person:4"]) == nil)
    }

    @Test func aGuestHasTheNameThatPeopleHasNow() {
        var content = Content(title: "Choir", when: when("2027-01-05/P1D"))
        (content.guests, content.rule) = ([people[0].guest, Guest(name: "Hanna Weber")], Rule(.weekly))
        var event = Event.new(content)
        // Someone who comes on one day only.
        var oneDay = event.content(on: day("2027-01-12"))
        oneDay.guests.append(people[3].guest)
        event = event.applying(event.edits(to: oneDay, on: day("2027-01-12")))
        let now = [KnownPerson(id: "person:1", name: "Hanna Zander"), KnownPerson(id: "person:4", name: "Owen Reed")]
        let agenda = Agenda([event]).naming(now), found = agenda.occurrences(in: day("2027-01-05")...day("2027-01-12"), zone: berlin)
        // A name that nobody linked stays.
        #expect(found.map { $0.content.guests.map(\.name) } == [["Hanna Weber", "Hanna Zander"], ["Hanna Weber", "Hanna Zander", "Owen Reed"]])
        #expect(agenda.search("zander").count == 1)
        // Changing something else doesn't write the names.
        var changed = agenda.events[event.id]!.content
        changed.place = "Town hall"
        #expect(agenda.events[event.id]!.edits(to: changed) == [Field.place: "Town hall"])
        #expect(Agenda([event]).naming([]).events == [event.id: event])
    }

    @Test func theSameEventTypedTwiceIsAQuestion() throws {
        func dinner(_ id: String, _ when: String, _ more: Fields = [:]) -> Event { Event(id: "event:" + id, own: [Field.title: "Dinner", Field.when: when].merging(more) { $1 })! }
        let a = dinner("a", "2027-01-05T19:00/PT1H/Europe/Berlin", [Field.notes: "One"]), b = dinner("b", "2027-01-05T18:00/PT2H/UTC", [Field.title: "dinner ", Field.place: "Lokal", Field.notes: "Two"])
        #expect(Question.all(in: Agenda([a, b, dinner("c", "2027-01-06/P1D")]), from: day("2026-12-29")) == [.same(a, b)])
        let joined = a.applying(Question.joining(b, into: a))
        #expect(joined.content.place == "Lokal")
        #expect(joined.content.notes == "One\n\nTwo")
        #expect(Question.all(in: Agenda([joined, b.applying([Field.joined: a.id])]), from: day("2026-12-29")).isEmpty)
        #expect(Question.all(in: Agenda([a, b.applying([Field.distinct(a.id): "1"])]), from: day("2026-12-29")).isEmpty)
        #expect(Question.all(in: Agenda([a, b]), from: day("2027-01-06")).isEmpty)
    }

    @Test func theNearestAlertsArePlanned() {
        let a = Event(id: "event:a", own: [Field.when: "2026-12-29T12:00/PT1H/Europe/Berlin", Field.repeats: "FREQ=DAILY", "alert.15": "1", "alert.1440": "1"])!
        let b = Event(id: "event:b", own: [Field.when: "2026-12-30/P1D", "alert.0": "1"])!
        let items = AlertPlan.next(Agenda([a, b]).occurrences(in: day("2026-12-29")...day("2027-12-29"), zone: berlin), after: now, zone: berlin)
        #expect(items.count == 60)
        #expect(items.prefix(4).map(\.at) == [moment("2026-12-29T10:45:00Z"), moment("2026-12-29T11:00:00Z"), moment("2026-12-30T08:00:00Z"), moment("2026-12-30T10:45:00Z")])
        #expect(Set(items.map(\.id)).count == 60)
    }

    @Test func words() {
        let phrases = Phrases(now: now, zone: berlin, locale: Locale(identifier: "en_DE")), american = Phrases(now: now, zone: berlin, locale: Locale(identifier: "en_US"))
        #expect(phrases.day(day("2026-12-29")) == "Today")
        #expect(phrases.day(day("2027-01-02")) == "Saturday")
        #expect(phrases.day(day("2027-01-08")) == "Fri 8 Jan 2027")
        #expect(phrases.hours(when("2026-12-29T19:00/PT2H/Europe/Berlin")) == "19:00 – 21:00")
        #expect(american.hours(when("2026-12-29T19:00/PT90M/Europe/Berlin")) == "7 PM – 8:30 PM")
        #expect(american.date(day("2027-01-08")) == "Jan 8, 2027")
        #expect(phrases.elsewhere(when("2026-12-29T19:00/PT2H/America/New_York")) == "19:00 in New York")
        #expect(phrases.elsewhere(when("2026-12-29T19:00/PT2H/Europe/Paris")) == nil)
        #expect(phrases.rule(Rule("FREQ=WEEKLY;INTERVAL=2;BYDAY=TU;UNTIL=20270331")!, from: day("2026-12-29")) == "Every 2 weeks on Tuesday, until 31 Mar 2027")
        #expect(phrases.rule(Rule("FREQ=MONTHLY;BYDAY=-1FR")!, from: day("2026-12-29")) == "Every month on the last Friday")
        #expect(phrases.rule(Rule("FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR")!, from: day("2026-12-29")) == "Every weekday")
        #expect(Phrases.with(["Hanna Weber", "Owen", "Mia", "Tom"].map { Guest(name: $0) }) == "with Hanna, Owen and 2 more")
        var lunch = Content(title: "Lunch", when: when("2026-12-29/P1D"))
        #expect(Phrases.title(lunch) == "Lunch")
        lunch.guests = [Guest(name: "Ines Cardoso")]
        #expect(Phrases.title(lunch) == "Lunch with Ines")
        lunch.title = "Ines’s lunch"
        #expect(Phrases.title(lunch) == "Ines’s lunch")
        lunch.title = ""
        #expect(Phrases.title(lunch) == "With Ines")
        #expect(Phrases.alert(15) == "15 min before")
        #expect(Phrases.alert(1440, isAllDay: true) == "1 day before, 9:00")
    }

    @Test func someoneFromContactsIsFoundInPeople() {
        let known = [KnownPerson(id: "person:1", name: "Mara Lind", emails: ["mara@example.com"]), KnownPerson(id: "person:2", name: "Jonas Falk"), KnownPerson(id: "person:3", name: "Elise Roth"), KnownPerson(id: "person:4", name: "Elise Roth")]
        let directory = Directory(known, source: .people)
        #expect(directory.person(for: Guest(name: "M. Lind", email: "mara@example.com", person: "contact:1"))?.id == "person:1")
        #expect(directory.person(for: Guest(name: "Jonas Falk", person: "contact:2"))?.id == "person:2")
        // Two have the name, so it's a question.
        let elise = Guest(name: "Elise Roth", person: "contact:3")
        #expect(directory.person(for: elise) == nil)
        #expect(directory.candidates(for: elise).count == 2)
        // A name alone can be anyone, and so can someone who left People.
        #expect(directory.person(for: Guest(name: "Jonas Falk")) == nil)
        #expect(directory.person(for: Guest(name: "Jonas Falk", person: "person:9")) == nil)
        #expect(directory.person(for: Guest(name: "Jonas Falk", person: Guest.nobody)) == nil)
        #expect(Directory(known, source: .contacts).person(for: Guest(name: "Jonas Falk", person: "contact:2")) == nil)
    }
}
