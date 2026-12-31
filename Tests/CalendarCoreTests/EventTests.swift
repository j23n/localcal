import CalendarCore
import Foundation
import Testing

private func series(_ rule: String, _ start: String = "2027-03-02T19:00/PT2H/Europe/Berlin", more: Fields = [:]) -> Event {
    Event(id: "event:s", own: [Field.title: "Choir", Field.when: start, Field.repeats: rule].merging(more) { $1 })!
}

private func days(_ event: Event, _ from: String = "2027-03-01", _ to: String = "2027-04-30", zone: TimeZone = berlin) -> [String] {
    Agenda([event]).occurrences(in: day(from)...day(to), zone: zone).map { "\($0.content.when)".split(separator: "/")[0].description + ($0.isCancelled ? " off" : "") }
}

struct EventTests {
    @Test func anEventReadsWhatWasWritten() {
        var content = Content(title: "Dinner", when: when("2027-03-02T19:00/PT2H/Europe/Berlin"))
        content.place = "Lokal"
        content.guests = [Guest(name: "Hanna Weber", email: "Hanna@Example.com", person: "person:1", answer: .yes, asked: 2)]
        content.alerts = [15, 60]
        content.rule = Rule(.weekly)
        let event = Event.new(content)
        #expect(event.content == content)
        #expect(event.content.guests[0].email == "hanna@example.com")
        #expect(event.edits(to: content).isEmpty)
        #expect(event.outdatedGuests.isEmpty)
    }

    @Test func aSpotGoesWithItsPlace() {
        let spot = Spot(latitude: 52.5200066, longitude: -13.404954)
        var content = Content(title: "Lunch", when: when("2027-03-02T12:00/PT1H/Europe/Berlin"))
        (content.place, content.spot, content.rule) = ("Café Linde, 5 Main St", spot, Rule(.weekly))
        let event = Event.new(content)
        #expect(event.own[Field.spot] == "52.52001,-13.40495 Café Linde, 5 Main St")
        #expect(event.content == content)
        // An older version of the app changes only the place.
        #expect(event.applying([Field.place: "Lokal"]).content.spot == nil)
        // One day is somewhere else, without a map.
        var draft = Draft(editing: event, on: day("2027-03-09"), zone: berlin)
        draft.set(place: "Lokal")
        let changed = event.applying(draft.changes(.one).edits[event.id]!)
        #expect(changed.content(on: day("2027-03-09")).place == "Lokal")
        #expect(changed.content(on: day("2027-03-09")).spot == nil)
        #expect(changed.content(on: day("2027-03-16")).spot == spot)
        #expect(Spot(latitude: 91, longitude: 0) == nil)
        #expect(Spot(latitude: .nan, longitude: 0) == nil)
    }

    @Test func onlyWhatChangedIsWritten() {
        let event = Event.new(Content(title: "Dinner", when: when("2027-03-02T19:00/PT2H/Europe/Berlin")))
        var content = event.content
        content.title = "Lunch"
        content.place = "Lokal"
        #expect(event.edits(to: content) == [Field.title: "Lunch", Field.place: "Lokal"])
        #expect(event.applying(event.edits(to: content)).content == content)
        content.title = ""
        #expect(event.edits(to: content)[Field.title] == .some(nil))
    }

    @Test func aDayOfASeriesCanDiffer() {
        let event = series("FREQ=WEEKLY;COUNT=5")
        #expect(days(event) == ["2027-03-02T19:00", "2027-03-09T19:00", "2027-03-16T19:00", "2027-03-23T19:00", "2027-03-30T19:00"])
        // Summer time starts on March 28. It stays at 7 by the clock.
        let last = Agenda([event]).occurrences(in: day("2027-03-30")...day("2027-03-30"), zone: berlin)[0]
        #expect(last.interval.start == moment("2027-03-30T17:00:00Z"))
        var content = event.content(on: day("2027-03-09"))
        content.when = when("2027-03-11T20:00/PT2H/Europe/Berlin")
        content.place = "Elsewhere"
        let edits = event.edits(to: content, on: day("2027-03-09"))
        #expect(edits == ["change.2027-03-09.when": "2027-03-11T20:00/PT2H/Europe/Berlin", "change.2027-03-09.place": "Elsewhere"])
        let changed = event.applying(edits).applying(event.skipping(day("2027-03-16")))
        #expect(days(changed) == ["2027-03-02T19:00", "2027-03-11T20:00", "2027-03-23T19:00", "2027-03-30T19:00"])
        #expect(days(changed, "2027-03-11", "2027-03-11") == ["2027-03-11T20:00"])
        #expect(days(changed, "2027-03-09", "2027-03-09") == [])
        // The rest of the series doesn't take it along, and the day goes back.
        #expect(changed.content(on: day("2027-03-23")).place == "")
        let back = changed.applying(changed.edits(to: event.content(on: day("2027-03-09")), on: day("2027-03-09")))
        #expect(!back.isChanged(on: day("2027-03-09")))
    }

