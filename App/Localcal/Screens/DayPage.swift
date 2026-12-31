import CalendarCore
import SwiftUI
import SyncKitUI

/// A day: who and what is on, by the hour.
struct DayPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, Theme.margin).padding(.top, 8)
            WeekStrip().padding(.horizontal, 8).padding(.top, 8)
            VStack(spacing: 0) {
                above.padding(.horizontal, Theme.margin).padding(.vertical, 8)
                DayTimeline()
            }
            // Not on the week strip, which goes by weeks.
            .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { drag in
                guard abs(drag.translation.width) > abs(drag.translation.height) * 2, abs(drag.translation.width) > 70 else { return }
                withAnimation(.snappy) { model.move(by: drag.translation.width < 0 ? 1 : -1) }
            })
        }
        .frame(maxWidth: 900).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.page)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 30, weight: .heavy)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Text((isNear ? Phrases.name(model.day.weekday) + ", " : "") + model.phrases.date(model.day, isShort: false)).lineLimit(1).minimumScaleFactor(0.8).font(.system(size: Theme.text)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            if model.day != model.today { Button("Today") { withAnimation(.snappy) { model.goToToday() } }.buttonStyle(.pill(.quiet)) }
            HeaderButtons()
        }
    }

    private var isNear: Bool { abs(model.day - model.today) <= 1 }
    private var title: String { isNear ? model.phrases.day(model.day) : Phrases.name(model.day.weekday) }

    /// What has no hour: offers, birthdays and whole days.
    private var above: some View {
        VStack(spacing: 6) {
            if model.day == model.today {
                SyncOfferView(model: model.syncModel)
                SyncProgressView(model: model.syncModel)
                if !model.questions.isEmpty {
                    Button { model.sheet = .questions } label: { BannerRow(icon: "questionmark.circle", text: "\(Phrases.count(model.questions.count, "question")) about your events") }.buttonStyle(.plain)
                }
            }
            ForEach(birthdays, id: \.person.id) { BirthdayRow(day: $0.day, person: $0.person, age: $0.age) }
            ForEach(model.occurrences(on: model.day).filter { $0.isAbove(model.day) }) { occurrence in
                Button { model.open(occurrence) } label: { EventBox(occurrence: occurrence, isSmall: true).frame(height: 40) }.buttonStyle(.plain)
            }
        }
    }

    /// Today also says whose is tomorrow, while there's time to get something.
    private var birthdays: [(day: Day, person: KnownPerson, age: Int?)] {
        model.directory.birthdays(in: model.day...(model.day == model.today ? model.day + 1 : model.day))
    }
}

/// Search and settings, at the top right of both pages.
struct HeaderButtons: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            Button("Search", systemImage: "magnifyingglass") { model.sheet = .search }.keyboardShortcut("f").accessibilityLabel("Search")
            Button("Settings", systemImage: "slider.horizontal.3") { model.sheet = .settings }.accessibilityLabel("Settings")
                .overlay(alignment: .topTrailing) { if model.syncModel.badge > 0 { Circle().fill(Theme.danger).frame(width: 8, height: 8).offset(x: -8, y: 8).accessibilityLabel("Sync needs you") } }
        }.labelStyle(HeaderLabel()).buttonStyle(.plain).foregroundStyle(Theme.accent)
    }

    private struct HeaderLabel: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.icon.font(.system(size: 18, weight: .semibold)).frame(width: max(Theme.touch, 34), height: max(Theme.touch, 34)).contentShape(.rect)
        }
    }
}

struct BannerRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).fontWeight(.semibold)
            Text(text).fontWeight(.semibold)
            Spacer(minLength: 0)
            Chevron()
        }.font(.system(size: Theme.text)).foregroundStyle(Hue.plum.ink).padding(.horizontal, 14).frame(minHeight: Theme.touch).background(Hue.plum.tint, in: .rect(cornerRadius: Theme.innerRadius)).contentShape(.rect)
    }
}

private struct BirthdayRow: View {
    let day: Day
    let person: KnownPerson
    let age: Int?
    @Environment(AppModel.self) private var model

    var body: some View {
        let hue = Hue.number(person.guest.color)
        HStack(spacing: 10) {
            Avatar(person.guest, size: 28)
            Text(text).fontWeight(.semibold)
            Spacer(minLength: 0)
            Image(systemName: "birthday.cake")
        }.font(.system(size: Theme.text)).foregroundStyle(hue.ink).padding(.horizontal, 10).frame(minHeight: 40).background(hue.tint, in: .rect(cornerRadius: Theme.innerRadius)).accessibilityElement(children: .combine)
    }

    private var text: String {
        let isTomorrow = day == model.day + 1, when = isTomorrow ? " tomorrow" : day == model.today ? " today" : ""
        guard let age else { return "\(person.firstName)’s birthday" + (isTomorrow ? " is tomorrow" : "") }
        return "\(person.firstName) \(day < model.today ? "turned" : "turns") \(age)\(when)"
    }
}

