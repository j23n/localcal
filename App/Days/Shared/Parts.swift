import CalendarCore
import SwiftUI

/// Sizes of type and room. The Mac and the iPad fit more on the screen.
extension Theme {
    static func fit<Value>(_ iPhone: Value, iPad: Value, mac: Value) -> Value {
        switch AppModel.device { case "Mac": mac; case "iPad": iPad; default: iPhone }
    }

    static let text: CGFloat = fit(15, iPad: 15, mac: 13)
    static let small: CGFloat = fit(13, iPad: 13, mac: 12)
    static let sectionTitle: CGFloat = fit(17, iPad: 16, mac: 14)
    static let margin: CGFloat = 16
    static let radius: CGFloat = fit(24, iPad: 18, mac: 14)
    static let innerRadius: CGFloat = fit(16, iPad: 12, mac: 9)
    static let touch: CGFloat = fit(44, iPad: 44, mac: 28)
}

/// Someone's photo from People, or else their initials.
struct Avatar: View {
    private let initials: String
    private let hue: Hue
    private let size: CGFloat
    private let guest: Guest?
    /// Whether it stands for an event, whose color then shows around a photo.
    private let hasRing: Bool
    @Environment(AppModel.self) private var model
    @State private var photo: Image?

    /// - Parameter hue: the event's, where this stands for the event. Otherwise it's the guest's own.
    init(_ guest: Guest, hue: Hue? = nil, size: CGFloat = Theme.fit(40, iPad: 36, mac: 30)) {
        (initials, self.hue, self.size, self.guest, hasRing) = (guest.initials, hue ?? .number(guest.color), size, guest, hue != nil)
    }

    init(initials: String, hue: Hue, size: CGFloat = Theme.fit(40, iPad: 36, mac: 30)) { (self.initials, self.hue, self.size, guest, hasRing) = (initials, hue, size, nil, false) }

    var body: some View {
        let name = guest.flatMap { model.directory.person(for: $0)?.photo }
        Group {
            if let name, let photo = model.people.knownPhoto(name) ?? photo {
                photo.resizable().scaledToFill().frame(width: size, height: size).clipShape(.circle)
                    .overlay { if hasRing { Circle().strokeBorder(hue.ink, lineWidth: max(1.5, size / 20)) } }
            } else { Text(initials).font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(hue.ink).frame(width: size, height: size).background(hue.mid, in: .circle) }
        }
        .accessibilityHidden(true)
        .task(id: name) { photo = if let name { await model.people.photo(name) } else { nil } }
    }
}

/// Rounded buttons, as in People.
struct PillStyle: ButtonStyle {
    enum Weight { case primary, plain, quiet, danger, clear, filled(Hue), raised(Hue) }
    var weight = Weight.primary
    var fills = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let (background, text): (Color, Color) = switch weight {
        case .primary: (Theme.accent, Theme.onInk)
        case .plain: (Theme.card, Theme.ink)
        case .quiet: (Hue.plum.tint, Hue.plum.ink)
        case .danger: (Theme.card, Theme.danger)
        case .clear: (.clear, Theme.accent)
        case let .filled(hue): (hue.ink, Theme.onInk)
        case let .raised(hue): (Theme.raised, hue.ink)
        }
        configuration.label.font(.system(size: Theme.text, weight: .semibold)).lineLimit(1).foregroundStyle(text)
            .padding(.horizontal, 16).frame(maxWidth: fills ? .infinity : nil, minHeight: Theme.touch)
            .background(background, in: .capsule).contentShape(.capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

extension ButtonStyle where Self == PillStyle {
    static func pill(_ weight: PillStyle.Weight = .primary, fills: Bool = false) -> PillStyle { PillStyle(weight: weight, fills: fills) }
}

/// A white rounded box with rows in it.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in ForEach(rows) { $0.frame(maxWidth: .infinity, alignment: .leading) } }
        }
        .padding(.vertical, 6)
        .background { RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.card).shadow(color: Theme.shadow, radius: 12, y: 6) }
    }
}

extension View {
    func colorCard(_ hue: Hue, padding: CGFloat = 18) -> some View {
        foregroundStyle(hue.ink).frame(maxWidth: .infinity, alignment: .leading).padding(padding).background(hue.tint, in: .rect(cornerRadius: Theme.radius))
    }

