import Foundation

/// Someone that People or Contacts knows. This app only reads them.
public struct KnownPerson: Hashable, Sendable, Identifiable, Codable {
    /// People's ID, or `contact:` and the one Contacts has.
    public var id: String
    public var name: String
    public var nickname: String?
    public var emails: [String] = []
    /// What tells two people with the same name apart, such as a company or
    /// where the person knows them from.
    public var detail: String?
    public var birthday: Birthday?

    // The rest only People has.

    /// Such as `Close`.
    public var circle: String?
    public var lastContact: Date?
    /// Since when it's time to be in touch again.
    public var dueSince: Date?
    /// The last note about them, when the person lets People share those.
    public var note: String?
    /// The name of the file with their photo. Another photo has another name.
    public var photo: String?

    public init(id: String, name: String, nickname: String? = nil, emails: [String] = [], detail: String? = nil, birthday: Birthday? = nil, circle: String? = nil, lastContact: Date? = nil, dueSince: Date? = nil, note: String? = nil, photo: String? = nil) {
        (self.id, self.name, self.nickname, self.emails, self.detail, self.birthday) = (id, name, nickname, emails, detail, birthday)
        (self.circle, self.lastContact, self.dueSince, self.note, self.photo) = (circle, lastContact, dueSince, note, photo)
    }

    /// What the ID of someone from Contacts starts with.
    public static let contactPrefix = "contact:"

    public var guest: Guest { Guest(name: name, email: emails.first, person: id) }
    public var firstName: String { nickname ?? name.split(separator: " ").first.map(String.init) ?? name }
}

/// A birthday, often without the year.
public struct Birthday: Hashable, Sendable, Codable {
    public var year: Int?
    public var month: Int
    public var day: Int
    public init?(year: Int? = nil, month: Int, day: Int) {
        // 2024 has a February 29.
        guard Day(2024, month, day) != nil else { return nil }
        (self.year, self.month, self.day) = (year, month, day)
    }

    /// On February 28 in a year without a 29th.
    public func day(in year: Int) -> Day? { Day(year, month, day) ?? Day(year, 2, 28) }
}

/// Everyone the app can find, and how often each was at an event.
public struct Directory: Sendable {
    public enum Source: Hashable, Sendable { case none, contacts, people }

    public let source: Source
    public let people: [KnownPerson]
    private let byID: [String: KnownPerson]
    private let byEmail: [String: String]
    /// Without the names that several people have.
    private let byName: [String: String]
    private let met: [String: Int]

    public init(_ people: [KnownPerson] = [], source: Source = .none, events: [Event] = []) {
        (self.source, self.people) = (source, people)
        byID = Dictionary(people.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        byEmail = Dictionary(people.flatMap { person in person.emails.compactMap(Guest.address).map { ($0, person.id) } }, uniquingKeysWith: { a, _ in a })
        byName = Dictionary(grouping: people) { $0.name.folded }.compactMapValues { $0.count == 1 ? $0[0].id : nil }
        var met: [String: Int] = [:]
        for event in events { for guest in event.content.guests { if let person = guest.person ?? guest.email.flatMap({ [byEmail] in byEmail[$0] }) { met[person, default: 0] += event.isRepeating ? 5 : 1 } } }
        self.met = met
    }

    public subscript(_ id: String) -> KnownPerson? { byID[id] }

    /// Who a guest is, by the link that the person made or by the address. Someone
    /// who was picked from Contacts is found in People by their whole name, if
    /// only one person there has it.
    public func person(for guest: Guest) -> KnownPerson? {
        if let id = guest.person, let person = byID[id] { return person }
        if let person = guest.email.flatMap({ byEmail[$0] }).flatMap({ byID[$0] }) { return person }
        return isFromContacts(guest) ? byName[guest.name.folded].flatMap { byID[$0] } : nil
    }

    /// Whether they were picked from Contacts before People was there.
    func isFromContacts(_ guest: Guest) -> Bool { source == .people && guest.person?.hasPrefix(KnownPerson.contactPrefix) == true }

    /// The people a typed text can mean, the likeliest first. Each word starts a
    /// word of their name, nickname, detail or address.
    public func find(_ text: String) -> [KnownPerson] {
        let words = text.folded.split(separator: " ")
        guard !words.isEmpty else { return people.sorted(by: isLikelier) }
        return people.compactMap { person -> (KnownPerson, Int)? in
            let name = person.name.folded, names = Self.parts(name) + [person.nickname?.folded].compactMap(\.self)
            let more = Self.parts(person.detail?.folded ?? "") + person.emails.map { $0.lowercased() } + [person.circle?.folded].compactMap(\.self)
            guard words.allSatisfy({ word in (names + more).contains { $0.hasPrefix(word) } }), words.contains(where: { word in names.contains { $0.hasPrefix(word) } }) || words.count == 1 else { return nil }
            // A whole name comes before the start of a longer one.
            let isWhole = words.allSatisfy { word in names.contains { $0 == word } }, isName = words.allSatisfy { word in names.contains { $0.hasPrefix(word) } }
            return (person, name == text.folded ? 0 : isWhole ? 1 : isName ? 2 : 3)
        }.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : isLikelier($0.0, $1.0) }.map(\.0)
    }

