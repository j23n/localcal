import Foundation

/// Where a place is on the map.
public struct Spot: Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    /// To about a meter. `nil` for something that isn't on the map.
    public init?(latitude: Double, longitude: Double) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        func rounded(_ value: Double) -> Double { (value * 100_000).rounded() / 100_000 }
        (self.latitude, self.longitude) = (rounded(latitude), rounded(longitude))
    }

    /// Reads `52.52,13.405`, or with a semicolon as in a calendar file.
    init?(_ text: some StringProtocol) {
        let parts = text.split(whereSeparator: { ",;".contains($0) }).map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count >= 2, let latitude = parts[0], let longitude = parts[1] else { return nil }
        self.init(latitude: latitude, longitude: longitude)
    }

    /// `52.52,13.405`
    public var description: String { "\(latitude),\(longitude)" }

    // It's saved with the place that it's for. Another device, or an older
    // version of the app, can change the place alone, and then the spot is for
    // something else.

    init?(_ saved: String, for place: String) {
        let parts = saved.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !place.isEmpty, parts[1] == place else { return nil }
        self.init(parts[0])
    }

    func saved(for place: String) -> String? { place.isEmpty ? nil : "\(description) \(place)" }
}
