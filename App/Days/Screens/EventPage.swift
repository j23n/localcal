import CalendarCore
import CalendarLibrary
import SwiftUI

/// An event: when, where, with whom, and what to have in mind about them.
struct EventPage: View {
    let opened: Occurrence
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var who: Guest?
    @State private var asksToDelete = false
    @State private var mail: OutgoingMail?
    @State private var afterMail: ((Bool) async -> Void)?
    #if os(iOS)
    @State private var editsDevice = false
    #endif

    private var event: Event? { model.event(opened) }

    /// As it is now, also after it was edited.
    private var occurrence: Occurrence {
        guard let event, let day = opened.day, let now = model.state.agenda.occurrence(of: event, on: day, zone: model.zone) else { return opened }
        return now
    }

    var body: some View {
        let content = occurrence.content
        SheetPage(title: "Event", action: event == nil ? nil : ("Edit", { edit() })) {
            head(content)
            if let event, event.organizer != nil { invitation(event) }
            if !content.guests.isEmpty { guests(content) }
            notes(content)
            details(content)
            if let event { actions(event, content) } else { deviceActions }
        }
        .sheet(item: $who) { guest in
            GuestPicker(name: guest.name) { choice in Task { if case let .person(person) = choice { await model.choose(person, for: guest, in: occurrence) } else { await model.choose(nil, for: guest, in: occurrence) } } }
        }
        .mail($mail) { isSent in Task { await afterMail?(isSent) } }
        #if os(iOS)
        .sheet(isPresented: $editsDevice) { if let event = model.device.event(opened) { DeviceEventPage(event: event, store: model.device.store) { editsDevice = false; model.device.refresh(); dismiss() }.ignoresSafeArea() } }
        #endif
        // It was deleted on another device.
        .onChange(of: event == nil) { _, isGone in if isGone, opened.event != nil { dismiss() } }
    }

