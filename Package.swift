// swift-tools-version: 6.2
import PackageDescription

// Automerge ships a prebuilt library for Apple platforms only. On Linux, where
// the tests can also run, Scripts/setup-linux.sh builds the same one from source.
#if os(Linux)
let automergeLinker: [LinkerSetting] = [.unsafeFlags(["-L\(Context.packageDirectory)/.deps", "-luniffi_automerge"])]
#else
let automergeLinker: [LinkerSetting] = []
#endif

let package = Package(
    name: "Days",
    defaultLocalization: "en",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "CalendarCore", targets: ["CalendarCore"]),
        .library(name: "CalendarShare", targets: ["CalendarShare"]),
        .library(name: "CalendarLibrary", targets: ["CalendarLibrary"]),
    ],
    dependencies: [
        // The first commit with `bookmark()`, and the one LocalGallery has.
        .package(url: "https://github.com/j23n/synckit.git", revision: "5ba607fa3802dff9ecbcf669b3632bd5b194519d"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "5.4.0"),
        .package(url: "https://github.com/automerge/automerge-swift.git", exact: "0.7.2"),
    ],
    targets: [
        // What an event is, when it happens, files and typed text. Foundation only.
        .target(name: "CalendarCore"),
        // What the app leaves for its widgets, and what it and People leave for each other.
        .target(name: "CalendarShare", dependencies: ["CalendarCore", .product(name: "Crypto", package: "swift-crypto")]),
        // The only module that reads and edits SyncKit's documents.
        .target(
            name: "CalendarLibrary",
            dependencies: [
                "CalendarCore",
                .product(name: "SyncKit", package: "synckit"),
                .product(name: "SyncKitUI", package: "synckit"),
                .product(name: "Automerge", package: "automerge-swift"),
                .product(name: "Crypto", package: "swift-crypto"),
            ],
            linkerSettings: automergeLinker
        ),
        .testTarget(name: "CalendarCoreTests", dependencies: ["CalendarCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "CalendarShareTests", dependencies: ["CalendarShare", "CalendarCore", .product(name: "Crypto", package: "swift-crypto")]),
        .testTarget(name: "CalendarLibraryTests", dependencies: ["CalendarLibrary", "CalendarCore", .product(name: "SyncKit", package: "synckit")]),
    ]
)
