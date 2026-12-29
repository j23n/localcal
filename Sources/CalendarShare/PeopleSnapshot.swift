import CalendarCore
import Foundation

/// What the People app leaves for this one (docs/PEOPLE.md). People writes it,
/// and this app only reads it.
public struct PeopleSnapshot: Codable, Sendable, Equatable {
    /// A reader leaves a newer version alone.
    public static let version = 1
    public static let fileName = "people-1.sealed"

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
