import CalendarCore
import CalendarLibrary
import SwiftUI

/// What a calendar file holds, before any of it goes into the calendar.
struct FilePage: View {
    let opened: AppModel.OpenedFile
    @Environment(AppModel.self) private var model

    var body: some View {
        switch opened.kind {
        case let .events(plan): ImportPage(name: opened.name, file: opened.file, plan: plan)
        case let .invitation(entry, known): InvitationPage(entry: entry, known: known)
        case let .cancelled(entry, event): CancelledPage(entry: entry, event: event)
        case let .answers(replies): AnswersPage(replies: replies)
        }
    }
}

private struct ImportPage: View {
    let name: String
    let file: CalendarFile
    let plan: CalendarLibrary.ImportPlan
    @Environment(AppModel.self) private var model
    @State private var addsDeleted = false
    @State private var calendar = Content.firstCalendar
    @State private var isWorking = false

    private var entries: [CalendarFile.Entry] { plan.new + plan.updates + (addsDeleted ? plan.deleted : []) }

    var body: some View {
        SheetPage(title: "Import", close: "Cancel") {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 22, weight: .heavy))
                Text(file.entries.isEmpty ? "No events in this file" : "\(Phrases.count(file.entries.count, "event")) in this file").font(.system(size: Theme.text))
            }.colorCard(.plum).padding(.top, 8)
            list("\(plan.new.count) new", plan.new)
            list("\(plan.updates.count) changed", plan.updates)
            if !plan.deleted.isEmpty {
                list("You deleted \(plan.deleted.count == 1 ? "this one" : "these")", plan.deleted)
                Card { Toggle("Add \(plan.deleted.count == 1 ? "it" : "them") again", isOn: $addsDeleted).font(.system(size: Theme.text)).tint(Theme.accent).row() }.padding(.top, 8)
            }
            list("Already in your calendar", plan.alreadyThere)
            if file.unreadable > 0 { Footnote("\(Phrases.count(file.unreadable, "event")) couldn’t be read.") }
            if file.ignored > 0 { Footnote("Tasks and other things that aren’t events stay out.") }
            if !plan.isEmpty, model.state.calendars.count > 1 {
                SectionTitle("Add to")
                Card { PickerRow("Calendar", selection: $calendar) { ForEach(model.state.calendars) { Text($0.name).tag($0.id) } } }
            }
        } bottom: {
            if plan.isEmpty { EmptyView() } else { Button(label) { add() }.buttonStyle(.pill(fills: true)).disabled(entries.isEmpty || isWorking) }
        }
    }

    private var label: String { plan.new.isEmpty && !addsDeleted && !plan.updates.isEmpty ? "Update \(Phrases.count(plan.updates.count, "event"))" : "Add \(Phrases.count(entries.count, "event"))" }

    private func add() {
        isWorking = true
        Task {
            if await model.perform({ try await model.library.add(entries, to: calendar == Content.firstCalendar ? nil : calendar) }) {
                if let first = entries.compactMap({ $0.content?.when.day }).filter({ $0 >= model.today }).min() { model.day = first }
                model.sheet = nil
            }
            isWorking = false
        }
    }

    @ViewBuilder private func list(_ title: String, _ entries: [CalendarFile.Entry]) -> some View {
        if !entries.isEmpty {
            SectionTitle(title)
            Card {
                ForEach(entries.prefix(50), id: \.uid) { entry in TwoLines(title: entry.title.filled ?? "Event", detail: detail(entry)).row() }
                if entries.count > 50 { Text("And \(entries.count - 50) more").font(.system(size: Theme.text)).foregroundStyle(Theme.muted).row() }
            }
        }
    }

    private func detail(_ entry: CalendarFile.Entry) -> String? {
        guard let content = entry.content else { return nil }
        if let rule = content.rule { return "\(model.phrases.rule(rule, from: content.when.day)) from \(model.phrases.date(content.when.day))" }
        return model.phrases.whole(content.when)
    }
}

/// Someone else's event, and what the person answers.
private struct InvitationPage: View {
    let entry: CalendarFile.Entry
    let known: Event?
    @Environment(AppModel.self) private var model
    @State private var answer = Guest.Answer.yes
    @State private var mail: OutgoingMail?
    @State private var name = ""
    @State private var email = ""

    private var organizer: Guest { Guest(name: entry.fields[Field.organizerName] ?? entry.fields[Field.organizerEmail] ?? "Someone", email: entry.fields[Field.organizerEmail]) }

