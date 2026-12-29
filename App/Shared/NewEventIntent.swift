import AppIntents
import Foundation

/// Opens the app with a new event. The control in Control Center runs it.
struct NewEventIntent: AppIntent {
    static let title: LocalizedStringResource = "New Event"
    static let description = IntentDescription("Opens Localcal with a new event.")
    static let openAppWhenRun = true
    /// The app sets this. The system runs the intent there, not in the widgets.
    @MainActor static var open: (() -> Void)?

    @MainActor func perform() async throws -> some IntentResult {
        Self.open?()
        return .result()
    }
}