    private func edit() {
        guard let event else { return }
        var draft = Draft(editing: event, on: opened.day, zone: model.zone)
        draft.invites = event.wasSent
        model.sheet = nil
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            model.sheet = .draft(draft)
        }
    }

    // MARK: Parts

    private func head(_ content: Content) -> some View {
        let phrases = model.phrases, hue = Hue.number(model.color(of: occurrence)), days = occurrence.days
        return VStack(alignment: .leading, spacing: 10) {
            Text(Phrases.title(content)).font(.system(size: 26, weight: .heavy)).strikethrough(occurrence.isCancelled).textSelection(.enabled).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 2) {
                Text(days.count == 1 || !occurrence.isAllDay ? "\(Phrases.name(days.lowerBound.weekday)), \(phrases.date(days.lowerBound, isShort: false))" : phrases.whole(content.when)).fontWeight(.semibold)
                if days.count == 1 || !occurrence.isAllDay { Text([phrases.hours(occurrence), phrases.until(occurrence.interval, isAllDay: occurrence.isAllDay)].compactMap(\.self).joined(separator: ", ")) }
                if let there = phrases.elsewhere(content.when) { Text(there) }
                if occurrence.isCancelled { Text("Canceled").fontWeight(.bold) }
            }.font(.system(size: Theme.text + 1))
            if let place = content.place.filled {
                HStack {
                    Label(place, systemImage: "mappin.and.ellipse").font(.system(size: Theme.text, weight: .medium)).textSelection(.enabled)
                    Spacer(minLength: 8)
                    if let url = directions(content.spot?.description ?? place) { Button("Directions") { openURL(url) }.buttonStyle(.pill(.raised(hue))) }
                }
            }
            if let place = content.place.filled, let spot = content.spot { PlaceMap(place: place, spot: spot) }
            if let link = content.link.filled, let url = URL(string: link), ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
                Button(call(url) ?? "Open link", systemImage: call(url) == nil ? "link" : "video") { openURL(url) }.buttonStyle(.pill(.filled(hue), fills: true))
            }
        }.colorCard(hue).padding(.top, 8)
    }

    private func directions(_ place: String) -> URL? {
        var parts = URLComponents(string: "https://maps.apple.com/")
        parts?.queryItems = [URLQueryItem(name: "daddr", value: place)]
        return parts?.url
    }

    /// A meeting on the web, by its address.
    private func call(_ url: URL) -> String? {
        let host = url.host()?.lowercased() ?? ""
        return [("zoom.us", "Join on Zoom"), ("meet.google.com", "Join on Meet"), ("teams.microsoft.com", "Join on Teams"), ("facetime.apple.com", "Join on FaceTime"), ("whereby.com", "Join on Whereby")].first { host == $0.0 || host.hasSuffix("." + $0.0) }?.1
    }

    private func invitation(_ event: Event) -> some View {
        let name = event.organizer?.firstName ?? "They", answer = occurrence.myAnswer ?? event.myAnswer
        return VStack(alignment: .leading, spacing: 0) {
            SectionTitle("\(name) invited you")
            HStack(spacing: 8) {
                ForEach([Guest.Answer.yes, .maybe, .no], id: \.self) { choice in
                    Button(choice.label) { reply(event, choice) }.buttonStyle(.pill(choice == answer ? .primary : .plain, fills: true)).accessibilityAddTraits(choice == answer ? .isSelected : [])
                }
            }
            Footnote("Your answer goes to \(name) by email, which you send yourself.")
        }
    }

    private func reply(_ event: Event, _ answer: Guest.Answer) {
        guard let organizer = event.organizer, let email = organizer.email else { return }
        let sender = model.state.preferences.sender
        Task {
            guard await model.perform({ try await model.library.save(edits: [event.id: [Field.answer: answer.rawValue]], from: [event]) }), let sender else { return }
            mail = .answer(answer, to: event, organizer: email, from: sender, now: model.now)
        }
    }

    private func guests(_ content: Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Who you’re seeing")
            Card { ForEach(content.guests) { guest in GuestInfo(guest: guest, event: event) { who = guest } } }
        }
    }

    @ViewBuilder private func notes(_ content: Content) -> some View {
        if let event, let theirs = event.fileNotes.filled { box("From \(event.organizer?.firstName ?? "the file")", theirs) }
        if event != nil, let text = content.notes.filled { box("Your notes", text) }
        if event == nil, let id = model.device.sharedID(opened) { MarkField(id: id, was: model.state.marks[id]?.notes ?? "") }
    }

    private func box(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title)
            Card { Text(Self.linked(text)).font(.system(size: Theme.text)).foregroundStyle(Theme.ink).textSelection(.enabled).padding(.horizontal, 16).padding(.vertical, 8) }
        }
    }

    /// Makes addresses in a text open.
    private static func linked(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return result }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let url = match.url, let range = Range(match.range, in: text), let place = Range(range, in: result) { result[place].link = url }
        }
        return result
    }

    private func details(_ content: Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Details")
            Card {
                FactRow("Calendar", model.calendarName(of: occurrence))
                if let rule = content.rule ?? event?.content.rule { FactRow("Repeats", model.phrases.rule(rule, from: event?.content.when.day ?? content.when.day)) } else if occurrence.isRepeating { FactRow("Repeats", "Yes") }
                if !content.alerts.isEmpty { FactRow("Alert", content.alerts.sorted().map { Phrases.alert($0, isAllDay: occurrence.isAllDay) }.joined(separator: "\n")) }
            }
        }
    }

    // MARK: Actions

    @ViewBuilder private func actions(_ event: Event, _ content: Content) -> some View {
        VStack(spacing: 10) {
            if event.organizer == nil, !content.guests.isEmpty, !event.isFromFile {
                Button(event.wasSent ? (event.outdatedGuests.isEmpty ? "Invite again" : "Send the change to guests") : "Invite guests", systemImage: "envelope") { invite(event) }.buttonStyle(.pill(event.outdatedGuests.isEmpty ? .plain : .primary, fills: true))
            }
            Button("Delete event", systemImage: "trash", role: .destructive) { asksToDelete = true }.buttonStyle(.pill(.danger, fills: true))
                .confirmationDialog(event.isRepeating ? "Delete which days?" : "Delete this event?", isPresented: $asksToDelete, titleVisibility: .visible) {
                    if event.wasSent, model.state.preferences.sender != nil {
                        if event.isRepeating { Button("Only this day, and tell the guests", role: .destructive) { cancel(event, .one) } }
                        Button(event.isRepeating ? "All days, and tell the guests" : "Delete and tell the guests", role: .destructive) { cancel(event, .all) }
                    }
                    if event.isRepeating {
                        Button("Only \(model.phrases.date(occurrence.days.lowerBound))", role: .destructive) { delete(.one) }
                        if let day = opened.day, day > event.content.when.day { Button("This and all later ones", role: .destructive) { delete(.later) } }
                        Button("All of them", role: .destructive) { delete(.all) }
                    } else { Button("Delete event", role: .destructive) { delete(.all) } }
                }
        }.padding(.top, 24)
    }

    private func invite(_ event: Event) {
        let day = event.isRepeating && event.isChanged(on: opened.day ?? event.content.when.day) ? opened.day : nil
        model.sheet = nil
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            model.sheet = .invite(event: event.id, day: day)
        }
    }

    private func delete(_ scope: Draft.Scope) { Task { await model.delete(occurrence, scope) } }

    /// Writes to the guests that it's off, and deletes it once that was sent.
    private func cancel(_ event: Event, _ scope: Draft.Scope) {
        guard let sender = model.state.preferences.sender else { return }
        let day = scope == .one ? opened.day : nil, to = occurrence.content.guests.filter { $0.asked != nil }.compactMap(\.email)
        afterMail = { isSent in if isSent { await model.delete(occurrence, scope) } }
        let title = Phrases.title(occurrence.content)
        // The file has to be newer than the invitation.
        let newer = event.applying([Field.sequence: String(event.sequence + 1)])
        mail = OutgoingMail(to: to, subject: "Canceled: \(title)", text: "\(title), \(model.phrases.whole(occurrence.content.when)), is canceled. Opening the attached file takes it out of your calendar.", fileName: OutgoingMail.fileName(title),
                            file: CalendarFile.cancellation(newer, on: day, from: sender, now: model.now))
    }

    @ViewBuilder private var deviceActions: some View {
        VStack(spacing: 10) {
            #if os(iOS)
            if model.device.event(opened) != nil { Button("Edit in \(model.calendarName(of: opened))", systemImage: "pencil") { editsDevice = true }.buttonStyle(.pill(.plain, fills: true)) }
            #else
            Button("Open Calendar", systemImage: "calendar") { if let url = URL(string: "ical://") { openURL(url) } }.buttonStyle(.pill(.plain, fills: true))
            #endif
            Footnote("This event is in another calendar on this \(AppModel.device). Only your notes about it are in Days.")
        }.padding(.top, 24)
    }
}

