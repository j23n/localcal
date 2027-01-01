import CalendarCore
import CalendarLibrary
import SwiftUI
import SyncKitUI

struct SettingsPage: View {
    enum Place: Hashable { case sync, calendar(String), newCalendar, acknowledgments, license(Acknowledgment) }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var path: [Place] = []
    @State private var preferences = Preferences()
    @State private var exported: ExportedFile?
    @State private var isExporting = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Card {
                        Button { path.append(.sync) } label: { HStack { SyncStatusRow(model: model.syncModel).foregroundStyle(Theme.ink); Chevron() }.font(.system(size: Theme.text)).row().contentShape(.rect) }.buttonStyle(.plain)
                        if !model.questions.isEmpty { LinkRow(title: "To review", value: "\(model.questions.count)") { model.sheet = .questions } }
                    }.padding(.top, 8)
                    calendars
                    people
                    newEvents
                    you
                    files
                    Card { LinkRow(title: "Acknowledgments") { path.append(.acknowledgments) } }.padding(.top, 22)
                    Footnote("Days \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                }.frame(maxWidth: 640).padding(.horizontal, Theme.margin).padding(.bottom, 24).frame(maxWidth: .infinity)
            }
            .background(Theme.page).navigationTitle("Settings").inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .navigationDestination(for: Place.self) { page($0).inlineTitle() }
        }
        .tint(Theme.accent).fontDesign(.rounded)
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 560, minHeight: 560, idealHeight: 720)
        #endif
        .fileExporter(isPresented: $isExporting, item: exported, contentTypes: [.calendarFile], defaultFilename: "Days.ics") { result in if case let .failure(error) = result { model.fail(error) } }
        .onAppear {
            preferences = model.state.preferences
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "sync") { path = [.sync] }
            #endif
        }
        // Text is saved when the person is done with it.
        .onDisappear { save() }
    }

    @ViewBuilder private func page(_ place: Place) -> some View {
        switch place {
        case .sync: SyncView(model: model.syncModel) { questions }.scrollContentBackground(.hidden).background(Theme.page).navigationTitle("Sync")
        case let .calendar(id): CalendarPage(info: model.state.calendar(id), isNew: false)
        case .newCalendar: CalendarPage(info: CalendarInfo(name: "", color: model.state.calendars.count % Hue.people.count, order: Double(model.state.calendars.count)), isNew: true)
        case .acknowledgments: AcknowledgmentsPage { path.append(.license($0)) }
        case let .license(package): LicensePage(package: package)
        }
    }

    private func save() {
        guard preferences != model.state.preferences else { return }
        var new = preferences
        if let email = new.email.filled { new.email = Guest.address(email) ?? model.state.preferences.email }
        Task { await model.perform { try await model.library.save(new) } }
    }

    @ViewBuilder private var questions: some View {
        if model.conflicts > 0 { Section { Button("\(Phrases.count(model.conflicts, "event")) to review") { model.sheet = .questions } } }
    }

    // MARK: Parts

    private var calendars: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Calendars")
            Card {
                ForEach(model.state.calendars) { calendar in
                    HStack(spacing: 12) {
                        Button { path.append(.calendar(calendar.id)) } label: {
                            HStack(spacing: 12) {
                                Circle().fill(Hue.number(calendar.color).ink).frame(width: 12, height: 12)
                                TwoLines(title: calendar.name, detail: "In Days, encrypted")
                                Spacer(minLength: 0)
                            }.contentShape(.rect)
                        }.buttonStyle(.plain)
                        if model.state.calendars.count > 1 { visible(calendar.name, Binding { !model.hidden.contains(calendar.id) } set: { if $0 { model.hidden.remove(calendar.id) } else { model.hidden.insert(calendar.id) } }) }
                    }.row()
                }
                Button("New calendar", systemImage: "plus") { path.append(.newCalendar) }.buttonStyle(.plain).font(.system(size: Theme.text, weight: .semibold)).foregroundStyle(Theme.accent).row()
            }
            SectionTitle("On this \(AppModel.device)")
            Card {
                switch model.device.permission {
                case .notAsked: LinkRow(title: "Show calendars of this \(AppModel.device)", detail: "They stay in their accounts") { Task { await model.device.ask() } }
                case .denied: systemSettings("Calendars are turned off", "Allow them in the system’s settings", pane: "Privacy_Calendars")
                case .allowed:
                    ForEach(model.device.calendars) { calendar in
                        HStack(spacing: 12) {
                            Circle().fill(Hue.number(calendar.color).ink).frame(width: 12, height: 12)
                            TwoLines(title: calendar.name, detail: calendar.account.filled)
                            Spacer(minLength: 0)
                            visible(calendar.name, Binding { !model.device.hidden.contains(calendar.id) } set: { if $0 { model.device.hidden.remove(calendar.id) } else { model.device.hidden.insert(calendar.id) } })
                        }.row()
                    }
                    if model.device.calendars.isEmpty { Text("No calendars").foregroundStyle(Theme.muted).font(.system(size: Theme.text)).row() }
                }
            }
        }
    }

    private func visible(_ name: String, _ isOn: Binding<Bool>) -> some View { Toggle("Show \(name)", isOn: isOn).labelsHidden().tint(Theme.accent) }

    private func systemSettings(_ title: String, _ detail: String, pane: String) -> some View {
        LinkRow(title: title, detail: detail) {
            #if os(iOS)
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            #else
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { openURL(url) }
            #endif
        }
    }

    private var people: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("People")
            Card {
                switch (model.people.source, model.people.permission) {
                case (.people, _): TwoLines(title: "Connected to People", detail: model.people.people.count == 1 ? "1 person" : "\(model.people.people.count) people").row()
                case (_, .notAsked): LinkRow(title: "Use your contacts", detail: "Finds whom you mean, and shows birthdays") { Task { await model.people.ask() } }
                case (_, .allowed): TwoLines(title: "Uses your contacts", detail: "\(model.people.people.count) people. Days never changes them").row()
                case (_, .denied): systemSettings("Contacts are turned off", "Allow them in the system’s settings", pane: "Privacy_Contacts")
                }
                if model.people.source == .people || model.sharesWithPeople {
                    HStack(spacing: 12) {
                        TwoLines(title: "Share your events with People", detail: "Titles, places, times and guests, but not your notes")
                        Spacer(minLength: 0)
                        Toggle("Share your events with People", isOn: Bindable(model).sharesWithPeople).labelsHidden().tint(Theme.accent)
                    }.row()
                }
            }
            if let problem = model.people.problem {
                Footnote("Days couldn’t read what People shares. \(problem)")
            } else if model.people.source != .people, SharePlace.people != nil {
                Footnote("If you use the People app, you can share your people with Days in its settings.")
            }
        }
        .task { await model.people.refresh() }
    }

    private var newEvents: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("New events")
            Card {
                PickerRow("Length", selection: $preferences.length) { ForEach(Set([15, 30, 45, 60, 90, 120, preferences.length]).sorted(), id: \.self) { Text(Phrases.length($0 * 60)).tag($0) } }
                PickerRow("Alert", selection: $preferences.alert) { alertRows(isAllDay: false, with: preferences.alert) }
                PickerRow("Alert for whole days", selection: $preferences.allDayAlert) { alertRows(isAllDay: true, with: preferences.allDayAlert) }
                #if os(iOS)
                Toggle(isOn: Bindable(model).showsOnLockScreen) { TwoLines(title: "Next event on the lock screen", detail: "From 30 minutes before it starts") }.row()
                #endif
            }.font(.system(size: Theme.text)).tint(Theme.accent)
        }
    }

    @ViewBuilder private func alertRows(isAllDay: Bool, with now: Int?) -> some View {
        Text("None").tag(Int?.none)
        ForEach(AlertChoices.of(isAllDay: isAllDay, with: Set([now].compactMap(\.self))), id: \.self) { Text(Phrases.alert($0, isAllDay: isAllDay)).tag(Int?.some($0)) }
    }

    private var you: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("You")
            Card { YouFields(name: $preferences.name, email: $preferences.email) }
            Footnote("Goes into the invites and answers that you send.")
        }
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Files")
            Card {
                LinkRow(title: "Import a file", value: ".ics") {
                    dismiss()
                    Task {
                        try? await Task.sleep(for: .milliseconds(500))
                        model.isImporting = true
                    }
                }
                LinkRow(title: "Export everything", value: ".ics") {
                    Task {
                        exported = ExportedFile(data: await model.library.export())
                        isExporting = true
                    }
                }
            }
            Footnote("The exported file isn’t encrypted. Any calendar app can read it.")
        }
    }
}

