import SwiftUI

/// Every colour of the panel and the card, in light and dark.
struct Theme {
    let background, text, secondary: Color
    let quietFill: Color
    let action, actionText: Color
    let border: Color

    static func of(_ scheme: ColorScheme) -> Theme { scheme == .dark ? dark : light }

    static let light = Theme(
        background: Color(hex: 0xF5F9F4), text: Color(hex: 0x162E24), secondary: Color(hex: 0x405A50),
        quietFill: Color(hex: 0xE2ECE6),
        action: Color(hex: 0x225542), actionText: .white,
        border: .black.opacity(0.10))

    static let dark = Theme(
        background: Color(hex: 0x142C27), text: Color(hex: 0xFFF6E8), secondary: Color(hex: 0xC3D7CC),
        quietFill: Color(hex: 0x29443A),
        action: Color(hex: 0xF8EBBB), actionText: Color(hex: 0x162E24),
        border: .white.opacity(0.14))

}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
