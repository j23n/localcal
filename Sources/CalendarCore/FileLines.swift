import Foundation

/// A line of an iCalendar file: a name, parameters and a value.
struct FileLine: Hashable, Sendable {
    var name: String
    var parameters: [(name: String, values: [String])] = []
    /// As it's in the file. ``text`` is without the escapes.
    var value: String

    init(_ name: String, _ value: String, _ parameters: [(name: String, values: [String])] = []) { (self.name, self.value, self.parameters) = (name, value, parameters) }

    init?(_ line: Substring) {
        var rest = line
        guard let end = rest.firstIndex(where: { $0 == ":" || $0 == ";" }), end > rest.startIndex else { return nil }
        // Some apps group lines, as in `item1.SUMMARY`.
        name = rest[..<end].split(separator: ".").last.map { $0.uppercased() } ?? ""
        rest = rest[end...]
        while rest.first == ";" {
            rest.removeFirst()
            guard let equals = rest.firstIndex(of: "=") else { return nil }
            let parameter = rest[..<equals].uppercased()
            rest = rest[rest.index(after: equals)...]
            var values: [String] = []
            repeat {
                if rest.first == "," { rest.removeFirst() }
                if rest.first == "\"" {
                    rest.removeFirst()
                    guard let quote = rest.firstIndex(of: "\"") else { return nil }
                    values.append(String(rest[..<quote]))
                    rest = rest[rest.index(after: quote)...]
                } else {
                    let stop = rest.firstIndex { ",;:".contains($0) } ?? rest.endIndex
                    values.append(String(rest[..<stop]))
                    rest = rest[stop...]
                }
            } while rest.first == ","
            parameters.append((parameter, values))
        }
        guard rest.first == ":" else { return nil }
        value = String(rest.dropFirst())
    }

    subscript(_ parameter: String) -> String? { parameters.first { $0.name == parameter }?.values.first }

    var text: String {
        guard value.contains("\\") else { return value }
        var result = "", isEscaped = false
        for character in value {
            if isEscaped { result.append(character == "n" || character == "N" ? "\n" : character); isEscaped = false } else if character == "\\" { isEscaped = true } else { result.append(character) }
        }
        return result
    }

    static func escaped(_ text: String) -> String {
        text.replacing("\\", with: "\\\\").replacing(";", with: "\\;").replacing(",", with: "\\,").replacing("\r\n", with: "\\n").replacing("\n", with: "\\n").replacing("\r", with: "\\n")
    }

    /// One line of the file, cut after 75 bytes as the format asks.
    var folded: String {
        var line = name
        for (name, values) in parameters {
            line += ";" + name + "=" + values.map { value in
                // Quotes and line ends have no way to be there (RFC 5545, 3.2).
                let value = String(value.map { $0 == "\"" ? "'" : $0.isNewline ? " " : $0 })
                return value.contains(where: { ",;:".contains($0) }) ? "\"\(value)\"" : value
            }.joined(separator: ",")
        }
        // A value never brings a line of its own.
        line += ":" + String(value.filter { !$0.isNewline })
        var result = "", length = 0
        for character in line {
            let size = character.utf8.count
            if length + size > 75 { result += "\r\n "; length = 1 }
            result.append(character)
            length += size
        }
        return result + "\r\n"
    }

    static func == (a: FileLine, b: FileLine) -> Bool { a.folded == b.folded }
    func hash(into hasher: inout Hasher) { hasher.combine(folded) }
}

/// A part of an iCalendar file, from `BEGIN` to `END`.
struct FilePart: Hashable, Sendable {
    var name: String
    var lines: [FileLine] = []
    var parts: [FilePart] = []

    subscript(_ name: String) -> FileLine? { lines.first { $0.name == name } }
    func all(_ name: String) -> [FileLine] { lines.filter { $0.name == name } }

    var text: String { "BEGIN:\(name)\r\n" + lines.map(\.folded).joined() + parts.map(\.text).joined() + "END:\(name)\r\n" }

    /// The parts of a file. A line that makes no sense is left out.
    static func read(_ text: String) -> [FilePart] {
        var stack: [FilePart] = [], result: [FilePart] = []
        for line in unfolded(text) {
            guard let line = FileLine(line) else { continue }
            if line.name == "BEGIN" {
                guard stack.count < 8 else { continue }
                stack.append(FilePart(name: line.value.trimmingCharacters(in: .whitespaces).uppercased()))
            } else if line.name == "END" {
                let name = line.value.trimmingCharacters(in: .whitespaces).uppercased()
                guard stack.contains(where: { $0.name == name }) else { continue }
                // One that is missing its own end closes with this one.
                while let part = stack.popLast() {
                    if stack.isEmpty { result.append(part) } else { stack[stack.count - 1].parts.append(part) }
                    if part.name == name { break }
                }
            } else if !stack.isEmpty { stack[stack.count - 1].lines.append(line) }
        }
        return result
    }

    private static func unfolded(_ text: String) -> [Substring] {
        // Swift takes a line's end of two characters as one.
        var lines: [Substring] = []
        for line in text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline) {
            if let first = line.first, first == " " || first == "\t", !lines.isEmpty { lines[lines.count - 1] += line.dropFirst() } else { lines.append(line) }
        }
        return lines
    }
}

