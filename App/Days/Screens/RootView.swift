import CalendarCore
import SwiftUI
import SyncKitUI
import UniformTypeIdentifiers

/// The app after it opened. A narrow window has tabs for the day and the month,
/// and a wide one shows both.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var width: CGFloat = 0
    @State private var tab = Tabs.day

    enum Tabs: String {
        case day, month
        /// Not a page: it opens the editor.
        case new
    }

    var body: some View {
        @Bindable var model = model
        Group { if width == 0 { Theme.page } else if width >= 760 { wide } else { narrow } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .background(Theme.page)
            .overlay(alignment: .bottom) { UndoBar().padding(.bottom, width >= 760 ? 20 : 76) }
            .sheet(item: $model.sheet, onDismiss: model.showWaiting) { sheet in page(sheet).environment(model) }
            .fileImporter(isPresented: $model.isImporting, allowedContentTypes: [.calendarFile]) { result in
                switch result { case let .success(url): model.read(url); case let .failure(error): model.fail(error) }
            }
            .alert("Something went wrong", isPresented: Binding { model.problem != nil } set: { if !$0 { model.problem = nil } }) { Button("OK") {} } message: { Text(model.problem ?? "") }
            #if DEBUG
            .onAppear { if let start = UserDefaults.standard.string(forKey: "tab").flatMap(Tabs.init) { tab = start } }
            #endif
    }

    @ViewBuilder private func page(_ sheet: AppModel.Sheet) -> some View {
        switch sheet {
        case let .event(occurrence): EventPage(opened: occurrence)
        case let .draft(draft): Editor(draft: draft)
        case let .who(guest, occurrence):
            GuestPicker(name: guest.name) { choice in
                if case let .person(person) = choice { Task { await model.choose(person, for: guest, in: occurrence) } } else { Task { await model.choose(nil, for: guest, in: occurrence) } }
            }
        case let .invite(event, day): InvitePage(id: event, day: day)
        case let .file(file): FilePage(opened: file)
        case .questions: ReviewPage()
        case .settings: SettingsPage()
        case .search: SearchPage()
        }
    }

    @ViewBuilder private var narrow: some View {
        #if os(iOS)
        TabView(selection: $tab) {
            Tab("Day", systemImage: "sun.max", value: Tabs.day) { DayPage() }
            Tab("Month", systemImage: "calendar", value: Tabs.month) { MonthPage() }
            // iOS 26 shows the tab for searching apart from the others, where the
            // thumb is. iOS 27 has it in the same bar.
            Tab("New Event", systemImage: "plus", value: Tabs.new, role: .search) { Theme.page.ignoresSafeArea() }
        }
        .tint(Theme.accent)
        .onChange(of: tab) { before, now in
            guard now == .new else { return }
            tab = before
            model.newEvent()
        }
        #else
        DayPage()
        #endif
    }

    private var wide: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                MonthPage(isBeside: true)
                Button("New Event", systemImage: "plus") { model.newEvent() }.buttonStyle(.pill(fills: true)).padding(Theme.margin)
            }.frame(width: 340).background(Theme.card)
            Rectangle().fill(Theme.line).frame(width: 1).ignoresSafeArea()
            DayPage()
        }
    }
}

extension UTType {
    nonisolated static let calendarFile = UTType("com.apple.ical.ics") ?? .calendarEvent
}

/// What was just done, with a way back, for a few seconds.
private struct UndoBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let undo = model.undo, model.sheet == nil {
                HStack(spacing: 14) {
                    Text(undo.text).fontWeight(.medium)
                    Button("Undo") { Task { await model.takeBack(undo) } }.fontWeight(.bold).buttonStyle(.plain).frame(minHeight: Theme.touch).contentShape(.rect)
                }
                .font(.system(size: Theme.text)).foregroundStyle(Theme.onInk).padding(.horizontal, 20).background(Theme.ink, in: .capsule)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: undo.id) {
                    try? await Task.sleep(for: .seconds(8))
                    if !Task.isCancelled, model.undo?.id == undo.id { model.undo = nil }
                }
            }
        }.animation(.snappy, value: model.undo?.id)
    }
}
