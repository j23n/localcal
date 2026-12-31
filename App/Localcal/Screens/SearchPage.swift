import CalendarCore
import SwiftUI

/// Finds events by their title, guests, place and notes.
struct SearchPage: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        let found = query.filled == nil ? [] : model.state.agenda.search(query), coming = found.compactMap { event in event.next(from: model.today).map { (event, $0) } }.sorted { $0.1 < $1.1 }
        let ids = Set(coming.map(\.0.id)), over = found.filter { !ids.contains($0.id) }.map { ($0, $0.content.when.day) }
        SheetPage(title: "Search") {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                TextField("Title, person, place or notes", text: $query).textFieldStyle(.plain).autocorrectionDisabled().focused($isTyping)
            }.font(.system(size: Theme.text)).padding(.horizontal, 14).frame(minHeight: 44).background(Theme.card, in: .capsule).padding(.top, 8)
            section("Coming", coming)
            section("Before", over)
            if query.filled != nil, found.isEmpty { Footnote("Nothing found. Events in other calendars on this \(AppModel.device) aren’t searched.") }
        }.onAppear { isTyping = true }
    }

    @ViewBuilder private func section(_ title: String, _ events: [(Event, Day)]) -> some View {
        let shown = events.prefix(80).compactMap { model.state.agenda.occurrence(of: $0.0, on: $0.1, zone: model.zone) }
        if !shown.isEmpty {
            SectionTitle(title)
            Card { ForEach(shown) { EventRow(occurrence: $0, saysDay: true) } }
        }
    }
}
