import CalendarCore
import UserNotifications

/// Notifications before events. They're planned on this device, so nothing has
/// to reach a server.
enum Alerts {
    private static let prefix = "event/"

    /// Plans the nearest ones again.
    static func plan(_ occurrences: [Occurrence], now: Date, phrases: Phrases) async {
        let items = AlertPlan.next(occurrences, after: now, zone: phrases.zone), center = UNUserNotificationCenter.current()
        // Asked only once there is something to say.
        if !items.isEmpty { guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return } }
        let wanted = Dictionary(items.map { (prefix + $0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let planned = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        guard !Task.isCancelled else { return }
        center.removePendingNotificationRequests(withIdentifiers: planned.filter { wanted[$0] == nil })
        for (id, item) in wanted {
            let content = UNMutableNotificationContent()
            content.title = Phrases.title(item.occurrence.content)
            // The day as it is when the notification comes.
            let then = Phrases(now: item.at, zone: phrases.zone, locale: phrases.locale)
            content.body = [then.whole(item.occurrence.content.when), item.occurrence.content.place.filled].compactMap(\.self).joined(separator: "\n")
            content.sound = .default
            content.userInfo = ["event": item.occurrence.id]
            // A moment, wherever the device is by then.
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, item.at.timeIntervalSinceNow), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