struct ExportedFile: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation { DataRepresentation(exportedContentType: .calendarFile) { $0.data } }
}

/// A calendar's name and color.
private struct CalendarPage: View {
    @State var info: CalendarInfo
    let isNew: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var asksToDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Card { TextField("Name", text: $info.name).textFieldStyle(.plain).font(.system(size: 18, weight: .bold)).row() }.padding(.top, 8)
                SectionTitle("Color")
                Card {
                    Wrapping(spacing: 10) {
                        swatch(nil, "Plum")
                        ForEach(Hue.people.indices, id: \.self) { swatch($0, Hue.names[$0]) }
                    }.padding(.horizontal, 16).padding(.vertical, 10)
                }
                if !isNew, info.id != Content.firstCalendar {
                    Button("Delete calendar", role: .destructive) { asksToDelete = true }.buttonStyle(.pill(.danger, fills: true)).padding(.top, 24)
                        .confirmationDialog("Delete \(info.name)?", isPresented: $asksToDelete, titleVisibility: .visible) {
                            Button("Delete calendar", role: .destructive) { Task { if await model.perform({ try await model.library.deleteCalendar(info.id) }) { dismiss() } } }
                        } message: { Text("Its events move to \(model.state.calendar(Content.firstCalendar).name).") }
                }
            }.frame(maxWidth: 640).padding(.horizontal, Theme.margin).frame(maxWidth: .infinity)
        }
        .background(Theme.page).navigationTitle(isNew ? "New calendar" : "Calendar")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { if await model.perform({ try await model.library.save(info) }) { dismiss() } } }.disabled(info.name.filled == nil) } }
    }

    private func swatch(_ number: Int?, _ name: String) -> some View {
        Button { info.color = number } label: {
            Circle().fill(Hue.number(number).mid).frame(width: 40, height: 40).overlay { if info.color == number { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(Hue.number(number).ink) } }.frame(width: 44, height: 44).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(info.color == number ? .isSelected : [])
    }
}

