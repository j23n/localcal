import Automerge
import CalendarCore
import Crypto
import Foundation
import SyncKit

/// The kinds of entities (docs/DATA.md).
enum Kind {
    static let event = "event", calendar = "calendar", mark = "mark", setting = "setting", gone = "gone"
}

extension SyncApp {
    /// This app's part of the store. The ID never changes once anything has
    /// synced: other devices would no longer find the library.
    static func localcal(id: String) -> SyncApp {
        SyncApp(id: id) { entity in [Kind.event, Kind.mark].contains(entity.kind) ? notes : nil }
    }

    /// Notes merge word by word only when all devices write into the same text.
    /// So every event starts with one that is the same everywhere.
    static let notes = Genesis("notes-1") { _ = try $0.putObject(obj: .ROOT, key: Field.notes, ty: .Text) }
}

/// Reads and edits documents. Each is a map of texts. Only notes are a text that
/// several devices can edit at once.
enum EntityDocument {
    static func read(_ document: Document) throws -> (fields: Fields, others: [String: [String]]) {
        var fields: Fields = [:], others: [String: [String]] = [:]
        for key in document.keys(obj: .ROOT) {
            guard let value = try document.get(obj: .ROOT, key: key).flatMap({ text($0, in: document) }) else { continue }
            if key == Field.notes, value.isEmpty { continue }
            fields[key] = value
            guard key == Field.when || key.hasSuffix("." + Field.when) else { continue }
            let all = try document.getAll(obj: .ROOT, key: key).compactMap { text($0, in: document) }
            if Set(all).count > 1 { others[key] = Array(Set(all)).sorted() }
        }
        return (fields, others)
    }

    /// - Parameter was: what the notes said when the person began to edit them.
    static func write(_ edits: [String: String?], was: String = "", to document: Document) throws {
        for (key, value) in edits.sorted(by: { $0.key < $1.key }) {
            if Field.isText(key) {
                let now = value ?? ""
                let object: ObjId
                if case let .Object(known, .Text) = try document.get(obj: .ROOT, key: key) { object = known } else { object = try document.putObject(obj: .ROOT, key: key, ty: .Text) }
                let current = try document.text(obj: object)
                if current != now { try document.updateText(obj: object, value: current == was ? now : TextMerge.merge(now, into: current, from: was)) }
                continue
            }
            let current = try document.getAll(obj: .ROOT, key: key)
            guard let value else {
                if !current.isEmpty { try document.delete(obj: .ROOT, key: key) }
                continue
            }
            // Writing the one that counts again settles what two devices wrote.
            if current.count == 1, let only = current.first, text(only, in: document) == value { continue }
            try document.put(obj: .ROOT, key: key, value: .String(value))
        }
    }

    private static func text(_ value: Value, in document: Document) -> String? {
        switch value {
        case let .Scalar(.String(text)): text
        case let .Object(object, .Text): try? document.text(obj: object)
        default: nil
        }
    }
}

/// Puts one person's edit into a text that another device has changed.
enum TextMerge {
    /// Makes the change from `was` to `now` in `current`.
    static func merge(_ now: String, into current: String, from was: String) -> String {
        let old = words(was), new = words(now)
        var text = words(current), start = 0, end = 0
        let shorter = min(old.count, new.count)
        while start < shorter, old[start] == new[start] { start += 1 }
        while end < shorter - start, old[old.count - 1 - end] == new[new.count - 1 - end] { end += 1 }
        let removed = old[start..<(old.count - end)], added = new[start..<(new.count - end)]
        // Counted from the start and from the end, one of which the other edit
        // may have moved.
        let fromStart = start, fromEnd = text.count - old.count + start
        func distance(_ place: Int) -> Int { min(abs(place - fromStart), abs(place - fromEnd)) }
        if removed.isEmpty {
            let isSameBefore = text.starts(with: old[..<start])
            text.insert(contentsOf: added, at: isSameBefore ? start : max(0, min(text.count, fromEnd)))
            return text.joined()
        }
        let places = text.count < removed.count ? [] : (0...(text.count - removed.count)).filter { text[$0...].starts(with: removed) }
        guard let place = places.min(by: { distance($0) < distance($1) }) else { return current + added.joined() }
        text.replaceSubrange(place..<(place + removed.count), with: added)
        return text.joined()
    }

    /// Words, and what is between them.
    private static func words(_ text: String) -> [Substring] {
        var result: [Substring] = [], rest = text[...]
        while let first = rest.first {
            let isWord = first.isLetter || first.isNumber, word = isWord ? rest.prefix { $0.isLetter || $0.isNumber } : rest.prefix(1)
            result.append(word)
            rest = rest.dropFirst(word.count)
        }
        return result
    }
}

/// Names that every device works out the same way.
enum NaturalKey {
    static func id(_ kind: String, _ text: String) -> SyncKit.EntityID {
        let hash = SHA256.hash(data: Data(text.utf8)).prefix(16).map { byte in String(byte >> 4, radix: 16) + String(byte & 15, radix: 16) }.joined()
        return known(kind, "k/" + hash)
    }

    static func known(_ kind: String, _ name: String) -> SyncKit.EntityID {
        guard let id = SyncKit.EntityID(kind: kind, name: name) else { preconditionFailure("every kind and hash is a plain word") }
        return id
    }
}
