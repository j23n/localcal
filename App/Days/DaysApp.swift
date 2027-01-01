import CalendarLibrary
import CoreSpotlight
import SwiftUI
import SyncKit
import SyncKitUI
import UserNotifications

@main
struct DaysApp: App {
    @State private var launch = Launch.shared
    #if os(iOS)
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    #else
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    #endif

    var body: some Scene {
        #if os(iOS)
        WindowGroup { LaunchView(launch: launch) }
        #else
        Window("Days", id: "main") { LaunchView(launch: launch).frame(minWidth: 820, minHeight: 560) }
            .defaultSize(width: 1100, height: 800)
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button("New Event") { launch.model?.newEvent() }.keyboardShortcut("n").disabled(launch.model == nil)
                    Button("Import…") { launch.model?.isImporting = true }.keyboardShortcut("i").disabled(launch.model == nil)
                }
                CommandGroup(replacing: .appSettings) { Button("Settings…") { launch.model?.sheet = .settings }.keyboardShortcut(",").disabled(launch.model == nil) }
                CommandGroup(before: .toolbar) {
                    Button("Today") { launch.model?.goToToday() }.keyboardShortcut("t")
                    Button("Day Before") { launch.model?.move(by: -1) }.keyboardShortcut(.leftArrow)
                    Button("Day After") { launch.model?.move(by: 1) }.keyboardShortcut(.rightArrow)
                    Divider()
                }
            }
        #endif
    }
}

/// Opens the library, or says why it can't be opened. The app and what Siri asks
/// of it share one, because only one can open the library.
@Observable
final class Launch {
    static let shared = Launch()
    private(set) var model: AppModel?
    private(set) var problem: (any Error)?

    private init() {
        NewEventIntent.open = { [weak self] in if let url = AppLink.new { self?.model?.open(url) } }
        open()
    }

    func open(startsAgain: Bool = false) {
        do {
            model = try AppModel.make(startsAgain: startsAgain)
            problem = nil
            model?.begin()
        } catch { problem = error }
    }
}

struct LaunchView: View {
    let launch: Launch
    @Environment(\.scenePhase) private var phase

    var body: some View {
        page.syncColors(card: Theme.card, page: Theme.page, textOnTint: Theme.onInk).background(Theme.page).tint(Theme.accent).fontDesign(.rounded)
    }

    @ViewBuilder private var page: some View {
        if let model = launch.model { open(model) } else if let problem = launch.problem as? SyncError {
            SyncOpeningFailureView(app: .days, error: problem) { launch.open() } startAgain: { launch.open(startsAgain: true) }
        } else {
            ContentUnavailableView {
                Label("Couldn’t open Days", systemImage: "lock.trianglebadge.exclamationmark")
            } description: { Text("The key on this device is missing or locked. \(launch.problem?.localizedDescription ?? "")") } actions: { Button("Try Again") { launch.open() } }
        }
    }

    @ViewBuilder private func open(_ model: AppModel) -> some View {
        Group {
            switch model.opening {
            case .loading: Theme.page.ignoresSafeArea()
            case .welcome: SyncWelcomeView(model: model.syncModel, icon: Image("Icon")) { model.opening = .setup }
            case .setup: SetupPage()
            case .app: RootView()
            }
        }
        .environment(model)
        .onOpenURL { model.open($0) }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String { model.open(event: id) }
        }
        .onChange(of: phase, initial: true) { _, phase in model.setActive(phase != .background) }
    }
}

/// Receives pushes from iCloud, and taps on notifications.
final class AppDelegate: NSObject, UNUserNotificationCenterDelegate {
    /// The library may have to open first.
    static var opened: String? { didSet { if let opened, let model = Launch.shared.model { Self.opened = nil; model.open(event: opened) } } }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["event"] as? String, response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        await MainActor.run { Self.opened = id }
    }
}

#if os(iOS)
extension AppDelegate: UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification info: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        guard let model = Launch.shared.model else { return .noData }
        await model.syncAfterPush()
        return .newData
    }
}
#else
extension AppDelegate: NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { UNUserNotificationCenter.current().delegate = self }
    /// When the person comes back from People. The scene's phase may not change then.
    func applicationDidBecomeActive(_ notification: Notification) { Task { await Launch.shared.model?.people.refresh() } }
    func application(_ application: NSApplication, didReceiveRemoteNotification info: [String: Any]) { Task { await Launch.shared.model?.syncAfterPush() } }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
#endif
