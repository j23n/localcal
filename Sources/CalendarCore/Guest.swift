import Foundation

/// Someone at an event: a person that People or Contacts knows, or only a name.
public struct Guest: Hashable, Sendable, Identifiable {
    public enum Answer: String, Sendable, Codable, CaseIterable { case yes, no, maybe }

    /// The same on every device, so that two devices which add someone at the
    /// same time don't add them twice.
    public let id: String
    public var name: String
    public var email: String?
    /// Who it is, as ``KnownPerson/id`` has it.
    public var person: String?
    public var answer: Answer?
    /// Which version of the event they were last sent.
    public var asked: Int?

    public init(name: String, email: String? = nil, person: String? = nil, answer: Answer? = nil, asked: Int? = nil) {
        let email = email.flatMap(Self.address)
        self.init(id: Self.id(name: name, email: email, person: person), name: name, email: email, person: person, answer: answer, asked: asked)
    }

    /// A name, an address, or a name with an address after it.
    init(typed text: String) {
        let words = text.split(separator: " ")
        guard let last = words.last, let email = Self.address(String(last)) else { self.init(name: text); return }
        self.init(name: words.dropLast().joined(separator: " ").filled ?? email, email: email)
    }

    init(id: String, name: String, email: String?, person: String?, answer: Answer?, asked: Int?) {
        (self.id, self.name, self.email, self.person, self.answer, self.asked) = (id, name, email, person, answer, asked)
    }

    private static func id(name: String, email: String?, person: String?) -> String {
        if let person { return "p" + Hash.text(person) }
        if let email { return "m" + Hash.text(email) }
        return "n" + Hash.text(name.folded)
    }

    /// An address without `mailto:` and in lower case. `nil` for something else.
    public static func address(_ text: String) -> String? {
        var address = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if address.hasPrefix("mailto:") { address = String(address.dropFirst(7)) }
        let halves = address.split(separator: "@", omittingEmptySubsequences: false)
        guard halves.count == 2, !halves[0].isEmpty, halves[1].contains("."), !halves[1].hasPrefix("."), !halves[1].hasSuffix("."),
              !address.contains(where: { $0.isWhitespace || $0.isNewline || ",;<>\"?&".contains($0) }) else { return nil }
        return address
    }

    public var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
    public var initials: String { name.initials }

    /// Which of the theme's eight colors they have. Someone from People has the
    /// same one there.
    public var color: Int {
        let known = person.flatMap { $0 == Self.nobody ? nil : $0 }
        return Int((Hash.value(known ?? name.folded) >> 32) % 8)
    }
}

/// FNV-1a, for names that have to be the same on every device and hide nothing.
public enum Hash {
    public static func value(_ text: String) -> UInt64 {
        text.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }
    public static func text(_ text: String) -> String {
        let digits = String(value(text), radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }
}

extension String {
    /// For comparing: without case and accents.
    public var folded: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    var initials: String {
        let words = split(whereSeparator: { $0.isWhitespace || $0 == "-" }).filter { $0.first?.isLetter ?? false }
        guard let first = words.first?.first else { return "?" }
        return (String(first) + (words.count > 1 ? words.last?.first.map(String.init) ?? "" : "")).uppercased()
    }

    /// `nil` when there's nothing in it.
    public var filled: String? {
        let text = trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
