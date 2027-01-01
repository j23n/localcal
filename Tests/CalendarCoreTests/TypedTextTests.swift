import CalendarCore
import Foundation
import Testing

/// Tuesday, December 29, 2026.
private let today = day("2026-12-29")

struct TypedTextTests {
    @Test(arguments: [
        ("Dinner with Hanna Thu 7pm at Lokal", "Dinner|Hanna|Lokal|2026-12-31T19:00/PT1H"),
        ("Dinner with Hanna and Owen Marsh tomorrow 19:30-21:00", "Dinner|Hanna,Owen Marsh||2026-12-30T19:30/PT1H30M"),
        ("lunch 12-1pm Friday", "Lunch|||2027-01-01T12:00/PT1H"),
        ("Call 11-1pm today", "Call|||2026-12-29T11:00/PT2H"),
        ("Coffee tomorrow at 9", "Coffee|||2026-12-30T09:00/PT1H"),
        ("Drinks tonight at 9", "Drinks|||2026-12-29T21:00/PT1H"),
        ("Dentist Jan 14 8:15 for 30 min", "Dentist|||2027-01-14T08:15/PT30M"),
        ("Dentist on 14.1. at 8.15", "Dentist|||2027-01-14T08:15/PT1H"),
        ("Flight 2027-03-02 6:05am", "Flight|||2027-03-02T06:05/PT1H"),
        ("Trip to Rome 3 July to 12 July", "Trip to Rome|||2027-07-03/P10D"),
        ("Holiday next week for 5 days", "Holiday|||2027-01-04/P5D"),
        ("Birthday party Sat 24 Apr", "Birthday party|||2027-04-24/P1D"),
        ("Meet Owen at 7 Main Street tomorrow", "Meet Owen||7 Main Street|2026-12-30/P1D"),
        ("Yoga next Friday 18:00", "Yoga|||2027-01-08T18:00/PT1H"),
        ("Walk in 3 days", "Walk|||2027-01-01/P1D"),
        ("Lunch with mara@example.com", "Lunch|mara@example.com||2026-12-29T11:00/PT1H"),
        ("Lunch with Mara <Mara@example.com> and jonas@example.com Thu 1pm at Lokal", "Lunch|Mara mara@example.com,jonas@example.com|Lokal|2026-12-31T13:00/PT1H"),
        ("Lunch mara@example.com,jonas@example.com. 8pm", "Lunch|mara@example.com,jonas@example.com||2026-12-29T20:00/PT1H"),
        ("Dinner@Lokal 8pm", "Dinner||Lokal|2026-12-29T20:00/PT1H"),
        ("Dinner @ Lokal 8pm", "Dinner||Lokal|2026-12-29T20:00/PT1H"),
        ("Party 10pm to 2am Thursday", "Party|||2026-12-31T22:00/PT4H"),
        ("Read a book with Mia, Tom and Ada Friday noon", "Read a book|Mia,Tom,Ada||2027-01-01T12:00/PT1H"),
        ("Buy 12 eggs", "Buy 12 eggs|||2026-12-29T11:00/PT1H"),
        ("I sat in the sun", "I sat in the sun|||2026-12-29T11:00/PT1H"),
        ("March for climate 5/3 14:00", "March for climate|||2027-03-05T14:00/PT1H"),
        ("Conference all day tomorrow", "Conference|||2026-12-30/P1D"),
        ("", "|||2026-12-29T11:00/PT1H"),
    ])
    func aLineIsRead(_ text: String, _ expected: String) {
        let typed = TypedText(text, today: today), when = typed.when(now: moment("2026-12-29T09:06:00Z"), zone: berlin).description.replacing("/Europe/Berlin", with: "")
        #expect([typed.title, typed.names.joined(separator: ","), typed.place ?? "", when].joined(separator: "|") == expected)
    }

    @Test(arguments: [
        ("Choir every Tuesday 7pm", "Choir", "FREQ=WEEKLY;BYDAY=TU", "2026-12-29T19:00"),
        ("Yoga every Mon and Thu at 18:00 until March 31", "Yoga", "FREQ=WEEKLY;UNTIL=20270331;BYDAY=MO,TH", "2026-12-31T18:00"),
        ("Stand-up every weekday 9:15", "Stand-up", "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", "2026-12-29T09:15"),
        ("Rent monthly Jan 1", "Rent", "FREQ=MONTHLY", "2027-01-01"),
        ("Bins every other week tomorrow", "Bins", "FREQ=WEEKLY;INTERVAL=2", "2026-12-30"),
        ("Physio every 2 days 10 times 8am", "Physio", "FREQ=DAILY;INTERVAL=2;COUNT=10", "2026-12-29T08:00"),
    ])
    func repeatsAreRead(_ text: String, _ title: String, _ rule: String, _ start: String) {
        let typed = TypedText(text, today: today)
        #expect(typed.title == title)
        #expect(typed.rule?.text() == rule)
        #expect(typed.when(now: moment("2026-12-29T05:00:00Z"), zone: berlin).description.hasPrefix(start + "/"))
    }

    @Test func aMonthFirstWhereThatIsUsual() {
        #expect(TypedText("Dentist 3/5", today: today, dayFirst: false).day == day("2027-03-05"))
        #expect(TypedText("Dentist 3/25", today: today).day == day("2027-03-25"))
    }

    @Test func aTimeThatHasPassedIsTomorrow() {
        #expect(TypedText("Run 7am", today: today).when(now: moment("2026-12-29T09:00:00Z"), zone: berlin).day == today + 1)
    }

    @Test func anythingCanBeTyped() {
        // It never stops the app, whatever comes.
        let pieces = ["with", "at", "every", "7", "-", "7-", "-9pm", "Mon", "until", "for", "in", "99", "@", "31.2.", "and", ",", "🎂", "12/", "next", "Feb", "30", "half", ":", "7:99", "0", "from", "to"]
        var state: UInt64 = 7
        for _ in 0..<20_000 {
            let words = (0..<6).map { _ in state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return pieces[Int(state >> 33) % pieces.count] }
            let typed = TypedText(words.joined(separator: " "), today: today)
            #expect(When(typed.when(now: .now, zone: berlin).description) != nil, "\(words)")
        }
    }
}