/// The week around the day, with a dot for each event.
private struct WeekStrip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let first = model.day.startOfWeek(model.weekStart)
        HStack(spacing: 0) { ForEach(0..<7, id: \.self) { cell(first + $0) } }
            .contentShape(.rect)
            .highPriorityGesture(DragGesture(minimumDistance: 25).onEnded { drag in
                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                withAnimation(.snappy) { model.move(by: drag.translation.width < 0 ? 7 : -7) }
            })
    }

    private func cell(_ day: Day) -> some View {
        let isPicked = day == model.day, isToday = day == model.today, events = model.occurrences(on: day)
        return Button { withAnimation(.snappy) { model.day = day } } label: {
            VStack(spacing: 4) {
                Text(Phrases.short(day.weekday).prefix(1)).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
                Text("\(day.day)").font(.system(size: 16, weight: isPicked || isToday ? .bold : .medium)).foregroundStyle(isPicked ? Theme.onInk : isToday ? Theme.accent : Theme.ink)
                    .frame(width: 36, height: 36).background(isPicked ? Theme.accent : .clear, in: .circle)
                HStack(spacing: 3) { ForEach(events.prefix(4)) { Circle().fill(Hue.number(model.color(of: $0)).ink).frame(width: 5, height: 5) } }.frame(height: 5)
            }.frame(maxWidth: .infinity).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(Phrases.name(day.weekday)), \(model.phrases.date(day, isShort: false)), \(events.isEmpty ? "nothing planned" : Phrases.count(events.count, "event"))")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// The hours, with the events in them.
private struct DayTimeline: View {
    @Environment(AppModel.self) private var model
    @State private var position = ScrollPosition(edge: .top)
    @State private var height: CGFloat = 0
    private let hour: CGFloat = Theme.fit(72, iPad: 68, mac: 56), left: CGFloat = 62

    var body: some View {
        ScrollView {
            GeometryReader { proxy in
                ZStack(alignment: .topLeading) {
                    lines
                    events(proxy.size.width - left - Theme.margin)
                    if model.day == model.today { nowLine }
                }
            }.frame(height: hour * 24 + 1).padding(.top, 10).padding(.bottom, 90)
        }
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0; scroll() }
        .onChange(of: model.day) { scroll() }
        .onChange(of: model.opening) { scroll() }
    }

    /// Shows what comes next today, and the first event on another day.
    private func scroll() {
        let first = places.first?.start ?? 9 * 60
        let from = model.day == model.today ? Double(LocalTime(model.now, in: model.zone).second) / 60 - 60 : min(first, 12 * 60) - 30
        position.scrollTo(y: min(max(0, y(from)), max(0, hour * 24 + 100 - height)))
    }

    private var places: [DayLayout.Place] { DayLayout.places(model.occurrences(on: model.day), on: model.day, zone: model.zone, shortest: AppModel.isMac ? 40 : 34) }
    private func y(_ minutes: Double) -> CGFloat { CGFloat(minutes / 60) * hour }

    private var lines: some View {
        ZStack(alignment: .topLeading) {
            // A tap between the events starts a new one there.
            Color.clear.contentShape(.rect).gesture(SpatialTapGesture(count: AppModel.isMac ? 2 : 1).onEnded { tap in
                model.newEvent(at: min(47, max(0, Int(tap.location.y / hour * 2))) * 1800)
            }).accessibilityHidden(true)
            ForEach(0..<25, id: \.self) { number in
                HStack(spacing: 8) {
                    Text(number == 24 ? "" : model.phrases.time(LocalTime(day: model.day, hour: number))).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted).frame(width: left - 16, alignment: .trailing).opacity(isUnderNow(number) ? 0 : 1)
                    Rectangle().fill(Theme.line).frame(height: 1)
                }.frame(height: 14).offset(y: y(Double(number) * 60) - 7)
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private var nowMinute: Double { Double(LocalTime(model.now, in: model.zone).second) / 60 }
    private func isUnderNow(_ number: Int) -> Bool { model.day == model.today && abs(Double(number) * 60 - nowMinute) < 13 }

    private func events(_ width: CGFloat) -> some View {
        ForEach(places, id: \.occurrence.id) { place in
            let one = width / CGFloat(place.columns), height = max(20, y(place.end - place.start) - 3)
            Button { model.open(place.occurrence) } label: { EventBox(occurrence: place.occurrence, isSmall: height < 44, isNarrow: place.columns > 1) }
                .buttonStyle(.plain)
                .overlay(alignment: .trailing) { if place.columns == 1 { WhoButton(occurrence: place.occurrence).padding(.trailing, 8) } }
                .frame(width: max(10, one - (place.column < place.columns - 1 ? 4 : 0)), height: height).offset(x: left + one * CGFloat(place.column), y: y(place.start) + 1)
        }
        .overlay(alignment: .topLeading) {
            if let person = model.suggestion, let start = model.freeHour { Suggestion(person: person, start: start).frame(width: width, height: hour - 4).offset(x: left, y: y(Double(start) * 60) + 2) }
        }
    }

    private var nowLine: some View {
        HStack(spacing: 0) {
            Text(model.phrases.time(model.now).replacing(" AM", with: "").replacing(" PM", with: "")).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.onInk).padding(.horizontal, 7).padding(.vertical, 3).background(Theme.accent, in: .capsule).frame(width: left - 4, alignment: .trailing)
            Rectangle().fill(Theme.accent).frame(height: 2)
        }.frame(height: 20).offset(y: y(nowMinute) - 10).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// "Which Hanna?", for a guest who could be several people.
private struct WhoButton: View {
    let occurrence: Occurrence
    @Environment(AppModel.self) private var model

    var body: some View {
        if occurrence.event != nil, let guest = occurrence.content.guests.first(where: { !model.directory.candidates(for: $0).isEmpty }) {
            Button("Which \(guest.firstName)?") { model.sheet = .who(guest, occurrence) }
                .font(.system(size: Theme.small, weight: .semibold)).buttonStyle(.plain).foregroundStyle(Hue.plum.ink).padding(.horizontal, 12).frame(height: 28).background(Theme.raised, in: .capsule).contentShape(.rect)
        }
    }
}

/// Someone it's time to see, in a free hour.
private struct Suggestion: View {
    let person: KnownPerson
    let start: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        let hue = Hue.number(person.guest.color)
        HStack(spacing: 10) {
            Avatar(person.guest, size: 36)
            TwoLines(title: "Catch up with \(person.firstName)?", detail: "Due in People")
            Spacer(minLength: 0)
            Button("Add") { model.newEvent(on: model.today, at: start * 3600, with: person) }.font(.system(size: Theme.small, weight: .bold)).foregroundStyle(hue.ink).padding(.horizontal, 14).frame(height: 32).background(hue.tint, in: .capsule).frame(minHeight: Theme.touch).contentShape(.rect)
            Button("Not now", systemImage: "xmark") { model.skip(person) }.labelStyle(.iconOnly).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.muted).frame(width: 32, height: Theme.touch).contentShape(.rect)
        }
        .buttonStyle(.plain).padding(.leading, 12).padding(.trailing, 4).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page, in: .rect(cornerRadius: Theme.innerRadius))
        .overlay { RoundedRectangle(cornerRadius: Theme.innerRadius).strokeBorder(Theme.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) }
    }
}

/// An event in the day: in the color of who's there, or white when it comes from
/// another calendar.
struct EventBox: View {
    let occurrence: Occurrence
    var isSmall = false
    var isNarrow = false
    @Environment(AppModel.self) private var model

    var body: some View {
        let isDevice = occurrence.event == nil, hue = Hue.number(model.color(of: occurrence)), guests = occurrence.content.guests
        HStack(spacing: 10) {
            if !isDevice, !isSmall, !isNarrow, let guest = occurrence.content.mainGuest, model.directory.candidates(for: guest).isEmpty { Avatar(guest, size: 36) }
            VStack(alignment: .leading, spacing: 1) {
                Text(Phrases.title(occurrence.content)).font(.system(size: isSmall ? 13 : Theme.text, weight: .bold)).strikethrough(occurrence.isCancelled).lineLimit(isNarrow ? 2 : 1)
                if let detail { Text(detail).font(.system(size: isSmall ? 11 : Theme.small)).lineLimit(1).foregroundStyle(isDevice ? Theme.muted : hue.ink) }
            }
            Spacer(minLength: 0)
            if isDevice, !isSmall, !isNarrow { HStack(spacing: -8) { ForEach(guests.prefix(3)) { Avatar($0, size: 30).overlay { Circle().strokeBorder(Theme.card, lineWidth: 1.5) } } } }
        }
        .padding(.horizontal, 12).padding(.vertical, isSmall ? 0 : 7)
        .foregroundStyle(isDevice ? Theme.ink : hue.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isSmall ? .leading : .topLeading)
        .background(isDevice ? Theme.card : hue.tint, in: .rect(cornerRadius: min(Theme.innerRadius, 14)))
        .overlay { if isDevice || occurrence.myAnswer == .maybe { RoundedRectangle(cornerRadius: min(Theme.innerRadius, 14)).strokeBorder(isDevice ? Theme.line : hue.ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: isDevice ? [] : [4, 3])) } }
        .opacity(occurrence.myAnswer == .no || occurrence.isCancelled ? 0.5 : 1)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore).accessibilityLabel([Phrases.title(occurrence.content), model.phrases.hours(occurrence), occurrence.content.place.filled, occurrence.isCancelled ? "Canceled" : nil].compactMap(\.self).joined(separator: ", "))
    }

    private var detail: String? {
        let more = occurrence.content.place.filled ?? (occurrence.event == nil ? model.calendarName(of: occurrence) : nil)
        let text = [occurrence.isAbove(model.day) ? (occurrence.days.count > 1 ? model.phrases.whole(occurrence.content.when) : nil) : model.phrases.hours(occurrence), more].compactMap(\.self).joined(separator: ", ")
        return occurrence.isCancelled ? "Canceled" : text.filled
    }
}