/// A package in the app. `License-<id>.txt` holds its license, by the name it
/// has in Package.resolved.
struct Acknowledgment: Hashable {
    let name: String, detail: String, id: String

    static let all = [
        Acknowledgment(name: "SyncKit", detail: "Syncs between your devices", id: "synckit"),
        Acknowledgment(name: "Automerge", detail: "Merges edits", id: "automerge-swift"),
        Acknowledgment(name: "SQLCipher", detail: "Encrypts what sync keeps", id: "sqlcipher.swift"),
        Acknowledgment(name: "Swift Crypto", detail: "Used by SyncKit", id: "swift-crypto"),
        Acknowledgment(name: "SwiftASN1", detail: "Used by Swift Crypto", id: "swift-asn1"),
    ]

    var license: String { Bundle.main.url(forResource: "License-\(id)", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" }
}

private struct AcknowledgmentsPage: View {
    let open: (Acknowledgment) -> Void

    var body: some View {
        ScrollView {
            Card { ForEach(Acknowledgment.all, id: \.id) { package in LinkRow(title: package.name, detail: package.detail) { open(package) } } }.frame(maxWidth: 640).padding(Theme.margin).frame(maxWidth: .infinity)
        }.background(Theme.page).navigationTitle("Acknowledgments")
    }
}

private struct LicensePage: View {
    let package: Acknowledgment
    var body: some View {
        ScrollView { Text(package.license).font(.system(size: 13)).monospaced().foregroundStyle(Theme.ink).textSelection(.enabled).frame(maxWidth: 640, alignment: .leading).padding(Theme.margin).frame(maxWidth: .infinity) }
            .background(Theme.page).navigationTitle(package.name)
    }
}