extension Guest.Answer {
    var label: String { switch self { case .yes: "Yes"; case .maybe: "Maybe"; case .no: "No" } }
    var said: String { switch self { case .yes: "Coming"; case .maybe: "Maybe coming"; case .no: "Not coming" } }
}

extension Phrases {
    /// "in 2 hours", while it's near
    func until(_ interval: DateInterval, isAllDay: Bool) -> String? {
        guard !isAllDay else { return nil }
        if interval.contains(now), interval.duration > 0 { return "now" }
        let minutes = Int((interval.start.timeIntervalSince(now) / 60).rounded(.up))
        return switch minutes {
        case 1..<60: "in \(Self.count(minutes, "minute"))"
        case 60..<720: "in \(Self.count(Int((Double(minutes) / 60).rounded()), "hour"))"
        default: nil
        }
    }
}

extension OutgoingMail {
    static func answer(_ answer: Guest.Answer, to event: Event, on day: Day? = nil, organizer: String, from sender: CalendarFile.Sender, now: Date) -> OutgoingMail {
        let title = event.content.title.filled ?? "Event", text = switch answer { case .yes: "Yes, I’m coming."; case .maybe: "Maybe. I’ll let you know."; case .no: "Sorry, I can’t come." }
        return OutgoingMail(to: [organizer], subject: "\(answer.label): \(title)", text: "\(text)\n\n\(sender.name)", fileName: OutgoingMail.fileName(title), file: CalendarFile.reply(to: event, on: day, answer, from: sender, now: now))
    }
}

