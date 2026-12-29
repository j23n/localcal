import CalendarCore
import Foundation
import Testing

let berlin = TimeZone(identifier: "Europe/Berlin")!
let newYork = TimeZone(identifier: "America/New_York")!

func day(_ text: String) -> Day { Day(text)! }
func when(_ text: String) -> When { When(text)! }
func moment(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

struct TimeTests {
    @Test func daysGoThereAndBack() {
        for number in stride(from: -400_000, to: 400_000, by: 97) {
            let day = Day(number: number), (year, month, date) = day.parts
            #expect(Day(year, month, date) == day)
            #expect(Day(day.description) == day)
        }
        #expect(Day(1970, 1, 1)?.number == 0)
        #expect(day("2026-12-29").weekday == .tuesday)
        #expect(Day(2027, 2, 29) == nil)
        #expect(Day("2027-2-9") == nil)
        #expect(day("2027-01-31").adding(months: 1) == day("2027-02-28"))
        #expect(day("2027-01-31").adding(months: -2) == day("2026-11-30"))
        #expect(day("2027-01-03").startOfWeek(.monday) == day("2026-12-28"))
        #expect(day("2027-01-03").startOfWeek(.sunday) == day("2027-01-03"))
    }

    @Test func aTimeKeepsItsClockWhenSummerTimeStarts() {
        // Clocks go from 2:00 to 3:00 on March 28, 2027, and back on October 31.
        #expect(LocalTime(day: day("2027-03-27"), hour: 19).date(in: berlin) == moment("2027-03-27T18:00:00Z"))
        #expect(LocalTime(day: day("2027-03-28"), hour: 19).date(in: berlin) == moment("2027-03-28T17:00:00Z"))
        #expect(LocalTime(day: day("2027-03-28"), hour: 2, minute: 30).date(in: berlin) == moment("2027-03-28T01:30:00Z"))
        #expect(LocalTime(day: day("2027-10-31"), hour: 2, minute: 30).date(in: berlin) == moment("2027-10-31T00:30:00Z"))
        #expect(LocalTime(day: day("2027-10-31"), hour: 3).date(in: berlin) == moment("2027-10-31T02:00:00Z"))
        #expect(LocalTime(moment("2027-03-28T17:00:00Z"), in: berlin).description == "2027-03-28T19:00")
    }

    @Test(arguments: ["2027-03-02T19:00/PT2H/Europe/Berlin", "2027-03-02T19:00/PT1H30M", "2027-03-02/P3D", "2027-03-02T09:00:30/PT0S/UTC", "2027-03-02T09:00/P1D"])
    func aTimeIsReadAsItWasWritten(_ text: String) { #expect(When(text)?.description == text) }

    @Test(arguments: ["", "2027-03-02", "2027-03-02/PT1H", "2027-02-30/P1D", "2027-03-02T25:00/PT1H", "2027-03-02T19:00/-PT1H", "2027-03-02T19:00/PT1H/", "2027-03-02/P0D", "2027-03-02/P99999D"])
    func aBrokenTimeIsNone(_ text: String) { #expect(When(text) == nil) }

    @Test func daysOfAnEvent() {
        #expect(when("2027-03-02T22:00/PT2H/Europe/Berlin").days(in: berlin) == day("2027-03-02")...day("2027-03-02"))
        #expect(when("2027-03-02T22:00/PT3H/Europe/Berlin").days(in: berlin) == day("2027-03-02")...day("2027-03-03"))
        #expect(when("2027-03-02T02:00/PT1H/Europe/Berlin").days(in: newYork) == day("2027-03-01")...day("2027-03-01"))
        #expect(when("2027-03-02/P2D").days(in: newYork) == day("2027-03-02")...day("2027-03-03"))
    }

    @Test func lengths() {
        #expect(Duration.seconds("-PT15M") == -900)
        #expect(Duration.seconds("P1W") == 604_800)
        #expect(Duration.seconds("P1DT12H") == 129_600)
        #expect(Duration.seconds("P") == nil)
        #expect(Duration.seconds("PT") == nil)
        #expect(Duration.seconds("P1H") == nil)
        #expect(Duration.text(5400) == "PT1H30M")
        #expect(Duration.text(-172_800) == "-P2D")
    }
}

struct RuleTests {
    /// Scripts/make-rule-fixtures.py wrote them with python-dateutil.
    @Test func rulesNameTheSameDaysAsDateutil() throws {
        let file = try #require(Bundle.module.url(forResource: "rules", withExtension: "txt", subdirectory: "Fixtures"))
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 600)
        for line in lines {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            let rule = try #require(Rule(parts[1]), "\(parts[1])")
            let days = rule.days(from: day(parts[0]), in: day("2025-01-01")...day("2031-12-31"))
            #expect(days.prefix(40).map(\.description).joined(separator: " ") == parts[2], "\(parts[0]) \(parts[1])")
            #expect(String(days.count) == parts[3], "\(parts[0]) \(parts[1])")
            #expect(Rule(rule.text()) == rule)
        }
    }

    @Test func theStartAlwaysCounts() {
        let days = Rule("FREQ=WEEKLY;BYDAY=MO;COUNT=3")!.days(from: day("2027-03-02"), in: day("2027-01-01")...day("2028-01-01"))
        #expect(days.map(\.description) == ["2027-03-02", "2027-03-08", "2027-03-15"])
    }

    @Test func aMomentEndsIt() {
        let rule = Rule("FREQ=DAILY;UNTIL=20270304T180000Z")!
        let time = LocalTime(day: day("2027-03-02"), hour: 19)
        let days = rule.days(from: time.day, in: day("2027-01-01")...day("2028-01-01")) { LocalTime(day: $0, second: time.second).date(in: berlin) <= $1 }
        #expect(days.count == 3)
    }

    @Test(arguments: ["", "FREQ=HOURLY", "FREQ=DAILY;BYHOUR=9,17", "FREQ=DAILY;INTERVAL=0", "FREQ=WEEKLY;BYDAY=XX", "FREQ=DAILY;COUNT=0", "FREQ=WEEKLY;BYDAY=2MO", "FREQ=MONTHLY;BYMONTHDAY=0", "BYDAY=MO"])
    func unknownRulesAreNone(_ text: String) { #expect(Rule(text) == nil) }

    @Test func aRuleThatNeverMatchesEnds() {
        #expect(Rule("FREQ=MONTHLY;BYMONTHDAY=31;BYMONTH=2")!.days(from: day("2027-03-02"), in: day("2027-01-01")...day("2050-01-01")).count == 1)
    }
}
