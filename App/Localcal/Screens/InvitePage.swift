import CalendarCore
import CalendarLibrary
import SwiftUI

/// Sends an event to its guests, from the person's own mail app.
struct InvitePage: View {
    let id: String
    /// Set when only this day of a series changed.
    let day: Day?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var mail: OutgoingMail?
    @State private var left: Set<String> = []
    @State private var name = ""
    @State private var email = ""
    @State private var shared: URL?

    var body: some View {
        if let event = model.state.agenda.events[id] { page(event) } else { ContentUnavailableView("This event was deleted", systemImage: "calendar") }
    }

    private func page(_ event: Event) -> some View {
        let content = day.map { event.content(on: $0) } ?? event.content, sender = model.state.preferences.sender
        let reachable = content.guests.filter { $0.email != nil }, chosen = reachable.filter { !left.contains($0.id) }, isSent = !reachable.isEmpty && reachable.allSatisfy { ($0.asked ?? -1) >= event.sequence }
        return SheetPage(title: "Send an invite") {
            VStack(alignment: .leading, spacing: 4) {
                Text(Phrases.title(content)).font(.system(size: 22, weight: .heavy))
                Text(model.phrases.whole(content.when)).font(.system(size: Theme.text))
            }.colorCard(.number(content.mainGuest?.color)).padding(.top, 8)
            if sender == nil { you }
            SectionTitle("Who gets an invite")
            Card { ForEach(content.guests) { row($0, event) } }
            if reachable.count > 1 { Footnote("The guests see each other’s names and email addresses.") }
            if let sender, !reachable.isEmpty {
                SectionTitle("The email")
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(subject(content, event)).fontWeight(.bold)
                        Text(text(content, event, chosen, sender))
                        Label(OutgoingMail.fileName(Phrases.title(content)), systemImage: "paperclip").foregroundStyle(Theme.muted)
                    }.font(.system(size: Theme.text)).foregroundStyle(Theme.ink).padding(.horizontal, 16).padding(.vertical, 8)
                }
                Footnote("Your mail app opens with this filled in. Nothing goes out until you send it. Answers come to your mailbox: open the file in one with Localcal, and the guest’s answer shows in the event.")
            }
            if reachable.count < content.guests.count, let shared {
                ShareLink(item: shared) { Label("Share the invite another way", systemImage: "square.and.arrow.up") }.buttonStyle(.pill(.plain, fills: true)).padding(.top, 14)
            }
        } bottom: {
            if isSent { Button("Done") { dismiss() }.buttonStyle(.pill(fills: true)) } else if let sender {
                Button("Open in Mail") {
                    mail = OutgoingMail(to: chosen.compactMap(\.email), subject: subject(content, event), text: text(content, event, chosen, sender), fileName: OutgoingMail.fileName(Phrases.title(content)), file: CalendarFile.invitation(event, on: day, from: sender, now: model.now))
                }.buttonStyle(.pill(fills: true)).disabled(chosen.isEmpty)
            } else { Button("Continue") { saveYou() }.buttonStyle(.pill(fills: true)).disabled(Guest.address(email) == nil) }
        }
        .mail($mail) { isSent in if isSent { Task { await model.perform { try await model.library.sent(id, to: Set(chosen.map(\.id)), on: day) } } } }
        .task(id: sender) { shared = share(event, sender) }
        .onAppear { (name, email) = (model.state.preferences.name, model.state.preferences.email) }
    }

    private var you: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Who is inviting?")
            Card { YouFields(name: $name, email: $email) }
            Footnote("Guests see this, and answer to this address. It’s saved for the next time, and in Settings.")
        }
    }

    private func saveYou() {
        var new = model.state.preferences
        (new.name, new.email) = (name.filled ?? "", Guest.address(email) ?? "")
        Task { await model.perform { try await model.library.save(new) } }
    }

    private func row(_ guest: Guest, _ event: Event) -> some View {
        HStack(spacing: 12) {
            Avatar(guest)
            TwoLines(title: guest.name, detail: guest.email ?? "No email address")
            Spacer(minLength: 0)
            if (guest.asked ?? -1) >= event.sequence { Label("Invited", systemImage: "checkmark").font(.system(size: Theme.small, weight: .semibold)).foregroundStyle(Hue.green.ink) } else if guest.email != nil {
                Toggle("Invite \(guest.name)", isOn: Binding { !left.contains(guest.id) } set: { if $0 { left.remove(guest.id) } else { left.insert(guest.id) } }).labelsHidden().tint(Theme.accent)
            }
        }.row()
    }

    private func subject(_ content: Content, _ event: Event) -> String { (event.outdatedGuests.isEmpty ? "" : "Changed: ") + "\(Phrases.title(content)), \(model.phrases.fullDay(content.when))" }

    private func text(_ content: Content, _ event: Event, _ guests: [Guest], _ sender: CalendarFile.Sender) -> String {
        let when = [model.phrases.fullDay(content.when), model.phrases.hours(content.when).lowercasedFirst, content.place.filled].compactMap(\.self).joined(separator: ", ")
        let hello = guests.isEmpty ? "Hi," : "Hi \(Phrases.list(guests.map(\.firstName))),"
        return "\(hello)\n\n\(event.outdatedGuests.isEmpty ? "are you free for this?" : "this has changed. It’s now:")\n\n\(content.title.filled ?? "Getting together")\n\(when)\n\nThe attached file adds it to your calendar.\n\n\(sender.name)"
    }

    private func share(_ event: Event, _ sender: CalendarFile.Sender?) -> URL? {
        guard let sender else { return nil }
        let title = Phrases.title(event.content)
        return try? OutgoingMail(to: [], subject: title, text: "", fileName: OutgoingMail.fileName(title), file: CalendarFile.invitation(event, on: day, from: sender, now: model.now)).written()
    }
}

extension Phrases {
    /// "Sunday, December 27", which is right on any day it's read.
    func fullDay(_ when: When) -> String {
        let days = when.days(in: zone), first = "\(Self.name(days.lowerBound.weekday)), \(date(days.lowerBound, isShort: false))"
        return when.isAllDay && days.count > 1 ? "\(first) – \(Self.name(days.upperBound.weekday)), \(date(days.upperBound, isShort: false))" : first
    }
}

/// The person's own name and address.
struct YouFields: View {
    @Binding var name: String
    @Binding var email: String

    var body: some View {
        Group {
            TextField("Your name", text: $name).textContentType(.name)
            TextField("Your email", text: $email).textContentType(.emailAddress).autocorrectionDisabled()
                #if os(iOS)
                .keyboardType(.emailAddress).textInputAutocapitalization(.never)
                #endif
        }.textFieldStyle(.plain).font(.system(size: Theme.text)).row()
    }
}