/// Someone in an event, with what People or Contacts knows.
private struct GuestInfo: View {
    let guest: Guest
    let event: Event?
    let choose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        let person = model.directory.person(for: guest)
        if let person, person.id.hasPrefix("person:"), let url = Self.link(person.id) {
            Button { openURL(url) } label: { row(person, opens: true).contentShape(.rect) }.buttonStyle(.plain).accessibilityHint("Opens People")
        } else { row(person, opens: false) }
    }

    private func row(_ person: KnownPerson?, opens: Bool) -> some View {
        let candidates = model.directory.candidates(for: guest), hue = Hue.number(guest.color)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                if candidates.isEmpty || event == nil { Avatar(guest) } else { Avatar(initials: "?", hue: .plum) }
                TwoLines(title: guest.name, detail: detail(person, candidates))
                Spacer(minLength: 0)
                if let answer = guest.answer { Text(answer.said).font(.system(size: Theme.small, weight: .semibold)).foregroundStyle(answer == .no ? Theme.danger : Hue.green.ink) } else if guest.asked != nil { Text("Invited").font(.system(size: Theme.small)).foregroundStyle(Theme.muted) }
                if event != nil, !candidates.isEmpty { Button("Which \(guest.firstName)?", action: choose).buttonStyle(.pill(.quiet)) }
                if opens { Chevron() }
            }
            if let note = person?.note?.filled { Text(note).font(.system(size: Theme.small)).foregroundStyle(hue.ink).frame(maxWidth: .infinity, alignment: .leading).padding(12).background(hue.tint, in: .rect(cornerRadius: Theme.innerRadius)) }
        }.padding(.horizontal, 16).padding(.vertical, 8)
    }

    private func detail(_ person: KnownPerson?, _ candidates: [KnownPerson]) -> String? {
        if event != nil, !candidates.isEmpty { return "You know \(candidates.count)" }
        guard let person else { return guest.email }
        let known = person.circle ?? person.detail
        let birthday = person.birthday.map { "\(known == nil ? "Birthday" : "birthday") on \(Phrases.months[$0.month - 1]) \($0.day)" }
        return [known, birthday].compactMap(\.self).joined(separator: ", ").filled ?? guest.email
    }

    /// People opens this (docs/PEOPLE.md). iOS has an app of its own for `people:`.
    private static func link(_ person: String) -> URL? {
        guard SharePlace.people != nil else { return nil }
        var parts = URLComponents()
        (parts.scheme, parts.host, parts.queryItems) = ("com.j23n.people", "person", [URLQueryItem(name: "id", value: person)])
        return parts.url
    }
}

/// The person's own notes about an event of another calendar.
private struct MarkField: View {
    let id: String
    let was: String
    @Environment(AppModel.self) private var model
    @State private var text: String

    init(id: String, was: String) {
        (self.id, self.was) = (id, was)
        _text = State(initialValue: was)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Your notes")
            Card { TextField("Only you see these", text: $text, axis: .vertical).lineLimit(2...).textFieldStyle(.plain).font(.system(size: Theme.text)).padding(.horizontal, 16).padding(.vertical, 8) }
        }
        .onDisappear {
            guard text != was else { return }
            Task { await model.perform { try await model.library.mark(id, notes: text, was: was) } }
        }
    }
}
