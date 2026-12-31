import Crypto
import Foundation

/// A file that apps of the same person leave for each other or for a widget,
/// sealed with a key that only those have.
public struct SealedFile: Sendable {
    public let url: URL
    private let key: SymmetricKey

    /// - Parameter key: 32 random bytes, such as from ``ShareKey``.
    public init(_ url: URL, key: Data) { (self.url, self.key) = (url, SymmetricKey(data: key)) }

    /// The name goes into the seal, so one file can't take the place of another.
    private var label: Data { Data(url.lastPathComponent.utf8) }

    public func write(_ value: some Encodable) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        try write(data: encoder.encode(value))
    }

    public func write(data: Data) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let box = try AES.GCM.seal(data, using: key, authenticating: label).combined else { throw CocoaError(.fileWriteUnknown) }
        #if os(iOS)
        // A widget on the lock screen has to read it.
        try box.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try box.write(to: url, options: .atomic)
        #endif
        #if canImport(Darwin)
        // A backup doesn't have the key.
        var values = URLResourceValues(), file = url
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
        #endif
    }

    /// `nil` when there's no file.
    public func read<Value: Decodable>(_ type: Value.Type) throws -> Value? {
        guard let data = try readData() else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }

    /// `nil` when there's no file.
    public func readData() throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: Data(contentsOf: url)), using: key, authenticating: label)
    }

    public func remove() throws { if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) } }
}
