import AppIntents
import CalendarCore
import CalendarShare
import SwiftUI
import WidgetKit

@main
struct LocalcalWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        NextWidget()
        #if os(iOS)
        NewEventControl()
        EventActivityWidget()
        #endif
    }
}

struct GlanceEntry: TimelineEntry {
    let date: Date
    /// `nil` before the app wrote one.
    let glance: Glance?
    var zone = TimeZone.current

    var today: Day { Day(date, in: zone) }
    var phrases: Phrases { Phrases(now: date, zone: zone, locale: .current) }
    var left: [Glance.Item] { (glance?.left(at: date, zone: zone) ?? []).sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.id) < ($1.isAllDay ? 0 : 1, $1.start, $1.id) } }
    var next: Glance.Item? { glance?.next(at: date) }
    /// What is on now, or comes next.
    var current: Glance.Item? { left.first { !$0.isAllDay && $0.start <= date && $0.end > date } ?? next }
    var birthdays: [String] { (glance?.birthdays ?? []).filter { $0.day == today }.map(\.name) }

    /// Shown while someone picks a widget.
    static var example: GlanceEntry {
        let now = Date(), zone = TimeZone.current, today = Day(now, in: zone)
        func item(_ title: String, _ hours: Double, _ color: Int?, _ place: String?) -> Glance.Item {
            let start = now.addingTimeInterval(hours * 3600)
            return Glance.Item(id: title, title: title, place: place, start: start, end: start.addingTimeInterval(3600), firstDay: today, lastDay: today, isAllDay: false, color: color)
        }
        return GlanceEntry(date: now, glance: Glance(madeAt: now, items: [item("Lunch with Ines", 1, 5, "Café Linde"), item("Coffee with Hanna", 3, 6, "Harbor café"), item("Train with Mara", 5, 4, "Central station")], birthdays: []))
    }
}

struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { .example }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        completion(context.isPreview ? .example : GlanceEntry(date: Date(), glance: Self.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        let now = Date(), glance = Self.read(), dates = [now] + (glance?.changes(after: now, zone: .current) ?? [])
        // The system limits how many it keeps.
        completion(Timeline(entries: dates.prefix(40).map { GlanceEntry(date: $0, glance: glance) }, policy: .atEnd))
    }

    private static func read() -> Glance? { try? SharePlace.widgets?.file(Glance.fileName)?.read(Glance.self) }
}

// MARK: Today

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: GlanceProvider()) { TodayView(entry: $0).containerBackground(Theme.card, for: .widget) }
            .configurationDisplayName("Today").description("What is left of your day.").supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct TodayView: View {
    let entry: GlanceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let most = family == .systemLarge ? 7 : family == .systemMedium ? 3 : 2, items = entry.left
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(Phrases.name(entry.today.weekday)).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.accent)
                Spacer(minLength: 0)
                Text("\(entry.today.day)").font(.system(size: 20, weight: .heavy)).foregroundStyle(Theme.ink)
            }
            ForEach(entry.birthdays.prefix(1), id: \.self) { name in Label(name, systemImage: "birthday.cake").font(.system(size: 12, weight: .semibold)).foregroundStyle(Hue.green.ink).lineLimit(1) }
            if items.isEmpty { Text(entry.glance == nil ? "Open Localcal once" : "Nothing more today").font(.system(size: 13)).foregroundStyle(Theme.muted) }
            ForEach(items.prefix(most)) { item in if let url = AppLink.event(item.id) { Link(destination: url) { row(item) } } }
            if items.count > most { Text("\(items.count - most) more").font(.system(size: 11)).foregroundStyle(Theme.muted) }
            Spacer(minLength: 0)
        }
        .fontDesign(.rounded).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(AppLink.day(entry.today.description))
    }

    private func row(_ item: Glance.Item) -> some View {
        let hue = Hue.number(item.color)
        return HStack(spacing: 8) {
            Capsule().fill(hue.ink).frame(width: 4)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Text([item.isAllDay ? "All day" : entry.phrases.time(item.start), family == .systemSmall ? nil : item.place].compactMap(\.self).joined(separator: ", ")).font(.system(size: 11)).foregroundStyle(Theme.muted)
            }.lineLimit(1)
            Spacer(minLength: 0)
        }.fixedSize(horizontal: false, vertical: true).privacySensitive()
    }
}

// MARK: Next

struct NextWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "next", provider: GlanceProvider()) { NextView(entry: $0) }
            .configurationDisplayName("Next").description("What comes next, and when.").supportedFamilies(families)
    }

    private var families: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .accessoryInline, .accessoryCircular, .accessoryRectangular]
        #else
        [.systemSmall]
        #endif
    }
}

