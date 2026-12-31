import CalendarCore
import SwiftUI

extension Color {
    /// The system may ask for either version from any thread.
    nonisolated init(light: UInt32, dark: UInt32, lightOpacity: Double = 1, darkOpacity: Double = 1) {
        @Sendable func parts(_ hex: UInt32) -> (Double, Double, Double) { (Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255) }
        #if os(macOS)
        self.init(nsColor: NSColor(name: nil) { @Sendable appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, (r, g, b) = parts(isDark ? dark : light)
            return NSColor(srgbRed: r, green: g, blue: b, alpha: isDark ? darkOpacity : lightOpacity)
        })
        #else
        self.init(uiColor: UIColor { @Sendable traits in
            let isDark = traits.userInterfaceStyle == .dark, (r, g, b) = parts(isDark ? dark : light)
            return UIColor(red: r, green: g, blue: b, alpha: isDark ? darkOpacity : lightOpacity)
        })
        #endif
    }
}

/// One color in three strengths, as in People. The ink is readable on the other
/// two.
nonisolated struct Hue: Sendable {
    /// Fills cards.
    let tint: Color
    /// Fills small things, such as avatars.
    let mid: Color
    /// Text and icons.
    let ink: Color

    static let orange = Hue(tint: Color(light: 0xFFE9DC, dark: 0x44241B), mid: Color(light: 0xFFCFB3, dark: 0x743414), ink: Color(light: 0x85380F, dark: 0xFFDBC6))
    static let green = Hue(tint: Color(light: 0xDDF4E8, dark: 0x17312E), mid: Color(light: 0xB5E6CF, dark: 0x134F3D), ink: Color(light: 0x0F5A41, dark: 0xC8ECDB))
    static let yellow = Hue(tint: Color(light: 0xFFF1C9, dark: 0x392B15), mid: Color(light: 0xFBDF90, dark: 0x5D4208), ink: Color(light: 0x694A00, dark: 0xFCE7AC))
    static let blue = Hue(tint: Color(light: 0xE0EBFF, dark: 0x1F2B4A), mid: Color(light: 0xBFD5FF, dark: 0x234179), ink: Color(light: 0x23498A, dark: 0xCFE0FF))
    static let pink = Hue(tint: Color(light: 0xFFE4EC, dark: 0x471C33), mid: Color(light: 0xFFC5D7, dark: 0x792248), ink: Color(light: 0x8C234E, dark: 0xFFD4E1))
    static let lime = Hue(tint: Color(light: 0xEDF5CF, dark: 0x2D3019), mid: Color(light: 0xD5E699, dark: 0x424D11), ink: Color(light: 0x48570B, dark: 0xE0ECB2))
    static let violet = Hue(tint: Color(light: 0xEBE5FF, dark: 0x2F244E), mid: Color(light: 0xD4C8FF, dark: 0x463484), ink: Color(light: 0x4D3897, dark: 0xDFD6FF))
    static let sky = Hue(tint: Color(light: 0xDBF1F8, dark: 0x182F3D), mid: Color(light: 0xB1E0EF, dark: 0x144A5D), ink: Color(light: 0x115468, dark: 0xC4E8F3))
    static let plum = Hue(tint: Color(light: 0xECE6F6, dark: 0x372E4A), mid: Color(light: 0xD9CCEF, dark: 0x55447A), ink: Color(light: 0x5F4A8C, dark: 0xDCCFF8))

    /// People and calendars pick from these by number, so their order stays.
    static let people: [Hue] = [.orange, .green, .yellow, .blue, .pink, .lime, .violet, .sky]
    static let names = ["Orange", "Green", "Yellow", "Blue", "Pink", "Lime", "Violet", "Sky"]

    /// Plum for an event without a color of its own.
    static func number(_ number: Int?) -> Hue { number.flatMap { people.indices.contains($0) ? people[$0] : nil } ?? .plum }
}

/// The app itself is white, lavender and plum. Other colors come from
/// calendars and people.
nonisolated enum Theme {
    static let ink = Color(light: 0x322B3D, dark: 0xF1EDF6)
    static let muted = Color(light: 0x6B6478, dark: 0xAEA6BB)
    static let page = Color(light: 0xF6F4F9, dark: 0x17141C)
    static let card = Color(light: 0xFFFFFF, dark: 0x241F2C)
    /// A box inside a card.
    static let quiet = Color(light: 0xF4F1F8, dark: 0x2F2939)
    static let accent = Color(light: 0x5F4A8C, dark: 0xCDBDF2)
    static let danger = Color(light: 0xB5382F, dark: 0xFF9D90)
    /// Text on the accent, a hue's ink or the danger color.
    static let onInk = Color(light: 0xFFFFFF, dark: 0x241F2C)
    /// Buttons on a tinted card.
    static let raised = Color(light: 0xFFFFFF, dark: 0xFFFFFF, darkOpacity: 0.12)
    static let line = Color(light: 0xE9E4F0, dark: 0x3A3345)
    static let shadow = Color(light: 0x3E2C60, dark: 0x000000, lightOpacity: 0.07, darkOpacity: 0)
}
