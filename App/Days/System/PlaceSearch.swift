import CalendarCore
import MapKit

/// Finds places while the person types one. What they type goes to Apple, but
/// nothing else about the event (docs/DATA.md).
@Observable
final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var found: [MKLocalSearchCompletion] = []
    /// Such as without a connection.
    private(set) var hasFailed = false
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    /// - Parameter spot: where the person was going before, whose surroundings come first.
    func find(_ text: String, near spot: Spot?) {
        if let spot { completer.region = MKCoordinateRegion(center: spot.coordinate, latitudinalMeters: 100_000, longitudinalMeters: 100_000) }
        guard let text = text.filled else {
            completer.cancel()
            (found, hasFailed) = ([], false)
            return
        }
        if completer.queryFragment != text { completer.queryFragment = text }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) { (found, hasFailed) = (completer.results, false) }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) { (found, hasFailed) = ([], true) }

    /// Where one of them is. `nil` when Apple doesn't say.
    static func spot(of place: MKLocalSearchCompletion) async -> Spot? {
        let request = MKLocalSearch.Request(completion: place)
        guard let place = try? await MKLocalSearch(request: request).start().mapItems.first?.location.coordinate else { return nil }
        return Spot(latitude: place.latitude, longitude: place.longitude)
    }
}

extension Spot { var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) } }