private struct NextView: View {
    let entry: GlanceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content.fontDesign(.rounded).widgetURL(entry.current.flatMap { AppLink.event($0.id) } ?? AppLink.day(entry.today.description))
            .containerBackground(family == .systemSmall ? Hue.number(entry.current?.color).tint : .clear, for: .widget)
    }

    @ViewBuilder private var content: some View {
        let item = entry.current, isOn = (item?.start ?? .distantFuture) <= entry.date
        switch family {
        #if os(iOS)
        case .accessoryInline: Text(item.map { "\(isOn ? "Until \(entry.phrases.time($0.end))" : when($0)) \($0.title)" } ?? "Nothing planned")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if let item { VStack(spacing: 0) { Image(systemName: "calendar").font(.system(size: 12, weight: .bold)); Text(entry.phrases.time(item.start).replacing(" AM", with: "").replacing(" PM", with: "")).font(.system(size: 15, weight: .bold)).minimumScaleFactor(0.6) } } else { Image(systemName: "calendar") }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                if let item {
                    Text(item.title).font(.headline).lineLimit(1).privacySensitive()
                    Text(isOn ? "Until \(entry.phrases.time(item.end))" : when(item)).font(.subheadline)
                    if let place = item.place { Text(place).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).privacySensitive() }
                } else { Text("Nothing planned").font(.headline) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        #endif
        default:
            let hue = Hue.number(item?.color)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.map { isOn ? "Now, until \(entry.phrases.time($0.end))" : when($0) } ?? "Next").font(.system(size: 13, weight: .semibold))
                Text(item?.title ?? (entry.glance == nil ? "Open Localcal once" : "Nothing planned")).font(.system(size: 19, weight: .heavy)).lineLimit(3).minimumScaleFactor(0.8).privacySensitive()
                Spacer(minLength: 0)
                if let place = item?.place { Label(place, systemImage: "mappin.and.ellipse").font(.system(size: 12, weight: .medium)).lineLimit(1).privacySensitive() }
            }.foregroundStyle(hue.ink).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func when(_ item: Glance.Item) -> String { item.firstDay == entry.today ? entry.phrases.time(item.start) : "\(entry.phrases.day(item.firstDay)), \(entry.phrases.time(item.start))" }
}

#if os(iOS)
import ActivityKit

// MARK: Control

/// Starts a new event from Control Center, the lock screen or the Action button.
struct NewEventControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "new") {
            ControlWidgetButton(action: NewEventIntent()) { Label("New Event", systemImage: "calendar.badge.plus") }
        }.displayName("New Event").description("Opens Localcal with a new event.")
    }
}

// MARK: Lock screen

struct EventActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: EventActivity.self) { context in
            let hue = Hue.number(context.attributes.color)
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.title).font(.system(size: 17, weight: .bold)).lineLimit(2)
                    if let place = context.state.place { Label(place, systemImage: "mappin.and.ellipse").font(.system(size: 14)).lineLimit(1) }
                }
                Spacer(minLength: 0)
                time(context).multilineTextAlignment(.trailing).font(.system(size: 20, weight: .heavy))
            }
            .fontDesign(.rounded).foregroundStyle(hue.ink).padding(16).activityBackgroundTint(hue.tint).activitySystemActionForegroundColor(hue.ink)
            .widgetURL(AppLink.event(context.attributes.id))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Text(context.state.title).font(.headline).lineLimit(2) }
                DynamicIslandExpandedRegion(.trailing) { time(context).font(.headline).multilineTextAlignment(.trailing) }
                DynamicIslandExpandedRegion(.bottom) { if let place = context.state.place { Label(place, systemImage: "mappin.and.ellipse").font(.subheadline).frame(maxWidth: .infinity, alignment: .leading) } }
            } compactLeading: { Image(systemName: "calendar") } compactTrailing: { time(context).frame(maxWidth: 56).multilineTextAlignment(.trailing) } minimal: { Image(systemName: "calendar") }
                .widgetURL(AppLink.event(context.attributes.id))
        }
    }

    /// Counts to the start, and says so once it's on or over.
    @ViewBuilder private func time(_ context: ActivityViewContext<EventActivity>) -> some View {
        if context.isStale { Text("Over") } else if context.state.start > Date() { Text(timerInterval: Date()...context.state.start, countsDown: true).monospacedDigit() } else { Text("Now") }
    }
}
#endif
