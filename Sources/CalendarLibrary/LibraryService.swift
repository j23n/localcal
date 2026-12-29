import Foundation
import SyncKit
import SyncKitUI

/// Where a device's encrypted data goes.
public enum SyncPlace: Sendable {
    /// iCloud, a folder or an account, as the person chose. `cloud` is `nil` in a
    /// build that may not use iCloud.
    case chosen(SyncPlaceStore, cloud: CloudKitObjectStore?)
    /// Another store, for tests and for trying sync on one Mac.
    case other(any ObjectStore)

    var objects: any ObjectStore { switch self { case let .chosen(places, _): places; case let .other(objects): objects } }
    public var cloud: CloudKitObjectStore? { if case let .chosen(_, cloud) = self { cloud } else { nil } }
    var places: SyncPlaceStore? { if case let .chosen(places, _) = self { places } else { nil } }

    /// The app's own folder in the one that the person picks. Every device looks
    /// for this name, so it never changes.
    static let folderName = "Localcal Sync"

    #if canImport(Darwin)
    /// - Parameters:
    ///   - folder: keeps the list of an account's files, apart from SyncKit's folder.
    ///   - defaults: keeps which place it is.
    public static func make(cloud: CloudKitObjectStore?, folder: URL, secrets: any SecretStore, deviceName: String, defaults: UserDefaults) -> SyncPlace {
        // Google and Microsoft give each app an ID. Without it, a service isn't offered.
        let services = SyncServices(googleClientID: nil, microsoftClientID: nil, microsoftRedirect: nil, folder: folder, secrets: secrets, deviceName: "Localcal (\(deviceName))")
        return .chosen(SyncPlaceStore(cloud: cloud, folderName: folderName, reach: PickedFolderReach(), services: services, defaults: defaults), cloud: cloud)
    }
    #endif
}

/// Connects SyncKit's screens to the library.
struct LibraryService: SyncService {
    let library: CalendarLibrary

    var engine: SyncEngine { library.engine }
    var cloud: CloudKitObjectStore? { library.place.cloud }
    var places: SyncPlaceStore? { library.place.places }

    func contents() async -> SyncContents? {
        guard await !library.isEmpty else { return nil }
        let counts = await library.counts
        return SyncContents("\(counts.events.formatted()) event\(counts.events == 1 ? "" : "s")")
    }

    func title(of id: EntityID) async -> String? { await library.title(of: id) }
    func apply(_ report: SyncReport) async throws { try await library.refresh(report.changed) }
    func reload() async throws { try await library.load() }
}

extension SyncAppInfo {
    public static let localcal = SyncAppInfo(name: "Localcal", tagline: "Your calendar, and the people in it, on your own devices", content: "events", isPlural: true)
}

extension SyncModel {
    /// Runs sync, and has what the shared screens show.
    public convenience init(_ library: CalendarLibrary, defaults: UserDefaults, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.init(app: .localcal, service: LibraryService(library: library), defaults: defaults, clock: clock)
    }
}
