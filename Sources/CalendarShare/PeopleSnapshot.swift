import CalendarCore
import Foundation

/// What the People app leaves for this one (docs/PEOPLE.md). People writes it,
/// and this app only reads it.
public struct PeopleSnapshot: Codable, Sendable, Equatable {
    /// A reader leaves a newer version alone.
    public static let version = 1
    public static let fileName = "people-1.sealed"

    /// Where a person's ``KnownPerson/photo`` is, next to the snapshot. `nil`
    /// for a name that People doesn't give, because it could lead anywhere.
    public static func photoPath(_ name: String) -> String? {
        let digits = name.utf8.prefix(32)
        guard name.hasSuffix(".sealed"), name.utf8.count == 39, digits.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return "photos/" + name
    }

    public var version: Int
    public var madeAt: Date
    public var people: [KnownPerson]

    public init(madeAt: Date, people: [KnownPerson]) { (version, self.madeAt, self.people) = (Self.version, madeAt, people) }

    /// `nil` when People isn't there, or hasn't shared anything yet.
    public static func read(_ file: SealedFile) throws -> PeopleSnapshot? {
        guard let snapshot = try file.read(PeopleSnapshot.self), snapshot.version == version else { return nil }
        return snapshot
    }
}
