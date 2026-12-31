import CalendarCore
import Foundation
import Testing

private func calendar(_ events: String, method: String? = nil) -> String {
    ("BEGIN:VCALENDAR\nVERSION:2.0\n" + (method.map { "METHOD:\($0)\n" } ?? "") + events + "\nEND:VCALENDAR\n").replacingOccurrences(of: "\n", with: "\r\n")
}

private func imported(_ text: String) throws -> Event {
    let entry = try #require(try CalendarFile(text).entries.first)
    return try #require(Event(id: "event:k/1", own: [Field.source: entry.source]))
}

private func times(_ event: Event, _ zone: TimeZone = berlin) -> [String] {
    Agenda([event]).occurrences(in: day("2027-01-01")...day("2027-12-31"), zone: zone).map { "\(LocalTime($0.interval.start, in: zone)) \($0.content.title)" }
}

private let choir = """
BEGIN:VEVENT
UID:choir@example.com
DTSTAMP:20270101T090000Z
SEQUENCE:2
DTSTART;TZID=Europe/Berlin:20270302T190000
DTEND;TZID=Europe/Berlin:20270302T210000
RRULE:FREQ=WEEKLY;UNTIL=20270330T170000Z
EXDATE;TZID=Europe/Berlin:20270316T190000
SUMMARY:Choir\\, with cake
LOCATION:Church hall
DESCRIPTION:Bring the\\nblue book. This line is so long that the file has to
  fold it.
X-ROOM-CODE:42
ORGANIZER;CN="Weber, Hanna":mailto:hanna@example.com
ATTENDEE;CN=Owen;PARTSTAT=ACCEPTED:mailto:owen@example.com
BEGIN:VALARM
ACTION:DISPLAY
TRIGGER:-PT15M
END:VALARM
END:VEVENT
BEGIN:VEVENT
UID:choir@example.com
DTSTAMP:20270101T090000Z
RECURRENCE-ID;TZID=Europe/Berlin:20270309T190000
DTSTART;TZID=Europe/Berlin:20270310T200000
DTEND;TZID=Europe/Berlin:20270310T210000
SUMMARY:Concert
LOCATION:Church hall
END:VEVENT
"""

struct FileTests {
    @Test func aSeriesWithExceptions() throws {
        let event = try imported(calendar(choir))
        #expect(event.content.title == "Choir, with cake")
        #expect(event.fileNotes == "Bring the\nblue book. This line is so long that the file has to fold it.")
        #expect(event.content.notes == "")
        #expect(event.organizer?.name == "Weber, Hanna")
        #expect(event.content.guests.map(\.answer) == [.yes])
        #expect(event.content.alerts == [15])
        #expect(event.sequence == 2)
        #expect(times(event) == ["2027-03-02T19:00 Choir, with cake", "2027-03-10T20:00 Concert", "2027-03-23T19:00 Choir, with cake", "2027-03-30T19:00 Choir, with cake"])
        #expect(event.content(on: day("2027-03-09")).guests.isEmpty)
    }

    @Test func thePersonsEditsGoOnTop() throws {
        let event = try imported(calendar(choir))
        var content = event.content
        content.title = "Singing"
        content.place = ""
        content.alerts = []
        let edits = event.edits(to: content)
        #expect(edits == [Field.title: "Singing", Field.place: "", Field.alert(15): ""])
        let edited = event.applying(edits)
        #expect(edited.content == content)
        // Back to what the file says takes the field away.
        let back = edited.edits(to: event.content)
        #expect(Set(back.keys) == [Field.title, Field.place, Field.alert(15)])
        #expect(back.values.allSatisfy { $0 == nil })
    }

