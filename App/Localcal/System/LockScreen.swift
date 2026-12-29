#if os(iOS)
import ActivityKit
import CalendarCore
import Foundation

/// Shows the next events on the lock screen from half an hour before they start.
enum LockScreen {
    private static let lead: TimeInterval = 1800

    static func plan(_ occurrences: [Occurrence], now: Date, color: (Occurrence) -> Int?) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // Only those that are near: the system keeps few, and each run plans again.
        let next = occurrences.filter { !$0.isAllDay && !$0.isCancelled && $0.myAnswer != .no && $0.interval.end > now && $0.interval.duration < 6 * 3600 && $0.interval.start < now.addingTimeInterval(86400) }.prefix(3)
        let wanted = Dictionary(next.map { ($0.id, state($0)) }, uniquingKeysWith: { a, _ in a })
        var there: Set<String> = []
        for activity in Activity<EventActivity>.activities {
            if let state = wanted[activity.attributes.id], there.insert(activity.attributes.id).inserted {
                if activity.content.state != state { await activity.update(ActivityContent(state: state, staleDate: state.end)) }
            } else { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        for occurrence in next where !there.contains(occurrence.id) {
            let content = ActivityContent(state: state(occurrence), staleDate: occurrence.interval.end), about = EventActivity(id: occurrence.id, color: color(occurrence)), start = occurrence.interval.start.addingTimeInterval(-lead)
            do {
                if start > now {
                    let alert = AlertConfiguration(title: "\(content.state.title)", body: "\(content.state.place ?? "Starts soon")", sound: .default)
                    _ = try Activity.request(attributes: about, content: content, pushType: nil, style: .standard, alertConfiguration: alert, start: start)
                } else { _ = try Activity.request(attributes: about, content: content) }
            } catch { AppModel.log.error("Couldn’t show an event on the lock screen: \(String(describing: type(of: error)), privacy: .public)") }
        }
    }

    private static func state(_ occurrence: Occurrence) -> EventActivity.ContentState {
        .init(title: Phrases.title(occurrence.content), place: occurrence.content.place.filled, start: occurrence.interval.start, end: occurrence.interval.end)
    }
}
#endif