    var body: some View {
        let sender = model.state.preferences.sender, needsYou = sender == nil
        SheetPage(title: "Invitation") {
            if let content = entry.content {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Avatar(organizer)
                        Text(known == nil ? "\(organizer.firstName) invites you" : "\(organizer.firstName) sent a change").font(.system(size: Theme.text, weight: .semibold))
                    }
                    Text(content.title.filled ?? "Event").font(.system(size: 24, weight: .heavy))
                    Text(model.phrases.whole(content.when)).font(.system(size: Theme.text + 1))
                    if let rule = content.rule { Text(model.phrases.rule(rule, from: content.when.day)).font(.system(size: Theme.text)) }
                    if let place = content.place.filled { Label(place, systemImage: "mappin.and.ellipse").font(.system(size: Theme.text)) }
                }.colorCard(.number(model.color(of: known?.content ?? content))).padding(.top, 8)
                clashes(content.when)
            }
            SectionTitle("Are you going?")
            HStack(spacing: 8) { ForEach([Guest.Answer.yes, .maybe, .no], id: \.self) { choice in Button(choice.label) { answer = choice }.buttonStyle(.pill(choice == answer ? .primary : .plain, fills: true)).accessibilityAddTraits(choice == answer ? .isSelected : []) } }
            Footnote("An email with your answer to \(organizer.firstName) opens. You send it yourself. If the time changes, \(organizer.firstName) sends a new file. Open that one too, and this event is updated.")
            if needsYou {
                SectionTitle("You")
                Card { YouFields(name: $name, email: $email) }
                Footnote("Use the address that \(organizer.firstName) invited.")
            }
        } bottom: {
            HStack(spacing: 10) {
                Button("Only add it") { add(answers: false) }.buttonStyle(.pill(.plain, fills: true))
                Button("Add and answer") { add(answers: true) }.buttonStyle(.pill(fills: true)).disabled(needsYou && Guest.address(email) == nil)
            }
        }
        .mail($mail) { _ in model.sheet = nil }
        .onAppear {
            (name, email) = (model.state.preferences.name, model.state.preferences.email)
            if let before = known?.myAnswer { answer = before }
        }
    }

    @ViewBuilder private func clashes(_ when: When) -> some View {
        let own = when.interval(in: model.zone), days = when.days(in: model.zone)
        let others = when.isAllDay ? [] : model.occurrences(in: days).filter { $0.event != known?.id || known == nil }.filter { !$0.isAllDay && !$0.isCancelled && $0.interval.start < own.end && $0.interval.end > own.start }
        if !when.isAllDay {
            Card {
                if others.isEmpty { TwoLines(title: "You’re free then", detail: "Nothing else at that time").row() } else {
                    ForEach(others) { TwoLines(title: Phrases.title($0.content), detail: "At the same time, \(model.phrases.hours($0))").row() }
                }
            }.padding(.top, 14)
        }
    }

    private func add(answers: Bool) {
        Task {
            if answers, model.state.preferences.sender == nil {
                var new = model.state.preferences
                (new.name, new.email) = (name.filled ?? "", Guest.address(email) ?? "")
                guard await model.perform({ try await model.library.save(new) }) else { return }
            }
            guard await model.perform({ try await model.library.add([entry]) }), let event = await model.library.event(withUID: entry.uid) else { return }
            model.day = event.content.when.day
            guard answers else { model.sheet = nil; return }
            guard await model.perform({ try await model.library.save(edits: [event.id: [Field.answer: answer.rawValue]]) }), let sender = model.state.preferences.sender, let to = organizer.email else { return }
            mail = .answer(answer, to: event, on: entry.onlyDays.min(), organizer: to, from: sender, now: model.now)
        }
    }
}

private struct CancelledPage: View {
    let entry: CalendarFile.Entry
    let event: Event
    @Environment(AppModel.self) private var model

    var body: some View {
        SheetPage(title: "Canceled event") {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(event.organizer?.firstName ?? "The sender") canceled").font(.system(size: Theme.text, weight: .semibold))
                Text(Phrases.title(event.content)).font(.system(size: 24, weight: .heavy))
                Text(entry.onlyDays.isEmpty ? model.phrases.whole(event.content.when) : Phrases.list(entry.onlyDays.sorted().map { model.phrases.date($0) })).font(.system(size: Theme.text))
            }.colorCard(.number(model.color(of: event.content))).padding(.top, 8)
            Footnote("It stays in your calendar, crossed out, until you delete it.")
        } bottom: {
            HStack(spacing: 10) {
                if entry.onlyDays.isEmpty { Button("Delete it") { Task { if await model.perform({ try await model.library.delete([event.id]) }) { model.sheet = nil } } }.buttonStyle(.pill(.danger, fills: true)) }
                Button("Mark as canceled") { Task { if await model.perform({ try await model.library.cancel(entry) }) { model.sheet = nil } } }.buttonStyle(.pill(fills: true))
            }
        }
    }
}

/// Answers of guests, which are noted as soon as the file was opened.
private struct AnswersPage: View {
    let replies: [CalendarFile.Reply]
    @Environment(AppModel.self) private var model
    @State private var noted: [(event: Event, guest: Guest, isOutdated: Bool)] = []
    @State private var missing = 0
    @State private var isDone = false

    var body: some View {
        SheetPage(title: "Answers") {
            ForEach(noted, id: \.guest.id) { item in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Avatar(item.guest)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sentence(item.guest)).font(.system(size: 19, weight: .heavy))
                            Text("\(Phrases.title(item.event.content)), \(model.phrases.whole(item.event.content.when))").font(.system(size: Theme.text))
                        }
                    }
                    if item.isOutdated { Text("The answer is to an earlier time. Send the change, if you haven’t yet.").font(.system(size: Theme.small)) }
                }.colorCard(.number(model.color(of: item.event.content))).padding(.top, 8)
            }
            if missing > 0 { Footnote(noted.isEmpty ? "This is an answer to an event that isn’t in your calendar, or from someone who isn’t a guest of it." : "\(Phrases.count(missing, "more answer")) didn’t fit any event or guest.") }
        } bottom: { Button("Done") { model.sheet = nil }.buttonStyle(.pill(fills: true)) }
        .task {
            guard !isDone else { return }
            isDone = true
            for reply in replies {
                await model.perform { if let found = try await model.library.take(reply) { noted.append(found) } else { missing += 1 } }
            }
        }
    }

    private func sentence(_ guest: Guest) -> String { switch guest.answer { case .yes: "\(guest.firstName) is coming"; case .no: "\(guest.firstName) can’t come"; default: "\(guest.firstName) might come" } }
}
