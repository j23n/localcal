import CalendarCore
import Foundation
import Testing

private let now = moment("2026-12-29T09:06:00Z")
private let hannas = [KnownPerson(id: "person:1", name: "Hanna Weber", emails: ["hanna@example.com"]), KnownPerson(id: "person:2", name: "Hanna Lind"), KnownPerson(id: "person:3", name: "Owen Marsh")]

struct DraftTests {
    private func new(_ day: Day? = nil) -> Draft { Draft(on: day, alert: 15, allDayAlert: nil, now: now, zone: berlin) }
    private func typing(_ text: String, _ draft: Draft? = nil) -> Draft {
        var draft = draft ?? new()
        draft.type(text, now: now, isDayFirst: true, directory: Directory(hannas))
        return draft
    }

    @Test func typingFillsTheForm() {
        var draft = typing("Dinner with Hanna and Owen Thu 7pm")
        #expect(draft.content.title == "Dinner")
        #expect(draft.content.when == when("2026-12-31T19:00/PT1H/Europe/Berlin"))
        #expect(draft.content.guests.map(\.person) == [nil, "person:3"])
        #expect(draft.content.alerts == [15])
        // Who Hanna is stays while the text goes on, and so does a time set by hand.
        let directory = Directory(hannas)
        #expect(directory.candidates(for: draft.content.guests[0]).count == 2)
        draft.choose(hannas[0], for: draft.content.guests[0])
        draft.start = moment("2026-12-31T19:00:00Z")
        #expect(draft.content.when == when("2026-12-31T20:00/PT1H/Europe/Berlin"))
        draft = typing("Dinner with Hanna and Owen Thu 7pm at Lokal", draft)
        #expect(draft.content.guests.map(\.person) == ["person:1", "person:3"])
        #expect(draft.content.guests[0].email == "hanna@example.com")
        #expect(draft.content.place == "Lokal")
        #expect(draft.content.when.description.hasPrefix("2026-12-31T20:00"))
        #expect(draft.canSave)
        #expect(!new().canSave)
    }

    @Test func anAddressIsAGuest() {
        let draft = typing("Lunch with hanna@example.com, Mara mara@example.com and jonas@example.com at Lokal")
        #expect(draft.content.guests.map(\.name) == ["Hanna Weber", "Mara", "jonas@example.com"])
        #expect(draft.content.guests.map(\.email) == ["hanna@example.com", "mara@example.com", "jonas@example.com"])
        #expect(draft.content.guests.map(\.person) == ["person:1", nil, nil])
        #expect(draft.content.place == "Lokal")
    }

    @Test func aNameCanStayAName() {
        var draft = typing("Dinner with Hanna")
        draft.choose(nil, for: draft.content.guests[0])
        #expect(Directory(hannas).candidates(for: draft.content.guests[0]).isEmpty)
        #expect(Directory(hannas).person(for: draft.content.guests[0]) == nil)
        #expect(Event.new(draft.content).content.guests[0].name == "Hanna")
    }

    @Test func itStartsOnTheDayThatIsShown() {
        #expect(new().content.when == when("2026-12-29T11:00/PT1H/Europe/Berlin"))
        let day = day("2027-01-05")
        #expect(new(day).content.when == when("2027-01-05T12:00/PT1H/Europe/Berlin"))
        #expect(typing("Dinner 7pm", new(day)).content.when == when("2027-01-05T19:00/PT1H/Europe/Berlin"))
        #expect(typing("Dinner tomorrow 7pm", new(day)).content.when.day == Day(2026, 12, 30))
        #expect(typing("Trip Friday", new(day)).content.alerts == [])
    }

    @Test func startAndEnd() {
        var draft = typing("Dinner 7pm for 2 hours")
        draft.start = moment("2026-12-30T17:00:00Z")
        #expect(draft.end == moment("2026-12-30T19:00:00Z"))
        draft.end = moment("2026-12-30T17:30:00Z")
        #expect(draft.content.when == when("2026-12-30T18:00/PT30M/Europe/Berlin"))
        draft.end = moment("2026-12-30T16:00:00Z")
        #expect(draft.content.when == when("2026-12-30T16:30/PT30M/Europe/Berlin"))
        draft.isAllDay = true
        #expect(draft.content.when == when("2026-12-30/P1D"))
        draft.end = moment("2027-01-01T11:00:00Z")
        #expect(draft.content.when == when("2026-12-30/P3D"))
        draft.isAllDay = false
        #expect(draft.content.when == when("2026-12-30T11:00/PT1H/Europe/Berlin"))
    }

    private let choir = Event(id: "event:c", own: [Field.title: "Choir", Field.when: "2027-01-06T17:00/PT90M/Europe/Berlin", Field.repeats: "FREQ=WEEKLY", "change.2027-01-20.title": "Concert"])!

    private func saved(_ draft: Draft, _ scope: Draft.Scope) -> [String] {
        let changes = draft.changes(scope), events = [choir.applying(changes.edits[choir.id] ?? [:])] + changes.new
        return Agenda(events).occurrences(in: day("2027-01-01")...day("2027-01-31"), zone: berlin).map { "\($0.content.when.day.day) \(LocalTime($0.interval.start, in: berlin).hour) \($0.content.title)" }
    }

    @Test func oneDayTheLaterOnesOrAll() {
        var draft = Draft(editing: choir, on: day("2027-01-20"), zone: berlin)
        #expect(!draft.asksForScope)
        draft.start = moment("2027-01-20T17:00:00Z")
        #expect(draft.asksForScope)
        #expect(draft.scopes == [.one, .later, .all])
        #expect(saved(draft, .one) == ["6 17 Choir", "13 17 Choir", "20 18 Concert", "27 17 Choir"])
        // What is special about the 20th doesn't spread.
        #expect(saved(draft, .all) == ["6 18 Choir", "13 18 Choir", "20 18 Concert", "27 18 Choir"])
        #expect(saved(draft, .later).filter { !$0.contains("20") } == ["6 17 Choir", "13 17 Choir", "27 18 Choir"])
        #expect(saved(draft, .later).contains("20 18 Concert"))
        draft.set(rule: Rule(.daily))
        #expect(draft.scopes == [.later, .all])
    }

    @Test func deletingSomeOfASeries() {
        let last = day("2027-01-13")
        #expect(Draft.deleting(choir, on: last, .all) == nil)
        let one = choir.applying(Draft.deleting(choir, on: last, .one)!), later = choir.applying(Draft.deleting(choir, on: last, .later)!)
        #expect(!one.has(last) && one.has(last + 7))
        #expect(!later.has(last) && later.has(last - 7) && !later.has(last + 7))
    }
}