    @Test func aDayMovedFarAwayShowsThere() {
        let event = series("FREQ=WEEKLY", more: ["change.2027-03-09.when": "2027-08-01T10:00/PT1H/Europe/Berlin"])
        #expect(days(event, "2027-08-01", "2027-08-01") == ["2027-08-01T10:00"])
    }

    @Test func anotherTimeZoneHasItOnAnotherDay() {
        let event = series("FREQ=WEEKLY;COUNT=2", "2027-03-02T02:00/PT1H/Europe/Berlin")
        let seen = Agenda([event]).occurrences(in: day("2027-03-01")...day("2027-03-01"), zone: newYork)
        #expect(seen.count == 1)
        #expect(seen.first?.days == day("2027-03-01")...day("2027-03-01"))
    }

    @Test func aSeriesIsCutInTwo() throws {
        let event = series("FREQ=WEEKLY;COUNT=5", more: ["skip.2027-03-23": "1", "change.2027-03-30.title": "Concert", "change.2027-03-09.title": "Early"])
        var content = event.content(on: day("2027-03-16"))
        content.place = "Town hall"
        let (edits, rest) = try #require(event.cut(at: day("2027-03-16"), new: content))
        let start = event.applying(edits)
        #expect(days(start) == ["2027-03-02T19:00", "2027-03-09T19:00"])
        #expect(start.content(on: day("2027-03-09")).title == "Early")
        #expect(days(rest) == ["2027-03-16T19:00", "2027-03-30T19:00"])
        #expect(rest.content(on: day("2027-03-30")).title == "Concert")
        #expect(rest.content.place == "Town hall")
        #expect(event.cut(at: day("2027-03-02"), new: content) == nil)
    }

    @Test func allOfASeriesMovesWithOneDay() {
        let event = series("FREQ=WEEKLY;BYDAY=TU;COUNT=3", more: ["skip.2027-03-09": "1"])
        var content = event.content(on: day("2027-03-16"))
        content.when = when("2027-03-17T18:00/PT2H/Europe/Berlin")
        let all = event.contentOfAll(from: content, on: day("2027-03-16"))
        let moved = event.applying(event.movingDays(by: 1)).applying(event.edits(to: all))
        #expect(days(moved) == ["2027-03-03T18:00", "2027-03-17T18:00"])
    }

    @Test func guestsWhoWereAskedLearnAboutANewTime() {
        var content = Content(title: "Dinner", when: when("2027-03-02T19:00/PT2H/Europe/Berlin"))
        content.guests = [Guest(name: "Hanna", email: "hanna@example.com", asked: 0), Guest(name: "Owen")]
        let event = Event.new(content)
        content.title = "Supper"
        #expect(event.applying(event.edits(to: content)).outdatedGuests.isEmpty)
        content.when = when("2027-03-02T20:00/PT2H/Europe/Berlin")
        let later = event.applying(event.edits(to: content))
        #expect(later.sequence == 1)
        #expect(later.outdatedGuests.map(\.name) == ["Hanna"])
    }

    @Test func twoTimesFromTwoDevicesAreAQuestion() {
        let first = "2027-03-02T19:00/PT2H/Europe/Berlin", second = "2027-03-02T20:00/PT2H/Europe/Berlin"
        let event = Event(id: "event:a", own: [Field.when: first], others: [Field.when: [second, first]])!
        #expect(event.times == [when(first), when(second)])
        #expect(event.applying([Field.when: second]).times.isEmpty)
    }

