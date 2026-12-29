import SwiftUI

/// What a new device can connect. All of it can wait.
struct SetupPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Set up Localcal").font(.system(size: 30, weight: .heavy)).foregroundStyle(Theme.ink).padding(.top, 32)
                Text("All of it can wait. It’s in Settings too.").font(.system(size: Theme.text)).foregroundStyle(Theme.muted)
                CalendarsCard()
                PeopleCard()
            }.frame(maxWidth: 560).padding(.horizontal, Theme.margin).frame(maxWidth: .infinity)
        }
        .background(Theme.page)
        .safeAreaInset(edge: .bottom) { Button("Open my calendar") { model.finishSetup() }.buttonStyle(.pill(fills: true)).frame(maxWidth: 560).padding(Theme.margin) }
    }
}

struct SetupCard<Below: View>: View {
    let icon: String
    let title: String
    let detail: String
    let hue: Hue
    @ViewBuilder let below: Below

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 40).background(hue.mid, in: .circle).accessibilityHidden(true)
                Text(title).font(.system(size: 18, weight: .bold))
            }
            Text(detail).font(.system(size: Theme.text)).fixedSize(horizontal: false, vertical: true)
            below
        }.colorCard(hue)
    }
}

private struct CalendarsCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SetupCard(icon: "calendar", title: "Calendars on this \(AppModel.device)", detail: "Shows them beside your own events. They stay in their accounts.", hue: .blue) {
            switch model.device.permission {
            case .notAsked: Button("Continue") { Task { await model.device.ask() } }.buttonStyle(.pill(.filled(.blue)))
            case .allowed: Label("\(model.device.calendars.count) calendars shown", systemImage: "checkmark").font(.system(size: Theme.text, weight: .semibold))
            case .denied: Text("Turned off. You can allow it in the system’s settings, under Privacy.").font(.system(size: Theme.small))
            }
        }
    }
}

private struct PeopleCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let usesPeople = model.people.source == .people
        SetupCard(icon: "person.2", title: usesPeople ? "People" : "Contacts", detail: usesPeople ? "Localcal knows the people in your People app, with their birthdays and who is due." : "Finds whom you mean when you type a name, and shows birthdays. Without it, guests are names that you type.", hue: .green) {
            if usesPeople { Label("\(model.people.people.count) people connected", systemImage: "checkmark").font(.system(size: Theme.text, weight: .semibold)) } else {
                switch model.people.permission {
                case .notAsked: Button("Continue") { Task { await model.people.ask() } }.buttonStyle(.pill(.filled(.green)))
                case .allowed: Label("\(model.people.people.count) contacts connected", systemImage: "checkmark").font(.system(size: Theme.text, weight: .semibold))
                case .denied: Text("Turned off. You can allow it in the system’s settings, under Privacy.").font(.system(size: Theme.small))
                }
            }
        }
    }
}