    @Test func whatIsWrittenReadsTheSame() throws {
        for event in [try imported(calendar(choir)), Event(id: "event:own", own: [
            Field.title: "Dîner; \"chez\" nous, 🎂 " + String(repeating: "très long ", count: 12) + "nom", Field.when: "2027-03-02T19:00/PT1H30M/America/New_York", Field.repeats: "FREQ=MONTHLY;BYDAY=1TU;UNTIL=20270901",
            Field.notes: "One\nTwo\\n;,", "skip.2027-05-04": "1", "extra.2027-05-05": "1", "change.2027-04-06.place": "Rome", Field.alert(60): "1",
        ])!, Event(id: "event:day", own: [Field.title: "Trip", Field.when: "2027-07-01/P14D"])!] {
            let data = CalendarFile.export([event], now: moment("2027-01-02T09:00:00Z")), text = String(decoding: data, as: UTF8.self)
            #expect(text.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
            #expect(!text.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
            let entry = try #require(try CalendarFile(data).entries.first), back = try #require(Event(id: "event:x", own: [Field.source: entry.source]))
            #expect(times(back) == times(event))
            #expect(back.content.title == event.content.title)
            #expect(back.content.place == event.content.place)
            #expect(back.content.alerts == event.content.alerts)
            #expect(back.fileNotes == [event.fileNotes, event.content.notes].filter { !$0.isEmpty }.joined(separator: "\n\n"))
            #expect(entry.uid == event.uid)
        }
        let kept = String(decoding: CalendarFile.export([try imported(calendar(choir))], now: .now), as: UTF8.self)
        #expect(kept.contains("X-ROOM-CODE:42"))
    }

    @Test func aPlaceKeepsItsSpotInAFile() throws {
        func event(_ lines: String) throws -> Event { try imported(calendar("BEGIN:VEVENT\nUID:a@example.com\nDTSTART:20270302T120000Z\nSUMMARY:Lunch\n\(lines)\nEND:VEVENT")) }
        let spot = Spot(latitude: 52.52, longitude: 13.405), place = "Café \"Linde\", 5 Main St"
        #expect(try event("LOCATION:Lokal\nGEO:52.52;13.405").content.spot == spot)
        let apple = try event("LOCATION:Lokal\nX-APPLE-STRUCTURED-LOCATION;VALUE=URI;X-TITLE=Lokal:geo:52.52,13.405")
        #expect(apple.content.spot == spot)
        #expect(try event("LOCATION:Lokal\nGEO:somewhere").content.spot == nil)
        #expect(try event("GEO:52.52;13.405").content.spot == nil)
        var content = apple.content
        content.place = place
        let written = try #require(try CalendarFile(CalendarFile.export([apple.applying(apple.edits(to: content))], name: "Days", now: moment("2027-01-01T00:00:00Z"))).entries.first?.content)
        #expect(written.place == place)
        #expect(written.spot == spot)
        // The old place's spot doesn't stay behind.
        content.spot = nil
        let text = String(decoding: CalendarFile.export([apple.applying(apple.edits(to: content))], name: "Days", now: moment("2027-01-01T00:00:00Z")), as: UTF8.self)
        #expect(!text.contains("geo:"))
    }

    @Test func aFileKnowsItsTimeZones() throws {
        func start(_ line: String, _ zones: String = "") throws -> String {
            let event = try imported(calendar(zones + "BEGIN:VEVENT\nUID:1\nDTSTART\(line)\nEND:VEVENT"))
            return LocalTime(event.content.when.interval(in: berlin).start, in: .gmt).description
        }
        #expect(try start(";TZID=W. Europe Standard Time:20270702T190000") == "2027-07-02T17:00")
        #expect(try start(";TZID=/mozilla.org/20050126_1/America/New_York:20270702T190000") == "2027-07-02T23:00")
        #expect(try start(":20270702T190000Z") == "2027-07-02T19:00")
        #expect(try start(":20270702T190000") == "2027-07-02T17:00")
        let zone = "BEGIN:VTIMEZONE\nTZID:Mine\nBEGIN:STANDARD\nDTSTART:19700101T000000\nTZOFFSETFROM:+0300\nTZOFFSETTO:+0300\nEND:STANDARD\nEND:VTIMEZONE\n"
        #expect(try start(";TZID=Mine:20270702T190000", zone) == "2027-07-02T16:00")
    }

    @Test func aWrittenTimeZoneHasTheChangesOfTheClocks() {
        let event = Event(id: "event:a", own: [Field.when: "2027-03-02T19:00/PT1H/Europe/Berlin", Field.repeats: "FREQ=WEEKLY"])!
        let text = String(decoding: CalendarFile.export([event], now: .now), as: UTF8.self).replacingOccurrences(of: "\r\n ", with: "")
        #expect(text.contains("TZID:Europe/Berlin\r\nBEGIN:STANDARD"))
        #expect(text.contains("20270328T020000"))
        #expect(text.contains("20271031T030000"))
        #expect(text.contains("DTSTART;TZID=Europe/Berlin:20270302T190000"))
    }

