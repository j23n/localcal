import CalendarCore
import SwiftUI
import SyncKitUI

/// A month, with who is on which day.
struct MonthPage: View {
    /// Whether the day is next to it already.
    var isBeside = false
    @Environment(AppModel.self) private var model
    @State private var month: Day?

    private var first: Day { (month ?? model.day).firstOfMonth }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                grid.padding(.top, 10)
                if isBeside { coming } else { list }
            }.padding(.horizontal, isBeside ? 12 : Theme.margin).padding(.top, 8).padding(.bottom, 24).frame(maxWidth: 700).frame(maxWidth: .infinity)
        }
        .background(isBeside ? Theme.card : Theme.page)
        .onChange(of: model.day) { month = nil }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("\(Phrases.month(first)) \(String(first.year))").font(.system(size: isBeside ? 20 : 26, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button("Month before", systemImage: "chevron.left") { go(-1) }
            Button("Month after", systemImage: "chevron.right") { go(1) }
            if !isBeside { HeaderButtons() }
        }
        .labelStyle(.iconOnly).buttonStyle(MonthButton())
    }

    private struct MonthButton: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label.font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent).frame(width: max(Theme.touch, 34), height: max(Theme.touch, 34)).contentShape(.rect).opacity(configuration.isPressed ? 0.6 : 1) }
    }

    private func go(_ months: Int) { withAnimation(.snappy) { month = first.adding(months: months) } }

    private var grid: some View {
        let start = first.startOfWeek(model.weekStart), last = first.adding(months: 1) - 1, weeks = (last.startOfWeek(model.weekStart) - start) / 7 + 1
        return VStack(spacing: isBeside ? 0 : 2) {
            HStack(spacing: 0) { ForEach(0..<7, id: \.self) { Text(Phrases.short((start + $0).weekday).prefix(1)).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity) } }.accessibilityHidden(true)
            ForEach(0..<weeks, id: \.self) { week in HStack(spacing: 0) { ForEach(0..<7, id: \.self) { cell(start + week * 7 + $0) } } }
        }
        .contentShape(.rect)
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { drag in
            guard abs(drag.translation.width) > abs(drag.translation.height) * 1.5 else { return }
            go(drag.translation.width < 0 ? 1 : -1)
        })
    }

    private func cell(_ day: Day) -> some View {
        let isIn = day.firstOfMonth == first, isPicked = day == model.day, isToday = day == model.today, events = model.occurrences(on: day)
        return Button { withAnimation(.snappy) { model.day = day } } label: {
            VStack(spacing: 3) {
                Text("\(day.day)").font(.system(size: 15, weight: isPicked || isToday ? .bold : .medium)).foregroundStyle(isToday ? Theme.onInk : isIn ? Theme.ink : Theme.muted)
                    .frame(width: 28, height: 28).background(isToday ? Theme.accent : .clear, in: .circle)
                HStack(spacing: isBeside ? 2 : -4) { marks(events) }.frame(height: isBeside ? 6 : 20)
            }
            .padding(.vertical, 4).frame(maxWidth: .infinity).background(isPicked ? Hue.plum.tint : .clear, in: .rect(cornerRadius: 12)).opacity(isIn ? 1 : 0.6).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(Phrases.name(day.weekday)), \(model.phrases.date(day, isShort: false)), \(events.isEmpty ? "nothing planned" : Phrases.count(events.count, "event"))")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    /// Whom the person sees that day, and a dot for something without anyone, in
    /// the colors of the calendars.
    @ViewBuilder private func marks(_ events: [Occurrence]) -> some View {
        var seen: Set<String> = []
        let guests = events.compactMap { event in event.event == nil ? nil : event.content.mainGuest.map { (guest: $0, hue: Hue.number(model.color(of: event))) } }.filter { seen.insert($0.guest.id).inserted }
        if isBeside { ForEach(events.prefix(4)) { Circle().fill(Hue.number(model.color(of: $0)).ink).frame(width: 5, height: 5) } } else {
            ForEach(guests.prefix(2), id: \.guest.id) { Avatar($0.guest, hue: $0.hue, size: 20) }
            if guests.count < 2, let other = events.first(where: { $0.content.mainGuest == nil || $0.event == nil }) { Circle().fill(Hue.number(model.color(of: other)).mid).frame(width: 8, height: 8).padding(.leading, guests.isEmpty ? 0 : 6) }
        }
    }

    /// The picked day.
    private var list: some View {
        let events = model.occurrences(on: model.day)
        return VStack(alignment: .leading, spacing: 0) {
            SectionTitle("\(model.phrases.day(model.day) == "Today" ? "Today" : Phrases.name(model.day.weekday)), \(model.phrases.date(model.day, isShort: false))")
            Card {
                ForEach(events) { EventRow(occurrence: $0) }
                if events.isEmpty { Text("Nothing planned").font(.system(size: Theme.text)).foregroundStyle(Theme.muted).row() }
                Button("Add an event", systemImage: "plus") { model.newEvent() }.font(.system(size: Theme.text, weight: .semibold)).foregroundStyle(Theme.accent).buttonStyle(.plain).row()
            }
        }
    }

    /// The week after the picked day.
    private var coming: some View {
        let events = model.occurrences(in: (model.day + 1)...(model.day + 7))
        return VStack(alignment: .leading, spacing: 0) {
            SectionTitle("After that")
            ForEach(events.prefix(12)) { EventRow(occurrence: $0, saysDay: true) }
            if events.isEmpty { Footnote("Nothing planned in the week after") }
        }
    }
}

/// An event in a list.
struct EventRow: View {
    let occurrence: Occurrence
    var saysDay = false
    @Environment(AppModel.self) private var model

    var body: some View {
        let guest = occurrence.event == nil ? nil : occurrence.content.mainGuest, hue = Hue.number(model.color(of: occurrence))
        Button { model.open(occurrence) } label: {
            HStack(spacing: 12) {
                if let guest { Avatar(guest, hue: hue) } else { Image(systemName: occurrence.event == nil ? "calendar" : "circle.fill").font(.system(size: 13)).foregroundStyle(hue.ink).frame(width: Theme.fit(40, iPad: 36, mac: 30), height: Theme.fit(40, iPad: 36, mac: 30)).background(hue.tint, in: .circle) }
                TwoLines(title: Phrases.title(occurrence.content), detail: [occurrence.isCancelled ? "Canceled" : saysDay ? model.phrases.whole(occurrence.content.when) : model.phrases.hours(occurrence), occurrence.content.place.filled].compactMap(\.self).joined(separator: ", "))
                Spacer(minLength: 0)
            }.row().contentShape(.rect)
        }.buttonStyle(.plain)
    }
}