    private static func parts(_ text: String) -> [String] { text.split { !$0.isLetter && !$0.isNumber }.map(String.init) + (text.isEmpty ? [] : [text]) }

    /// Whoever the person sees most, then whom they were last in touch with.
    private func isLikelier(_ a: KnownPerson, _ b: KnownPerson) -> Bool {
        let (x, y) = (met[a.id] ?? 0, met[b.id] ?? 0)
        if x != y { return x > y }
        if a.lastContact != b.lastContact { return (a.lastContact ?? .distantPast) > (b.lastContact ?? .distantPast) }
        return (a.name.folded, a.id) < (b.name.folded, b.id)
    }

    /// What a typed name means: one person, a question, or nobody known.
    public enum Match: Hashable, Sendable { case one(KnownPerson), several([KnownPerson]), nobody }

    public func match(_ name: String) -> Match {
        let text = name.folded, words = text.split(separator: " ")
        let found = find(name).filter { person in
            let names = Set(Self.parts(person.name.folded) + [person.nickname?.folded].compactMap(\.self))
            return words.allSatisfy { names.contains(String($0)) } || person.name.folded == text
        }
        // Two with the same name are a question, never a guess. A first name can
        // belong to someone whose whole name was typed.
        let exact = found.filter { $0.name.folded == text }
        if exact.count == 1, words.count > 1 { return .one(exact[0]) }
        return found.isEmpty ? .nobody : found.count == 1 ? .one(found[0]) : .several(found)
    }

    /// Whose birthday is on which of these days.
    public func birthdays(in range: ClosedRange<Day>) -> [(day: Day, person: KnownPerson, age: Int?)] {
        people.flatMap { person -> [(day: Day, person: KnownPerson, age: Int?)] in
            guard let birthday = person.birthday else { return [] }
            return (range.lowerBound.year...range.upperBound.year).compactMap { year in
                guard let day = birthday.day(in: year), range.contains(day) else { return nil }
                let age = birthday.year.map { year - $0 }.flatMap { $0 > 0 ? $0 : nil }
                return (day: day, person: person, age: age)
            }
        }.sorted { ($0.day, $0.person.name) < ($1.day, $1.person.name) }
    }

    /// Someone it's time to see who isn't in any event to come.
    public func toSee(_ agenda: Agenda, now: Date, zone: TimeZone, skipping skipped: Set<String> = []) -> KnownPerson? {
        let due = people.filter { $0.dueSince.map { $0 <= now } ?? false && !skipped.contains($0.id) }.sorted { ($0.dueSince ?? now, $0.id) < ($1.dueSince ?? now, $1.id) }
        return due.first { agenda.next(with: $0.id, after: now, zone: zone, within: 60) == nil }
    }
}