    @Test func aJoinedEventShowsOnce() {
        let a = Event(id: "event:a", own: [Field.when: "2027-03-02/P1D"])!, b = Event(id: "event:b", own: [Field.when: "2027-03-02/P1D", Field.joined: "event:a"])!
        #expect(Agenda([a, b]).shown.map(\.id) == ["event:a"])
        #expect(Agenda([b]).shown.map(\.id) == ["event:b"])
        #expect(Agenda([a.applying([Field.joined: "event:b"]), b]).shown.count == 1)
    }

    @Test func eventsAtTheSameTimeGoBesideEachOther() {
        func event(_ id: String, _ time: String) -> Event { Event(id: "event:" + id, own: [Field.when: "2027-03-02T\(time)/Europe/Berlin"])! }
        let agenda = Agenda([event("a", "09:00/PT2H"), event("b", "10:00/PT1H"), event("c", "11:00/PT1H"), event("d", "15:00/PT0S"), event("e", "23:50/PT2H")])
        let today = day("2027-03-02"), places = DayLayout.places(agenda.occurrences(in: today...today, zone: berlin), on: today, zone: berlin)
        #expect(places.map { "\($0.occurrence.event!.suffix(1))\($0.column)/\($0.columns)" } == ["a0/2", "b1/2", "c0/1", "d0/1", "e0/1"])
        #expect(places[3].end - places[3].start == 30)
        #expect(places[4].end == 1440)
    }

    @Test func anInvitationIsWithWhoeverSentIt() {
        func names(_ guests: [String], me: String?) -> [String]? {
            var own = [Field.title: "Garden plans", Field.when: "2027-03-02T19:00/PT2H/Europe/Berlin", Field.organizerName: "Mara", Field.organizerEmail: "mara@example.com"]
            for name in guests { (own["guest.\(name).name"], own["guest.\(name).email"]) = (name, "\(name.lowercased())@example.com") }
            let event = Event(id: "event:garden", own: own)!
            return Agenda([event], me: me).occurrence(of: event, on: day("2027-03-02"), zone: berlin)?.content.guests.map(\.name)
        }
        #expect(names(["Sam", "Owen", "Mara"], me: "Sam@example.com") == ["Mara", "Owen"])
        #expect(names(["Sam"], me: nil) == ["Mara"])
        #expect(names(["Owen", "Sam"], me: nil)?.count == 3)
        // The person's own invitation, imported again.
        #expect(names(["Sam"], me: "mara@example.com") == ["Sam"])
    }

    @Test func aDayShowsWhatIsNext() {
        let agenda = Agenda([Event(id: "event:film", own: [Field.when: "2027-03-02T19:00/PT2H/Europe/Berlin"])!])
        let today = day("2027-03-02"), places = DayLayout.places(agenda.occurrences(in: today...today, zone: berlin), on: today, zone: berlin)
        #expect(DayLayout.top(places, now: nil) == 1110)
        #expect(DayLayout.top(places, now: 480) == 420)
        #expect(DayLayout.top(places, now: 480, saved: places.first?.occurrence.id) == 1110)
        #expect(DayLayout.top([], now: nil) == 510)
        #expect(DayLayout.top([], now: 20) == 0)
    }

    @Test func aWholeDayDoesNotGoBeforeEarlierDays() {
        func event(_ id: String, _ when: String) -> Event { Event(id: "event:" + id, own: [Field.when: when])! }
        let agenda = Agenda([event("whole", "2027-03-04/P1D"), event("late", "2027-03-04T09:00/PT1H/Europe/Berlin"), event("early", "2027-03-02T09:00/PT1H/Europe/Berlin")])
        #expect(agenda.occurrences(in: day("2027-03-01")...day("2027-03-07"), zone: berlin).compactMap(\.event) == ["event:early", "event:whole", "event:late"])
    }

    @Test func aYearlyBirthdayFromLongAgoIsFast() {
        let event = series("FREQ=DAILY", "1990-01-01T08:00/PT1H/Europe/Berlin")
        #expect(days(event, "2027-03-01", "2027-03-03").count == 3)
    }
}
