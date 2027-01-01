import CalendarCore
import MapKit
import SwiftUI

/// Finds a place on Apple's map, or takes the text as it is.
struct PlacePicker: View {
    let place: String
    let pick: (String, Spot?) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var search = PlaceSearch()
    @State private var query = ""
    @State private var isChoosing = false
    @FocusState private var isTyping: Bool

    var body: some View {
        SheetPage(title: "Place", close: "Cancel") {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                TextField("Name or address", text: $query).textFieldStyle(.plain).autocorrectionDisabled().focused($isTyping).onSubmit { chooseText() }
            }.font(.system(size: Theme.text)).padding(.horizontal, 14).frame(minHeight: 44).background(Theme.card, in: .capsule).padding(.top, 8)
            if let text = query.filled {
                Card { LinkRow(title: "Use “\(text)”", detail: text == place ? nil : "Without a map") { chooseText() } }.padding(.top, 14)
            }
            if !search.found.isEmpty {
                Card {
                    ForEach(search.found, id: \.self) { found in
                        Button { choose(found) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "mappin.and.ellipse").foregroundStyle(Theme.accent).frame(width: 22).accessibilityHidden(true)
                                TwoLines(title: found.title, detail: found.subtitle.filled)
                                Spacer(minLength: 0)
                            }.row().contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }.padding(.top, 14).disabled(isChoosing)
            }
            Footnote(search.hasFailed ? "Couldn’t find places. Are you offline?" : "What you type here goes to Apple Maps. Nothing else about this event does.")
        }
        .onChange(of: query) { search.find(query, near: model.usualSpot) }
        .onAppear { (query, isTyping) = (place, true) }
    }

    private func chooseText() {
        guard !isChoosing, let text = query.filled else { return }
        // The same place stays where it is on the map.
        if text != place { pick(text, nil) }
        dismiss()
    }

    private func choose(_ found: MKLocalSearchCompletion) {
        isChoosing = true
        Task {
            let spot = await PlaceSearch.spot(of: found)
            pick([found.title, found.subtitle].compactMap(\.filled).joined(separator: ", "), spot)
            dismiss()
        }
    }
}

/// A place on the map, below its name. A tap opens it in Apple Maps.
struct PlaceMap: View {
    let place: String
    let spot: Spot
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { if let url { openURL(url) } } label: {
            Map(initialPosition: .region(MKCoordinateRegion(center: spot.coordinate, latitudinalMeters: 800, longitudinalMeters: 800)), interactionModes: []) { Marker(place, coordinate: spot.coordinate).tint(Theme.accent).annotationTitles(.hidden) }
                .allowsHitTesting(false).frame(height: 150).clipShape(.rect(cornerRadius: Theme.innerRadius)).contentShape(.rect)
        }
        .buttonStyle(.plain).id(spot)
        .accessibilityElement(children: .ignore).accessibilityLabel("Map of \(place)").accessibilityHint("Opens Maps").accessibilityAddTraits(.isButton)
    }

    private var url: URL? {
        var parts = URLComponents(string: "https://maps.apple.com/")
        parts?.queryItems = [URLQueryItem(name: "ll", value: spot.description), URLQueryItem(name: "q", value: place)]
        return parts?.url
    }
}
