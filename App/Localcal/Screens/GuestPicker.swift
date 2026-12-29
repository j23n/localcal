import CalendarCore
import SwiftUI

/// Finds a person among all that the person knows, or takes a name as it is.
struct GuestPicker: View {
    enum Choice { case person(KnownPerson), name(Guest) }
    /// Whom it's about, such as "Hanna". Empty when adding someone.
    var name = ""
    let pick: (Choice) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        let found = model.directory.find(query), shown = found.prefix(60), text = query.filled ?? name
        SheetPage(title: name.isEmpty ? "Add guest" : "Which \(name)?", close: "Cancel") {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                TextField(name.isEmpty ? "Name or email" : "Search", text: $query).textFieldStyle(.plain).autocorrectionDisabled().focused($isTyping).onSubmit { if let first = found.first { choose(.person(first)) } else { chooseText(text) } }
            }.font(.system(size: Theme.text)).padding(.horizontal, 14).frame(minHeight: 44).background(Theme.card, in: .capsule).padding(.top, 8)
            if !model.directory.people.isEmpty {
                Footnote(found.isEmpty ? "Nobody found" : found.count == 1 ? "1 person" : "\(found.count) people, those you see most first")
            }
            if !shown.isEmpty {
                Card {
                    ForEach(shown) { person in
                        Button { choose(.person(person)) } label: {
                            HStack(spacing: 12) {
                                Avatar(person.guest)
                                TwoLines(title: person.name, detail: person.detail ?? person.circle ?? person.emails.first)
                                Spacer(minLength: 0)
                            }.row().contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }.padding(.top, 10)
            }
            if let text = text.filled {
                Card { LinkRow(title: name.isEmpty ? "Add “\(text)”" : "Someone else", detail: name.isEmpty ? "Not linked to anyone" : "Keep only the name “\(name)”") { chooseText(name.isEmpty ? text : name) } }.padding(.top, 14)
            }
        }
        .onAppear {
            query = name
            if name.isEmpty { isTyping = true }
        }
    }

    private func chooseText(_ text: String) {
        guard let text = text.filled else { return }
        let email = Guest.address(text)
        choose(.name(Guest(name: text, email: email)))
    }

    private func choose(_ choice: Choice) {
        pick(choice)
        dismiss()
    }
}
