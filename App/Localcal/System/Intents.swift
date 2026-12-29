import AppIntents
import CalendarCore
import Foundation

/// "Add an event to Localcal"
struct AddEventIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Event"
    static let description = IntentDescription("Adds an event from a line such as “Dinner with Hanna Thursday 7pm”.")

    @Parameter(title: "Event", requestValueDialog: "What, with whom and when?") var text: String

    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$text)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await IntentProblem.model(), preferences = model.state.preferences
        var draft = Draft(on: nil, length: preferences.length, alert: preferences.alert, allDayAlert: preferences.allDayAlert, now: model.now, zone: model.zone)
        draft.type(text, now: model.now, isDayFirst: model.phrases.isDayFirst, directory: model.directory)
        guard draft.canSave else { throw IntentProblem.nothingToAdd }
        let changes = draft.changes()
        try await model.library.save(new: changes.new)
        model.syncModel.requestSync()
        return .result(dialog: "Added \(Phrases.title(draft.content)), \(model.phrases.whole(draft.content.when)).")
    }
}

/// "What's next in Localcal?"
struct NextEventIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Event"
    static let description = IntentDescription("Says what is next in your calendar.")

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await IntentProblem.model(), now = model.now
        let next = model.occurrences(in: model.today...(model.today + 31)).first { !$0.isAllDay && !$0.isCancelled && $0.interval.start > now }
        guard let next else { return .result(dialog: "Nothing is planned in the next month.") }
        return .result(dialog: "\(Phrases.title(next.content)), \(model.phrases.whole(next.content.when)).")
    }
}

/// "When do I see Hanna?"
struct SeePersonIntent: AppIntent {
    static let title: LocalizedStringResource = "When Do I See Someone"
    static let description = IntentDescription("Says when you see someone next.")

    @Parameter(title: "Name", requestValueDialog: "Whom?") var name: String

    static var parameterSummary: some ParameterSummary { Summary("When do I see \(\.$name)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await IntentProblem.model(), now = model.now, words = name.folded.split(separator: " ")
        let next = model.occurrences(in: model.today...(model.today + 366)).first { occurrence in
            occurrence.interval.start > now && !occurrence.isCancelled && occurrence.content.guests.contains { guest in
                let names = guest.name.folded.split(separator: " ")
                return words.allSatisfy(names.contains)
            }
        }
        guard let next else { return .result(dialog: "Nothing is planned with \(name).") }
        return .result(dialog: "\(Phrases.title(next.content)), \(model.phrases.whole(next.content.when)).")
    }
}

enum IntentProblem: Error, CustomLocalizedStringResourceConvertible {
    case notOpen, nothingToAdd

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notOpen: "Localcal can’t open your calendar right now. Open the app and try again."
        case .nothingToAdd: "Say what the event is, such as “Dinner with Hanna Thursday 7pm”."
        }
    }

    /// The app's model, once it has read the library.
    @MainActor static func model() async throws -> AppModel {
        for _ in 0..<100 {
            if let model = Launch.shared.model, model.opening != .loading { return model }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw notOpen
    }
}

struct LocalcalShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddEventIntent(), phrases: ["Add an event to \(.applicationName)", "New event in \(.applicationName)"], shortTitle: "Add Event", systemImageName: "calendar.badge.plus")
        AppShortcut(intent: NextEventIntent(), phrases: ["What’s next in \(.applicationName)", "Next event in \(.applicationName)"], shortTitle: "Next Event", systemImageName: "calendar")
        AppShortcut(intent: SeePersonIntent(), phrases: ["When do I see someone in \(.applicationName)"], shortTitle: "When Do I See Someone", systemImageName: "person.crop.circle")
    }
}
