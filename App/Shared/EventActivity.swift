#if os(iOS)
import ActivityKit
import Foundation

/// An event on the lock screen, until it's over.
nonisolated struct EventActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var place: String?
        var start: Date
        var end: Date
    }

    /// The occurrence's ID.
    var id: String
    var color: Int?
}
#endif
