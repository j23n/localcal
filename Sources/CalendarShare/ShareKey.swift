import Crypto
import Foundation
#if canImport(Security)
import Security
#endif

/// Where the key of a ``SealedFile`` is.
public enum ShareKey: Sendable {
    /// In the Keychain, in an access group that only the apps and extensions
    /// that share the file are in.
    case keychain(group: String, service: String)
    /// In a readable file. Only for a build without a team, which has no access
    /// groups.
    case file(URL)

    public struct Failure: Error, CustomStringConvertible {
        public let status: Int32
        public var description: String { "Keychain: \(status)" }
    }

    /// `nil` before it was made.
    public func read() throws -> Data? {
        switch self {
        case let .file(url): return FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
        case let .keychain(group, service):
            #if canImport(Security)
            var query = Self.item(group, service)
            query[kSecReturnData] = true
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
            return data
            #else
            throw Failure(status: 0)
            #endif
        }
    }

    /// The key, or a new one the first time. Only the app that writes the file
    /// calls it.
    public func readOrMake() throws -> Data {
        if let key = try read() { return key }
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        switch self {
        case let .file(url):
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try key.write(to: url, options: .atomic)
        case let .keychain(group, service):
            #if canImport(Security)
            var new = Self.item(group, service)
            new[kSecValueData] = key
            new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let status = SecItemAdd(new as CFDictionary, nil)
            guard status == errSecSuccess else { throw Failure(status: status) }
            #else
            throw Failure(status: 0)
            #endif
        }
        return key
    }

    #if canImport(Security)
    private static func item(_ group: String, _ service: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "key", kSecAttrAccessGroup: group, kSecUseDataProtectionKeychain: true]
    }
    #endif
}
