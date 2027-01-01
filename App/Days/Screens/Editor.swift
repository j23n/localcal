import CalendarCore
import SwiftUI

/// Writes a new event, or changes one.
struct Editor: View {
    @State var draft: Draft
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var picks: Picking?
    @State private var picksPlace = false
    @State private var asksForScope = false
    @State private var isSaving = false
    @State private var line = ""
    @FocusState private var isTyping: Bool

    private struct Picking: Identifiable {
        let id = UUID()
        /// `nil` adds someone.
        var guest: Guest?
    }

    var body: some View {
        SheetPage(title: draft.isNew ? "New event" : "Edit event", close: "Cancel") {
            title.padding(.top, 8)
            times.padding(.top, 14)
            guests
            more
        } bottom: {
            Button(saveLabel) { save() }.buttonStyle(.pill(fills: true)).disabled(!draft.canSave || isSaving).keyboardShortcut(.defaultAction)
        }
        .interactiveDismissDisabled(draft.hasChanges)
        .environment(\.timeZone, draft.pickerZone)
        .sheet(item: $picks) { picking in
            GuestPicker(name: picking.guest?.name ?? "") { choice in
                switch (picking.guest, choice) {
                case let (guest?, .person(person)): draft.choose(person, for: guest)
                case let (guest?, .name): draft.choose(nil, for: guest)
                case let (nil, .person(person)): draft.add(person.guest)
                case let (nil, .name(guest)): draft.add(guest)
                }
            }
        }
        .sheet(isPresented: $picksPlace) { PlacePicker(place: draft.content.place) { place, spot in draft.set(place: place, at: spot) } }
        .sheet(isPresented: $asksForScope) { ScopeQuestion(draft: draft) { scope in asksForScope = false; finish(scope) }.presentationDetents([.medium]) }
        .onAppear {
            line = draft.line
            if draft.isNew, draft.line.isEmpty, draft.content.guests.isEmpty { isTyping = true }
        }
    }

    private var isInviting: Bool { draft.invites && !draft.content.guests.isEmpty }
    private var saveLabel: String { draft.isNew ? isInviting ? "Add and invite" : "Add" : isInviting ? "Save, then open email" : "Save" }

    private func save() { if draft.asksForScope { asksForScope = true } else { finish(.all) } }

    private func finish(_ scope: Draft.Scope) {
        isSaving = true
        var draft = draft
        draft.invites = isInviting
        Task {
            await model.save(draft, scope)
            isSaving = false
        }
    }

    // MARK: What

