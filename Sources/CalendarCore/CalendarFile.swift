import Foundation

/// An iCalendar file (RFC 5545), read or to be written.
public struct CalendarFile: Sendable {
    public enum Method: String, Sendable { case publish = "PUBLISH", request = "REQUEST", reply = "REPLY", cancel = "CANCEL", other = "" }

    public enum Problem: Error, Equatable { case notACalendar, tooLarge }

    /// One event of the file, with the days of it that differ.
    public struct Entry: Hashable, Sendable {
        public let uid: String
        public let sequence: Int
        public let stamp: Date?
        /// All that the file has about it, to keep.
        public let source: String
        public let fields: Fields
        /// Set when the file has only single days of a series, by the day that
        /// the series has them on.
        public let onlyDays: Set<Day>
        public let isCancelled: Bool

        public var content: Content? { Content(fields.filter { !$0.value.isEmpty }) }
        public var title: String { fields[Field.title] ?? "" }

        /// Whether it's newer than another version of the same event (RFC 5546).
        public func isNewer(than other: Entry) -> Bool {
            (sequence, stamp ?? .distantPast) > (other.sequence, other.stamp ?? .distantPast)
        }
    }

    public var method: Method
    public var name: String?
    public var entries: [Entry]
    /// Events that have no time, or one that can't be read.
    public var unreadable = 0
    /// Tasks and journals, which this app doesn't keep.
    public var ignored = 0

    public static let largest = 50_000_000

