import Foundation

extension CalendarFile {
    /// Someone an invitation comes from.
    public struct Sender: Hashable, Sendable, Codable {
        public var name: String
        public var email: String
        public init(name: String, email: String) { (self.name, self.email) = (name, email) }
    }

    /// Everything about these events, with the person's own notes, for a copy
    /// that belongs to them.
    public static func export(_ events: [Event], name: String? = nil, now: Date) -> Data {
        file(.publish, name: name, events.flatMap { parts($0, now: now, isPrivate: false) })
    }

    /// An invitation to all guests with an address, or to those of one day. It has
    /// no private notes, alerts or names of guests without an address.
    public static func invitation(_ event: Event, on day: Day? = nil, from sender: Sender, now: Date) -> Data {
        file(.request, days(event, day, sender: sender, now: now))
    }

    /// Says that an event, or one day of it, is off.
    public static func cancellation(_ event: Event, on day: Day? = nil, from sender: Sender, now: Date) -> Data {
        let parts = days(event, day, sender: sender, now: now).map { part in
            var part = part
            part.lines.removeAll { ["STATUS", "SEQUENCE"].contains($0.name) }
            part.lines += [FileLine("STATUS", "CANCELLED"), FileLine("SEQUENCE", String(event.sequence + 1))]
            return part
        }
        return file(.cancel, day == nil ? Array(parts.prefix(1)) : parts)
    }

    /// The person's answer to an invitation, for the one who sent it.
    public static func reply(to event: Event, on day: Day? = nil, _ answer: Guest.Answer, from sender: Sender, now: Date) -> Data {
        var part = FilePart(name: "VEVENT")
        let content = day.map { event.content(on: $0) } ?? event.content
        part.lines = [FileLine("UID", event.uid), FileLine("DTSTAMP", Stamp.text(now)), FileLine("SEQUENCE", String(event.sequence)), FileLine("SUMMARY", FileLine.escaped(content.title))]
        if let day { part.lines.append(line("RECURRENCE-ID", event.content.when.moved(to: day))) }
        part.lines += times(content.when)
        if let organizer = event.organizer, let email = organizer.email { part.lines.append(FileLine("ORGANIZER", "mailto:" + email, [("CN", [organizer.name])])) }
        part.lines.append(FileLine("ATTENDEE", "mailto:" + sender.email, [("CN", [sender.name]), ("PARTSTAT", [status(answer)])]))
        return file(.reply, [part])
    }

    private static func status(_ answer: Guest.Answer?) -> String {
        switch answer { case .yes: "ACCEPTED"; case .no: "DECLINED"; case .maybe: "TENTATIVE"; case nil: "NEEDS-ACTION" }
    }

    private static func days(_ event: Event, _ day: Day?, sender: Sender, now: Date) -> [FilePart] {
        let all = parts(event, now: now, isPrivate: true, sender: sender)
        guard let day else { return all }
        let id = line("RECURRENCE-ID", event.content.when.moved(to: day))
        if let part = all.first(where: { $0["RECURRENCE-ID"] == id }) { return [part] }
        return [self.day(day, of: event, now: now, isPrivate: true, sender: sender)]
    }

    private static func file(_ method: Method, name: String? = nil, _ parts: [FilePart]) -> Data {
        var calendar = FilePart(name: "VCALENDAR", lines: [FileLine("VERSION", "2.0"), FileLine("PRODID", "-//j23n//Days//EN"), FileLine("CALSCALE", "GREGORIAN"), FileLine("METHOD", method.rawValue)])
        if let name { calendar.lines.append(FileLine("X-WR-CALNAME", FileLine.escaped(name))) }
        var zones: [String: (from: Date, to: Date)] = [:]
        for part in parts {
            for line in part.lines {
                guard let name = line["TZID"], case let .local(time)? = line.value.split(separator: ",").first.flatMap({ Stamp($0) }) else { continue }
                let date = time.date(in: TimeZone(identifier: name) ?? .gmt)
                // A series that goes on is right for as long as anyone plans.
                let end = date.addingTimeInterval(86400 * 366 * (part["RRULE"] == nil ? 2 : 20)), known = zones[name]
                zones[name] = (min(known?.from ?? date, date), max(known?.to ?? end, end))
            }
        }
        calendar.parts = zones.sorted { $0.key < $1.key }.compactMap { FileZones.part($0.key, from: $0.value.from, to: $0.value.to) } + parts
        return Data(calendar.text.utf8)
    }

    private static func line(_ name: String, _ when: When) -> FileLine {
        switch when {
        case let .allDay(day, _): FileLine(name, Stamp.text(day), [("VALUE", ["DATE"])])
        case let .time(time, _, zone):
            switch zone {
            case nil: FileLine(name, Stamp.text(time))
            case "UTC"?, "GMT"?: FileLine(name, Stamp.text(time) + "Z")
            case let zone?: FileLine(name, Stamp.text(time), [("TZID", [zone])])
            }
        }
    }

    private static func times(_ when: When) -> [FileLine] {
        switch when {
        case let .allDay(day, days): [line("DTSTART", when), FileLine("DTEND", Stamp.text(day + days), [("VALUE", ["DATE"])])]
        case let .time(_, length, _): [line("DTSTART", when), FileLine("DURATION", Duration.text(length))]
        }
    }