    @Test func brokenFiles() throws {
        #expect(throws: CalendarFile.Problem.notACalendar) { try CalendarFile("Hello") }
        let file = try CalendarFile(calendar("BEGIN:VEVENT\nUID:1\nSUMMARY:No time\nEND:VEVENT\nBEGIN:VTODO\nUID:2\nEND:VTODO\nBEGIN:VEVENT\nUID:3\nDTSTART:20270702T190000Z\nDTEND:20270701T190000Z\nRRULE:FREQ=HOURLY\nnonsense\nEND:VEVENT"))
        #expect(file.unreadable == 1)
        #expect(file.ignored == 1)
        #expect(file.entries.count == 1)
        let event = try #require(Event(id: "event:3", own: [Field.source: file.entries[0].source]))
        #expect(event.hasUnknownRule)
        #expect(event.content.when == when("2027-07-02T19:00/PT0S/UTC"))
        // Changing something else keeps the rule.
        var content = event.content
        content.title = "Pills"
        #expect(event.edits(to: content) == [Field.title: "Pills"])
        #expect(throws: CalendarFile.Problem.notACalendar) { try CalendarFile("BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:1\nDTSTART:20270702\nSUMMARY:Cut off") }
    }

    @Test func theNewestVersionInAFileCounts() throws {
        let file = try CalendarFile(calendar("BEGIN:VEVENT\nUID:1\nSEQUENCE:1\nDTSTART:20270702\nSUMMARY:New\nEND:VEVENT\nBEGIN:VEVENT\nUID:1\nSEQUENCE:0\nDTSTART:20270702\nSUMMARY:Old\nEND:VEVENT"))
        #expect(file.entries.map(\.title) == ["New"])
    }

    private let me = CalendarFile.Sender(name: "Johannes Example", email: "me@example.com")

    @Test func anInvitationHasNothingPrivate() throws {
        var content = Content(title: "Dinner", when: when("2027-03-02T19:00/PT2H/Europe/Berlin"))
        content.notes = "She is sad about the cat"
        content.alerts = [15]
        content.guests = [Guest(name: "Hanna\r\nX-EVIL:1", email: "hanna@example.com", person: "person:1"), Guest(name: "Secret Owen")]
        let text = String(decoding: CalendarFile.invitation(Event.new(content), from: me, now: .now), as: UTF8.self)
        #expect(text.contains("METHOD:REQUEST"))
        for hidden in ["cat", "VALARM", "Secret", "person", "\nX-EVIL"] { #expect(!text.contains(hidden), "\(hidden)") }
        let read = try CalendarFile(text)
        #expect(read.entries[0].content?.guests.compactMap(\.email).sorted() == ["hanna@example.com", "me@example.com"])
    }

    @Test func anAnswerIsRead() throws {
        let event = try imported(calendar(choir, method: "REQUEST"))
        let file = try CalendarFile(CalendarFile.reply(to: event, on: day("2027-03-23"), .no, from: me, now: .now))
        let reply = try #require(file.replies.first)
        #expect((reply.uid, reply.email, reply.answer, reply.day, reply.sequence) == ("choir@example.com", "me@example.com", .no, day("2027-03-23"), 2))
        #expect(try CalendarFile(CalendarFile.reply(to: event, .maybe, from: me, now: .now)).replies.first?.day == nil)
    }

    @Test func oneDayIsCancelled() throws {
        let event = Event(id: "event:a", own: [Field.when: "2027-03-02T19:00/PT1H/Europe/Berlin", Field.repeats: "FREQ=WEEKLY", Field.title: "Choir"])!
        let file = try CalendarFile(CalendarFile.cancellation(event, on: day("2027-03-09"), from: me, now: .now))
        #expect(file.method == .cancel)
        #expect(file.entries.first?.onlyDays == [day("2027-03-09")])
        #expect(file.entries.first?.isCancelled == true)
        #expect(file.entries.first?.sequence == 1)
    }
}
