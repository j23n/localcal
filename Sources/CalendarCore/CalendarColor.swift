/// The theme's color that is closest to one of another app's calendar, whose
/// own may not be readable behind text.
public enum CalendarColor {
    /// Where each of the theme's eight colors is on the color wheel, in degrees.
    private static let wheel: [Double] = [28, 135, 48, 219, 341, 70, 253, 195]

    /// Its number, or `nil` for a gray.
    public static func nearest(red: Double, green: Double, blue: Double) -> Int? {
        let most = max(red, green, blue), range = most - min(red, green, blue)
        guard most > 0.05, range / most > 0.12 else { return nil }
        let sixth = most == red ? (green - blue) / range : most == green ? 2 + (blue - red) / range : 4 + (red - green) / range
        let angle = (sixth * 60 + 360).truncatingRemainder(dividingBy: 360)
        func distance(_ other: Double) -> Double { let one = abs(angle - other); return min(one, 360 - one) }
        return wheel.indices.min { distance(wheel[$0]) < distance(wheel[$1]) }
    }
}