    public init(_ data: Data) throws {
        guard data.count <= Self.largest else { throw Problem.tooLarge }
        var text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: Unicode.ASCII.self)
        if text.contains("\u{FFFD}"), let latin = String(data: data, encoding: .isoLatin1) { text = latin }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        try self.init(text)
    }

    public init(_ text: String) throws {
        let calendars = FilePart.read(text).filter { $0.name == "VCALENDAR" }
        guard !calendars.isEmpty else { throw Problem.notACalendar }
        method = calendars.compactMap { $0["METHOD"]?.value.uppercased() }.first.map { Method(rawValue: $0) ?? .other } ?? .publish
        name = calendars.compactMap { $0["X-WR-CALNAME"]?.text.filled }.first
        entries = []
        for calendar in calendars {
            var order: [String] = [], groups: [String: [FilePart]] = [:]
            for part in calendar.parts {
                if part.name == "VEVENT" {
                    // Without a UID, the same content is the same event.
                    let uid = part["UID"]?.value.filled ?? "none-" + Hash.text(part.lines.filter { !["DTSTAMP", "CREATED", "LAST-MODIFIED"].contains($0.name) }.map(\.folded).joined())
                    if groups[uid] == nil { order.append(uid) }
                    groups[uid, default: []].append(part)
                } else if part.name != "VTIMEZONE" { ignored += 1 }
            }
            let zones = calendar.parts.filter { $0.name == "VTIMEZONE" }
            for uid in order { if let parts = groups[uid], let entry = Self.entry(uid, parts, zones: zones) { entries.append(entry) } else { unreadable += 1 } }
        }
    }

    /// What an event's ``Field/source`` says.
    static func fields(ofSource source: String) -> Fields? { (try? CalendarFile(source))?.entries.first?.fields }

    /// What one that's in the library already came from.
    public static func entry(ofSource source: String) -> Entry? { (try? CalendarFile(source))?.entries.first }

    // MARK: Reading

    private static func entry(_ uid: String, _ parts: [FilePart], zones: [FilePart]) -> Entry? {
        func sequence(_ part: FilePart) -> Int { part["SEQUENCE"].flatMap { Int($0.value) } ?? 0 }
        func stamp(_ part: FilePart) -> Date? { (part["DTSTAMP"] ?? part["LAST-MODIFIED"]).flatMap { if case let .utc(date) = Stamp($0.value) { date } else { nil } } }
        func isOlder(_ a: FilePart, _ b: FilePart) -> Bool { (sequence(a), stamp(a) ?? .distantPast) < (sequence(b), stamp(b) ?? .distantPast) }
        // A file can have several versions of it.
        let master = parts.filter { $0["RECURRENCE-ID"] == nil }.max(by: isOlder)
        let days = parts.filter { $0["RECURRENCE-ID"] != nil }.sorted(by: isOlder)
        guard let first = master ?? days.last, let when = when(first, zones: zones) else { return nil }
        var fields = simpleFields(first, when: when, zones: zones), onlyDays: Set<Day> = []
        fields[Field.uid] = uid
        let zone = when.timeZone(or: .gmt)
        func day(_ line: FileLine, _ value: Substring) -> Day? {
            switch Stamp(value) {
            case let .day(day): return day
            case let .utc(date): return when.isAllDay ? Day(date, in: .gmt) : Day(date, in: zone)
            case let .local(time):
                guard !when.isAllDay, let name = line["TZID"], let other = FileZones.identifier(name, parts: zones), other != when.zone, let otherZone = TimeZone(identifier: other) else { return time.day }
                return Day(time.date(in: otherZone), in: zone)
            case nil: return nil
            }
        }
        for line in first.all("EXDATE") { for value in line.value.split(separator: ",") { if let day = day(line, value) { fields[Field.skip(day)] = "1" } } }
        for line in first.all("RDATE") {
            for value in line.value.split(separator: ",") { if let day = day(line, value.split(separator: "/").first ?? value) { fields[Field.extra(day)] = "1" } }
        }
        // An invitation to some days of a series, without the series.
        if master == nil {
            if let line = first["RECURRENCE-ID"], let day = day(line, line.value[...]) { onlyDays.insert(day) }
        }
        for part in days {
            guard let line = part["RECURRENCE-ID"], let day = day(line, line.value[...]) else { continue }
            if master == nil { onlyDays.insert(day) }
            if master == nil, part == first { continue }
            var change = simpleFields(part, when: Self.when(part, zones: zones) ?? when.moved(to: day), zones: zones)
            var usual = fields.filter { Field.isForDay($0.key) }
            usual[Field.when] = when.moved(to: day).description
            // What the series has and this day doesn't is gone on that day.
            for key in usual.keys where change[key] == nil { change[key] = "" }
            for (key, value) in change where Field.isForDay(key) && (usual[key] ?? "") != value { fields[Field.change(day, key)] = value }
        }
        let source = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\n" + usedZones(parts, zones).map(\.text).joined() + ([master].compactMap(\.self) + days).map(\.text).joined() + "END:VCALENDAR\r\n"
        return Entry(uid: uid, sequence: parts.map(sequence).max() ?? 0, stamp: parts.compactMap(stamp).max(), source: source, fields: fields, onlyDays: onlyDays,
                     isCancelled: first["STATUS"]?.value.uppercased() == "CANCELLED")
    }

    /// Only the zones that Foundation doesn't know have to be kept.
    private static func usedZones(_ parts: [FilePart], _ zones: [FilePart]) -> [FilePart] {
        let names = Set(parts.flatMap(\.lines).compactMap { $0["TZID"] }).filter { TimeZone(identifier: $0) == nil }
        return zones.filter { $0["TZID"].map { names.contains($0.value) } ?? false }
    }

    private static func when(_ part: FilePart, zones: [FilePart]) -> When? {
        guard let line = part["DTSTART"], let start = Stamp(line.value) else { return nil }
        let length = part["DURATION"].flatMap { Duration.seconds($0.value) }.map { max(0, $0) }
        let end = part["DTEND"].flatMap { line in Stamp(line.value).map { ($0, line["TZID"].flatMap { FileZones.identifier($0, parts: zones) }) } }
        func limited(_ seconds: Int) -> Int { min(max(0, seconds), When.longest * 86400) }
        if case let .day(day) = start {
            var days = length.map { max(1, $0 / 86400) } ?? 1
            if case let .day(last)? = end?.0 { days = max(1, last - day) }
            return .allDay(start: day, days: min(days, When.longest))
        }
        var time: LocalTime, zone: String?
        switch start {
        case let .local(local): (time, zone) = (local, line["TZID"].flatMap { FileZones.identifier($0, parts: zones) })
        case let .utc(date): (time, zone) = (LocalTime(date, in: .gmt), "UTC")
        case .day: return nil
        }
        // Some apps write the calendar's zone once for all.
        if time.second % 60 != 0 { time = LocalTime(day: time.day, second: time.second / 60 * 60) }
        func date(_ stamp: Stamp, _ zone: String?) -> Date {
            switch stamp {
            case let .utc(date): date
            case let .local(time): time.date(in: zone.flatMap(TimeZone.init(identifier:)) ?? .gmt)
            case let .day(day): LocalTime(day: day, second: 0).date(in: zone.flatMap(TimeZone.init(identifier:)) ?? .gmt)
            }
        }
        let from = time.date(in: zone.flatMap(TimeZone.init(identifier:)) ?? .gmt)
        let seconds = length ?? end.map { limited(Int(date($0.0, $0.1 ?? zone).timeIntervalSince(from).rounded())) } ?? 0
        return .time(start: time, length: limited(seconds), zone: zone)
    }

    private static func simpleFields(_ part: FilePart, when: When, zones: [FilePart]) -> Fields {
        var fields: Fields = [Field.when: when.description]
        fields[Field.title] = part["SUMMARY"]?.text.filled
        fields[Field.place] = part["LOCATION"]?.text.filled
        if let place = fields[Field.place], let spot = part["GEO"].flatMap({ Spot($0.value) }) ?? part["X-APPLE-STRUCTURED-LOCATION"].flatMap({ $0.value.hasPrefix("geo:") ? Spot($0.value.dropFirst(4)) : nil }) { fields[Field.spot] = spot.saved(for: place) }
        fields[Field.fileNotes] = part["DESCRIPTION"]?.text.filled
        fields[Field.link] = (part["URL"] ?? part["CONFERENCE"])?.value.filled
        fields[Field.repeats] = part["RRULE"]?.value.filled
        fields[Field.status] = part["STATUS"]?.value.uppercased().filled
        fields[Field.sequence] = part["SEQUENCE"].flatMap { Int($0.value) }.map(String.init)
        if let line = part["ORGANIZER"], let email = Guest.address(line.value) {
            fields[Field.organizerEmail] = email
            fields[Field.organizerName] = line["CN"]?.filled
        }
        for line in part.all("ATTENDEE") {
            let email = Guest.address(line.value)
            guard let name = line["CN"]?.filled ?? email, line["CUTYPE"].map({ !["RESOURCE", "ROOM"].contains($0.uppercased()) }) ?? true else { continue }
            let guest = Guest(name: name, email: email, answer: line["PARTSTAT"].flatMap(answer)), key = Field.guest + guest.id + "."
            fields[key + "name"] = guest.name
            fields[key + "email"] = guest.email
            fields[key + "answer"] = guest.answer?.rawValue
        }
        for alarm in part.parts where alarm.name == "VALARM" {
            guard let trigger = alarm["TRIGGER"], trigger["RELATED"]?.uppercased() != "END", alarm["ACTION"]?.value.uppercased() != "NONE", let seconds = Duration.seconds(trigger.value), seconds <= 0 else { continue }
            fields[Field.alert(-seconds / 60)] = "1"
        }
        return fields
    }

    private static func answer(_ text: String) -> Guest.Answer? {
        switch text.uppercased() { case "ACCEPTED": .yes; case "DECLINED": .no; case "TENTATIVE": .maybe; default: nil }
    }

    // MARK: Answers

    /// What a guest answered to an invitation.
    public struct Reply: Hashable, Sendable {
        public let uid: String
        public let email: String
        public let name: String?
        public let answer: Guest.Answer
        public let day: Day?
        /// Which version of the event they answered to.
        public let sequence: Int
        public let title: String
    }

    /// The answers in a file that a guest's calendar sent.
    public var replies: [Reply] {
        guard method == .reply else { return [] }
        return entries.flatMap { entry -> [Reply] in
            let content = entry.content
            return (content?.guests ?? []).compactMap { guest in
                guard let email = guest.email, let answer = guest.answer else { return nil }
                return Reply(uid: entry.uid, email: email, name: guest.name == email ? nil : guest.name, answer: answer, day: entry.onlyDays.first, sequence: entry.sequence, title: entry.title)
            }
        }
    }
}
