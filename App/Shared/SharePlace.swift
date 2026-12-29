import CalendarShare
import Foundation

/// Where the app leaves files for its widgets, and where it finds what People
/// left. A build without a team has neither.
nonisolated enum SharePlace {
    static let widgets = place(group: "LocalcalAppGroup", keychain: "LocalcalKeychain", service: "widgets")
    static let people = place(group: "LocalcalPeopleGroup", keychain: "LocalcalPeopleKeychain", service: "localcal")

    struct Place: Sendable {
        let folder: URL
        let key: ShareKey

        /// `nil` before the other side has made the key.
        func file(_ name: String) throws -> SealedFile? { try key.read().map { SealedFile(folder.appending(path: name), key: $0) } }
        /// For the side that writes.
        func fileOrMake(_ name: String) throws -> SealedFile { SealedFile(folder.appending(path: name), key: try key.readOrMake()) }
    }

    private static func place(group: String, keychain: String, service: String) -> Place? {
        guard let group = setting(group), let keychain = setting(keychain), let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return Place(folder: folder.appending(path: "Shared", directoryHint: .isDirectory), key: .keychain(group: keychain, service: service))
    }

    private static func setting(_ name: String) -> String? {
        (Bundle.main.object(forInfoDictionaryKey: name) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// Links into the app, from its widgets and notifications.
nonisolated enum AppLink {
    static func event(_ occurrence: String) -> URL? { url("event", occurrence) }
    static func day(_ day: String) -> URL? { url("day", day) }
    static let new = url("new", "")

    private static func url(_ host: String, _ id: String) -> URL? {
        var parts = URLComponents()
        (parts.scheme, parts.host) = ("localcal", host)
        if !id.isEmpty { parts.queryItems = [URLQueryItem(name: "id", value: id)] }
        return parts.url
    }

    enum Target: Equatable { case event(String), day(String), new }

    static func read(_ url: URL) -> Target? {
        guard url.scheme == "localcal", let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let id = parts.queryItems?.first { $0.name == "id" }?.value
        return switch parts.host {
        case "event": id.map(Target.event)
        case "day": id.map(Target.day)
        case "new": .new
        default: nil
        }
    }
}