    /// What this app writes itself. Everything else in an event's source goes
    /// along as it was.
    private static let written: Set<String> = ["UID", "DTSTAMP", "SEQUENCE", "DTSTART", "DTEND", "DURATION", "SUMMARY", "LOCATION", "GEO", "X-APPLE-STRUCTURED-LOCATION", "DESCRIPTION", "URL", "RRULE", "EXDATE", "RDATE",
                                               "STATUS", "ORGANIZER", "ATTENDEE", "RECURRENCE-ID"]

    /// The event, and each day of it that differs.
    private static func parts(_ event: Event, now: Date, isPrivate: Bool, sender: Sender? = nil) -> [FilePart] {
        let when = event.content.when
        var master = part(event, event.content, notes: event.fileNotes, now: now, isPrivate: isPrivate, sender: sender)
        if let source = event[Field.source], !isPrivate, let old = FilePart.read(source).first?.parts.first(where: { $0.name == "VEVENT" && $0["RECURRENCE-ID"] == nil }) {
            master.lines += old.lines.filter { !written.contains($0.name) }
        }
        if let rule = event.content.rule {
            let text = rule.text { day in
                // The end of a series with a time has to be a moment.
                guard case let .time(time, _, zone) = when else { return Stamp.text(day) }
                let last = LocalTime(day: day, second: time.second)
                return zone == nil ? Stamp.text(last) : Stamp.text(last.date(in: when.timeZone(or: .gmt)))
            }
            master.lines.append(FileLine("RRULE", text))
        } else if let text = event[Field.repeats] { master.lines.append(FileLine("RRULE", text)) }
        for day in event.skips.sorted() { master.lines.append(line("EXDATE", when.moved(to: day))) }
        for day in event.extras.sorted() { master.lines.append(line("RDATE", when.moved(to: day))) }
        return [master] + event.changes.keys.sorted().filter { !event.skips.contains($0) && event.has($0) }.map { day($0, of: event, now: now, isPrivate: isPrivate, sender: sender) }
    }

    private static func day(_ day: Day, of event: Event, now: Date, isPrivate: Bool, sender: Sender?) -> FilePart {
        var part = part(event, event.content(on: day), notes: event.fileNotes(on: day), now: now, isPrivate: isPrivate, sender: sender)
        part.lines.insert(line("RECURRENCE-ID", event.content.when.moved(to: day)), at: 1)
        if event.isCancelled(on: day) { part.lines.append(FileLine("STATUS", "CANCELLED")) }
        return part
    }

    private static func part(_ event: Event, _ content: Content, notes fileNotes: String, now: Date, isPrivate: Bool, sender: Sender?) -> FilePart {
        var part = FilePart(name: "VEVENT", lines: [FileLine("UID", event.uid), FileLine("DTSTAMP", Stamp.text(now)), FileLine("SEQUENCE", String(event.sequence))])
        part.lines += times(content.when)
        func add(_ name: String, _ text: String) { if let text = text.filled { part.lines.append(FileLine(name, FileLine.escaped(text))) } }
        add("SUMMARY", content.title)
        add("LOCATION", content.place)
        if let spot = content.spot {
            part.lines.append(FileLine("GEO", "\(spot.latitude);\(spot.longitude)"))
            // Apple's calendar shows a map for this one only.
            part.lines.append(FileLine("X-APPLE-STRUCTURED-LOCATION", "geo:" + spot.description, [("VALUE", ["URI"]), ("X-TITLE", [content.place])]))
        }
        if let link = content.link.filled { part.lines.append(FileLine("URL", link)) }
        if !isPrivate { add("DESCRIPTION", [fileNotes, content.notes].compactMap(\.filled).joined(separator: "\n\n")) }
        if let sender {
            part.lines.append(FileLine("ORGANIZER", "mailto:" + sender.email, [("CN", [sender.name])]))
            part.lines.append(FileLine("ATTENDEE", "mailto:" + sender.email, [("CN", [sender.name]), ("PARTSTAT", ["ACCEPTED"])]))
        } else if let organizer = event.organizer, let email = organizer.email { part.lines.append(FileLine("ORGANIZER", "mailto:" + email, [("CN", [organizer.name])])) }
        for guest in content.guests {
            guard let email = guest.email else {
                // Only a file that stays with the person names them all.
                if !isPrivate { part.lines.append(FileLine("ATTENDEE", "urn:uuid:" + guest.id, [("CN", [guest.name]), ("PARTSTAT", [status(guest.answer)])])) }
                continue
            }
            var parameters = [("CN", [guest.name]), ("PARTSTAT", [status(guest.answer)])]
            if sender != nil { parameters.append(("RSVP", ["TRUE"])) }
            part.lines.append(FileLine("ATTENDEE", "mailto:" + email, parameters))
        }
        if !isPrivate {
            for minutes in content.alerts.sorted() {
                part.parts.append(FilePart(name: "VALARM", lines: [FileLine("ACTION", "DISPLAY"), FileLine("DESCRIPTION", FileLine.escaped(content.title.filled ?? "Event")), FileLine("TRIGGER", Duration.text(-minutes * 60))]))
            }
        }
        return part
    }
}