    @ViewBuilder private var title: some View {
        if draft.isNew {
            VStack(alignment: .leading, spacing: 6) {
                // Correcting a name can replace the word before it too, and then the guest is gone.
                TextField("What, who and when", text: $line, axis: .vertical).autocorrectionDisabled().textFieldStyle(.plain).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink).focused($isTyping)
                    .onChange(of: line) { _, text in
                        // Return saves it. The text itself has no lines.
                        if text.contains("\n") { line = text.replacing("\n", with: " "); isTyping = false }
                        draft.type(line, now: model.now, isDayFirst: model.phrases.isDayFirst, directory: model.directory)
                    }
                Text(understood).font(.system(size: Theme.small)).foregroundStyle(Theme.muted)
            }.padding(.horizontal, 16).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading).background(Theme.card, in: .rect(cornerRadius: Theme.radius))
        } else {
            Card { TextField("Title", text: Binding { draft.content.title } set: { draft.set(title: $0) }).textFieldStyle(.plain).font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.ink).row() }
        }
    }

    private var understood: String {
        guard line.filled != nil else { return "Such as “Dinner with Hanna Thursday 7pm”" }
        return "\(Phrases.title(draft.content)), \(model.phrases.whole(draft.content.when))"
    }

    // MARK: When

    private var times: some View {
        Card {
            Toggle("All day", isOn: $draft.isAllDay).row()
            DatePicker("Starts", selection: $draft.start, displayedComponents: draft.isAllDay ? .date : [.date, .hourAndMinute]).row()
            DatePicker("Ends", selection: $draft.end, displayedComponents: draft.isAllDay ? .date : [.date, .hourAndMinute]).row()
            if let zone = draft.content.when.zone, let there = TimeZone(identifier: zone), there.secondsFromGMT(for: draft.start) != model.zone.secondsFromGMT(for: draft.start) {
                FactRow("Time zone", zone.replacing("_", with: " "))
            }
            repeats
        }.font(.system(size: Theme.text)).tint(Theme.accent)
    }

    @ViewBuilder private var repeats: some View {
        let start = draft.content.when.day, rule = draft.content.rule
        HStack {
            Text("Repeats")
            Spacer(minLength: 12)
            Menu {
                Button("Never") { draft.set(rule: nil) }
                Button("Every day") { set(Rule(.daily)) }
                Button("Every week") { set(Rule(.weekly)) }
                Button("Every 2 weeks") { set(Rule(.weekly, every: 2)) }
                Button("Every month") { set(Rule(.monthly)) }
                Button("Every year") { set(Rule(.yearly)) }
            } label: { MenuLabel(rule.map { model.phrases.rule($0, from: start) } ?? "Never") }.menuIndicator(.hidden)
        }.row()
        if let rule {
            Stepper(rule.interval == 1 ? "Every \(rule.frequency.unit)" : "Every \(rule.interval) \(rule.frequency.unit)s", value: Binding { rule.interval } set: { var new = rule; new.interval = $0; draft.set(rule: new) }, in: 1...99).row()
            if rule.frequency == .weekly { weekdays(rule, start) }
            ends(rule, start)
        }
    }

    /// Another rule ends when the one before did.
    private func set(_ rule: Rule) {
        var rule = rule
        rule.end = draft.content.rule?.end ?? .never
        draft.set(rule: rule)
    }

    private func weekdays(_ rule: Rule, _ start: Day) -> some View {
        let picked = rule.weekdays.isEmpty ? [start.weekday] : Set(rule.weekdays.map(\.weekday))
        return HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                let day = (Day(number: 0).startOfWeek(model.weekStart) + index).weekday, isOn = picked.contains(day)
                Button(Phrases.short(day).prefix(1)) {
                    var days = picked
                    // The event itself is on one of them.
                    if isOn { days.remove(day) } else { days.insert(day) }
                    guard !days.isEmpty else { return }
                    var new = rule
                    new.weekdays = days.sorted().map { Rule.DayRule($0) }
                    draft.set(rule: new)
                    if !days.contains(start.weekday), let next = (1...7).map({ start + $0 }).first(where: { days.contains($0.weekday) }) { draft.start = draft.start.addingTimeInterval(Double(next - start) * 86400) }
                }
                .buttonStyle(.plain).font(.system(size: Theme.small, weight: .bold)).foregroundStyle(isOn ? Theme.onInk : Theme.ink).frame(maxWidth: .infinity, minHeight: 36).background(isOn ? Theme.accent : Theme.quiet, in: .capsule)
                .accessibilityLabel(Phrases.name(day)).accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }.row()
    }

    @ViewBuilder private func ends(_ rule: Rule, _ start: Day) -> some View {
        let kind = switch rule.end { case .never: 0; case .on, .at: 1; case .after: 2 }
        PickerRow("Ends repeating", selection: Binding { kind } set: { kind in
            var new = rule
            new.end = kind == 0 ? .never : kind == 1 ? .on(start.adding(months: 3)) : .after(10)
            draft.set(rule: new)
        }) { Text("Never").tag(0); Text("On a day").tag(1); Text("After some times").tag(2) }
        if kind == 1 {
            let last = switch rule.end { case let .on(day): day; case let .at(date): Day(date, in: draft.pickerZone); default: start }
            DatePicker("Last day", selection: Binding { LocalTime(day: last, hour: 12).date(in: draft.pickerZone) } set: { var new = rule; new.end = .on(max(start, Day($0, in: draft.pickerZone))); draft.set(rule: new) }, displayedComponents: .date).row()
        }
        if case let .after(count) = rule.end { Stepper("\(Phrases.count(count, "time"))", value: Binding { count } set: { var new = rule; new.end = .after($0); draft.set(rule: new) }, in: 1...999).row() }
    }

    // MARK: Who

    private var guests: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Guests")
            Card {
                ForEach(draft.content.guests) { guest($0) }
                Button("Add guest", systemImage: "person.badge.plus") { picks = Picking() }.buttonStyle(.plain).font(.system(size: Theme.text, weight: .semibold)).foregroundStyle(Theme.accent).row()
                if !draft.content.guests.isEmpty, draft.original?.organizer == nil {
                    Toggle(isOn: $draft.invites) { TwoLines(title: draft.original?.wasSent == true ? "Tell them about the change" : "Invite them", detail: "You send the email yourself") }.tint(Theme.accent).row()
                }
            }
        }
    }

    private func guest(_ guest: Guest) -> some View {
        let candidates = model.directory.candidates(for: guest), person = model.directory.person(for: guest)
        return HStack(spacing: 12) {
            if candidates.isEmpty { Avatar(guest) } else { Avatar(initials: "?", hue: .plum) }
            TwoLines(title: candidates.isEmpty ? guest.name : "Which \(guest.name)?", detail: candidates.isEmpty ? person?.detail ?? person?.circle ?? guest.email : "You know \(candidates.count)")
            Spacer(minLength: 0)
            if !candidates.isEmpty { Button("Choose") { picks = Picking(guest: guest) }.buttonStyle(.pill(.quiet)) }
            Button("Remove \(guest.name)", systemImage: "xmark") { draft.remove(guest) }.labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted).frame(width: 32, height: Theme.touch).contentShape(.rect)
        }.row()
    }

    // MARK: Everything else

    private var more: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Details")
            Card {
                place
                field("Link", "link", Binding { draft.content.link } set: { draft.set(link: $0) })
                HStack {
                    Text("Alert")
                    Spacer(minLength: 12)
                    Menu {
                        ForEach(alertChoices, id: \.self) { minutes in
                            Toggle(Phrases.alert(minutes, isAllDay: draft.isAllDay), isOn: Binding { draft.content.alerts.contains(minutes) } set: { isOn in
                                draft.set(alerts: isOn ? draft.content.alerts.union([minutes]) : draft.content.alerts.subtracting([minutes]))
                            })
                        }
                    } label: { MenuLabel(draft.content.alerts.isEmpty ? "None" : draft.content.alerts.sorted().map { Phrases.alert($0, isAllDay: draft.isAllDay) }.joined(separator: ", ")) }.menuIndicator(.hidden)
                }.row()
                if model.state.calendars.count > 1 {
                    HStack {
                        Text("Calendar")
                        Spacer(minLength: 12)
                        Menu { ForEach(model.state.calendars) { calendar in Button(calendar.name) { draft.set(calendar: calendar.id) } } } label: { MenuLabel(model.state.calendar(draft.content.calendar).name) }.menuIndicator(.hidden)
                    }.row()
                }
                TextField("Notes", text: Binding { draft.content.notes } set: { draft.set(notes: $0) }, axis: .vertical).lineLimit(3...).textFieldStyle(.plain).padding(.horizontal, 16).padding(.vertical, 12)
            }.font(.system(size: Theme.text)).foregroundStyle(Theme.ink)
        }
    }

    @ViewBuilder private var place: some View {
        let text = draft.content.place.filled
        HStack(spacing: 12) {
            // Otherwise the title is typed in again afterwards, and the keyboard covers the map.
            Button { (isTyping, picksPlace) = (false, true) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "mappin.and.ellipse").foregroundStyle(Theme.muted).frame(width: 22).accessibilityHidden(true)
                    Text(text ?? "Place").foregroundStyle(text == nil ? Theme.muted : Theme.ink).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.contentShape(.rect)
            }.buttonStyle(.plain).accessibilityLabel(text.map { "Place, \($0)" } ?? "Add a place")
            if text != nil { Button("Remove the place", systemImage: "xmark") { draft.set(place: "") }.labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.muted).frame(width: 32, height: Theme.touch).contentShape(.rect) }
        }.row()
        if let text, let spot = draft.content.spot { PlaceMap(place: text, spot: spot).padding(.horizontal, 16).padding(.bottom, 10) }
    }

    private var alertChoices: [Int] { AlertChoices.of(isAllDay: draft.isAllDay, with: draft.content.alerts) }

    private func field(_ name: String, _ icon: String, _ text: Binding<String>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.muted).frame(width: 22).accessibilityHidden(true)
            TextField(name, text: text).textFieldStyle(.plain)
        }.row()
    }
}