/// The time zones that files name.
enum FileZones {
    static func identifier(_ name: String, parts: [FilePart]) -> String? {
        if TimeZone(identifier: name) != nil { return name }
        if let known = windows[name] { return known }
        let part = parts.first { $0.name == "VTIMEZONE" && $0["TZID"]?.value == name }
        if let place = part?["X-LIC-LOCATION"]?.value, TimeZone(identifier: place) != nil { return place }
        // Such as `/freeassociation.sourceforge.net/Europe/Berlin`.
        let pieces = name.split(separator: "/")
        for count in [3, 2] where pieces.count > count {
            let end = pieces.suffix(count).joined(separator: "/")
            if TimeZone(identifier: end) != nil { return end }
        }
        // At least the right time in winter.
        guard let offset = part?.parts.first(where: { $0.name == "STANDARD" })?["TZOFFSETTO"]?.value, offset.count >= 5 else { return nil }
        let fixed = "GMT" + offset.prefix(5)
        return TimeZone(identifier: fixed) == nil ? nil : fixed
    }

    /// Outlook's names, from Unicode's CLDR.
    private static let windows: [String: String] = [
        "W. Europe Standard Time": "Europe/Berlin", "Central Europe Standard Time": "Europe/Budapest", "Central European Standard Time": "Europe/Warsaw", "Romance Standard Time": "Europe/Paris",
        "GMT Standard Time": "Europe/London", "Greenwich Standard Time": "Atlantic/Reykjavik", "E. Europe Standard Time": "Europe/Chisinau", "FLE Standard Time": "Europe/Kiev", "GTB Standard Time": "Europe/Bucharest",
        "Russian Standard Time": "Europe/Moscow", "Turkey Standard Time": "Europe/Istanbul", "Israel Standard Time": "Asia/Jerusalem", "South Africa Standard Time": "Africa/Johannesburg", "Egypt Standard Time": "Africa/Cairo",
        "W. Central Africa Standard Time": "Africa/Lagos", "E. Africa Standard Time": "Africa/Nairobi", "Morocco Standard Time": "Africa/Casablanca", "Arab Standard Time": "Asia/Riyadh", "Arabian Standard Time": "Asia/Dubai",
        "Iran Standard Time": "Asia/Tehran", "Pakistan Standard Time": "Asia/Karachi", "India Standard Time": "Asia/Kolkata", "Bangladesh Standard Time": "Asia/Dhaka", "SE Asia Standard Time": "Asia/Bangkok",
        "China Standard Time": "Asia/Shanghai", "Singapore Standard Time": "Asia/Singapore", "Taipei Standard Time": "Asia/Taipei", "Tokyo Standard Time": "Asia/Tokyo", "Korea Standard Time": "Asia/Seoul",
        "W. Australia Standard Time": "Australia/Perth", "Cen. Australia Standard Time": "Australia/Adelaide", "AUS Eastern Standard Time": "Australia/Sydney", "E. Australia Standard Time": "Australia/Brisbane",
        "Tasmania Standard Time": "Australia/Hobart", "New Zealand Standard Time": "Pacific/Auckland", "Hawaiian Standard Time": "Pacific/Honolulu", "Alaskan Standard Time": "America/Anchorage",
        "Pacific Standard Time": "America/Los_Angeles", "US Mountain Standard Time": "America/Phoenix", "Mountain Standard Time": "America/Denver", "Central Standard Time": "America/Chicago",
        "Canada Central Standard Time": "America/Regina", "Central America Standard Time": "America/Guatemala", "Central Standard Time (Mexico)": "America/Mexico_City", "Eastern Standard Time": "America/New_York",
        "US Eastern Standard Time": "America/Indiana/Indianapolis", "SA Pacific Standard Time": "America/Bogota", "Atlantic Standard Time": "America/Halifax", "Newfoundland Standard Time": "America/St_Johns",
        "E. South America Standard Time": "America/Sao_Paulo", "Argentina Standard Time": "America/Argentina/Buenos_Aires", "Pacific SA Standard Time": "America/Santiago", "SA Western Standard Time": "America/La_Paz",
    ]

    /// A `VTIMEZONE` with every change of the clocks in the years that matter.
    /// Other apps then don't need to know the name.
    static func part(_ identifier: String, from: Date, to: Date) -> FilePart? {
        guard let zone = TimeZone(identifier: identifier) else { return nil }
        struct Change: Hashable { var from: Int, to: Int, isSummer: Bool }
        func offset(_ seconds: Int) -> String {
            let all = abs(seconds)
            return (seconds < 0 ? "-" : "+") + Day.padded(all / 3600, 2) + Day.padded(all / 60 % 60, 2) + (all % 60 == 0 ? "" : Day.padded(all % 60, 2))
        }
        func observance(_ change: Change, _ times: [LocalTime]) -> FilePart {
            var part = FilePart(name: change.isSummer ? "DAYLIGHT" : "STANDARD")
            part.lines = [FileLine("DTSTART", Stamp.text(times[0])), FileLine("TZOFFSETFROM", offset(change.from)), FileLine("TZOFFSETTO", offset(change.to))]
            if times.count > 1 { part.lines.append(FileLine("RDATE", times.dropFirst().map { Stamp.text($0) }.joined(separator: ","))) }
            return part
        }
        var date = from.addingTimeInterval(-86400 * 370)
        let first = zone.secondsFromGMT(for: date)
        var order = [Change(from: first, to: first, isSummer: zone.isDaylightSavingTime(for: date))], times = [order[0]: [LocalTime(date, in: zone)]]
        while let next = zone.nextDaylightSavingTimeTransition(after: date), next < to, next > date {
            let before = zone.secondsFromGMT(for: next.addingTimeInterval(-1)), after = zone.secondsFromGMT(for: next)
            let change = Change(from: before, to: after, isSummer: zone.isDaylightSavingTime(for: next))
            if times[change] == nil { order.append(change) }
            // By the clock as it was before.
            times[change, default: []].append(LocalTime(day: Day(number: 0), second: Int(next.timeIntervalSince1970) + before))
            date = next
        }
        var part = FilePart(name: "VTIMEZONE", lines: [FileLine("TZID", identifier)])
        part.parts = order.compactMap { change in times[change].map { observance(change, $0) } }
        return part
    }
}