    /// The title in the bar. A large one would lie on top of the content.
    func inlineTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// The room around a row in a card.
    func row() -> some View { padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: Theme.touch) }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: Theme.sectionTitle, weight: .bold)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4).padding(.top, 22).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
    }
}

struct Footnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: Theme.small)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).padding(.top, 8) }
}

struct TwoLines: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fontWeight(.semibold).foregroundStyle(Theme.ink)
            if let detail { Text(detail).font(.system(size: Theme.small)).foregroundStyle(Theme.muted) }
        }.font(.system(size: Theme.text)).multilineTextAlignment(.leading)
    }
}

/// A label on the left and something on the right.
struct FactRow<Value: View>: View {
    let label: String
    @ViewBuilder let value: Value
    init(_ label: String, @ViewBuilder value: () -> Value) { (self.label, self.value) = (label, value()) }

    var body: some View {
        HStack(spacing: 12) {
            Text(label).foregroundStyle(Theme.muted).fixedSize()
            Spacer(minLength: 0)
            value.foregroundStyle(Theme.ink).multilineTextAlignment(.trailing)
        }.font(.system(size: Theme.text)).row()
    }
}

extension FactRow where Value == Text {
    init(_ label: String, _ value: String) { self.init(label) { Text(value) } }
}

/// A choice from a menu. Outside a form, iOS leaves out a picker's own label.
struct PickerRow<Value: Hashable, Options: View>: View {
    let label: String
    @Binding var selection: Value
    @ViewBuilder let options: Options
    init(_ label: String, selection: Binding<Value>, @ViewBuilder options: () -> Options) { (self.label, _selection, self.options) = (label, selection, options()) }

    var body: some View {
        HStack(spacing: 12) {
            Text(label).accessibilityHidden(true)
            Spacer(minLength: 0)
            Picker(label, selection: $selection) { options }.labelsHidden().fixedSize()
                #if os(iOS)
                // The menu has room of its own beside its text.
                .padding(.trailing, -12)
                #endif
        }.font(.system(size: Theme.text)).row()
    }
}

/// A row that leads somewhere.
struct LinkRow: View {
    let title: String
    var detail: String?
    var value = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                TwoLines(title: title, detail: detail)
                Spacer(minLength: 0)
                Text(value).foregroundStyle(Theme.muted).lineLimit(1)
                Chevron()
            }.font(.system(size: Theme.text)).row().contentShape(.rect)
        }.buttonStyle(.plain)
    }
}

struct Chevron: View {
    var body: some View { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true) }
}

/// A page on a sheet: a title, a way out, and content that scrolls.
struct SheetPage<Content: View, Bottom: View>: View {
    let title: String
    var close = "Close"
    var action: (name: String, run: () -> Void)?
    @ViewBuilder var content: Content
    @ViewBuilder var bottom: Bottom
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }.frame(maxWidth: 640).padding(.horizontal, Theme.margin).padding(.bottom, 24).frame(maxWidth: .infinity)
            }
            .background(Theme.page)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // Without a button there is no bar. A frame around nothing would fill the page.
                Group(subviews: bottom) { parts in
                    if !parts.isEmpty { VStack(spacing: 8) { parts }.frame(maxWidth: 640).padding(.horizontal, Theme.margin).padding(.vertical, 10).frame(maxWidth: .infinity).background(Theme.page) }
                }
            }
            .navigationTitle(title).inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(close) { dismiss() } }
                if let action { ToolbarItem(placement: .primaryAction) { Button(action.name, action: action.run) } }
            }
        }
        .tint(Theme.accent).fontDesign(.rounded)
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 520, minHeight: 520, idealHeight: 660)
        #endif
    }
}

extension SheetPage where Bottom == EmptyView {
    init(title: String, close: String = "Close", action: (name: String, run: () -> Void)? = nil, @ViewBuilder content: () -> Content) { self.init(title: title, close: close, action: action, content: content, bottom: { EmptyView() }) }
}

/// Buttons that go to the next line when there's no room.
struct Wrapping: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = place(subviews, in: proposal.width ?? .infinity)
        return CGSize(width: places.map(\.maxX).max() ?? 0, height: places.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, place(subviews, in: bounds.width)) { view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size)) }
    }

    private func place(_ views: Subviews, in width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        return views.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { (x, y, height) = (0, y + height + spacing, 0) }
            defer { x += size.width + spacing; height = max(height, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}
