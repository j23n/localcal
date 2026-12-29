import SwiftUI
import SyncKitUI

extension View {
    /// Gives SyncKit's screens the app's colors.
    func syncColors(card: Color, page: Color, textOnTint: Color) -> some View { environment(\.syncCardColor, card).environment(\.syncPageColor, page).environment(\.syncTextOnTint, textOnTint) }
}