enum AlertChoices {
    /// The usual ones, and those that an event has already.
    static func of(isAllDay: Bool, with others: Set<Int> = []) -> [Int] { Set(isAllDay ? [0, 1440, 2880, 10080] : [0, 5, 10, 15, 30, 60, 120, 1440, 10080]).union(others).sorted() }
}

struct MenuLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(spacing: 6) {
            Text(text).lineLimit(2).multilineTextAlignment(.trailing)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
        }.foregroundStyle(Theme.accent).frame(minHeight: Theme.touch).contentShape(.rect)
    }
}

extension Rule.Frequency {
    var unit: String { switch self { case .daily: "day"; case .weekly: "week"; case .monthly: "month"; case .yearly: "year" } }
}

/// Which days of a series a change is for.
private struct ScopeQuestion: View {
    let draft: Draft
    let choose: (Draft.Scope) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        SheetPage(title: "Repeating event", close: "Cancel") {
            Text(question).font(.system(size: 22, weight: .heavy)).foregroundStyle(Theme.ink).padding(.top, 8).padding(.horizontal, 4)
            if let rule = draft.before.rule ?? draft.original?.content.rule { Footnote("It was \(draft.before.when.isAllDay ? "all day" : "at \(model.phrases.time(draft.before.when.interval(in: model.zone).start))") and repeats \(model.phrases.rule(rule, from: draft.day ?? draft.before.when.day).lowercasedFirst).") }
            Card {
                ForEach(draft.scopes, id: \.self) { scope in LinkRow(title: title(scope), detail: detail(scope)) { choose(scope) } }
            }.padding(.top, 14)
        }
    }

    private var question: String {
        let name = draft.before.title.filled ?? "this event"
        guard draft.content.when != draft.before.when else { return "Change \(name)?" }
        let moved = draft.content.when.day != draft.before.when.day
        return "Move \(name) to \(moved || draft.isAllDay ? model.phrases.day(draft.content.when.day) : model.phrases.time(draft.start))?"
    }

    private func title(_ scope: Draft.Scope) -> String {
        switch scope { case .one: "Only \(model.phrases.date(draft.day ?? draft.before.when.day, isShort: false))"; case .later: "This and all later ones"; case .all: "All of them" }
    }

    private func detail(_ scope: Draft.Scope) -> String {
        switch scope { case .one: "The others stay as they are"; case .later: "Earlier ones stay as they were"; case .all: "Also those that are over" }
    }
}

extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
