import SwiftUI

/// The colours of one surface: white and grey while you work, a red card when it
/// is time to move. The dial is red for desk time and blue for a break.
struct Theme {
    let ground, line, ink, muted: Color
    /// A quiet button and its words.
    let quiet, quietText: Color
    /// The one filled button.
    let main, mainText: Color
    let track, ring, accent: Color
    /// The plate, the marks and hand, and the slice of desk time on the dial.
    let face, tick, slice: Color

    static func of(_ scheme: ColorScheme, alert: Bool = false) -> Theme {
        if alert { return scheme == .dark ? alertDark : alertLight }
        return scheme == .dark ? dark : light
    }

    private static let light = Theme(
        ground: .white, line: Color(hex: 0xE4E4EA), ink: Color(hex: 0x1B1B1F), muted: Color(hex: 0x63636B),
        quiet: Color(hex: 0xF0F0F3), quietText: Color(hex: 0x1B1B1F),
        main: Color(hex: 0x2A66D6), mainText: .white,
        track: Color(hex: 0xE4E4EA), ring: Color(hex: 0x8E8E99), accent: Color(hex: 0x2A66D6),
        face: Color(hex: 0xEDEDF0), tick: Color(hex: 0xA5A5AE), slice: Color(hex: 0xE5432A))

    private static let dark = Theme(
        ground: Color(hex: 0x242427), line: Color(hex: 0x3A3A40), ink: Color(hex: 0xF2F2F5), muted: Color(hex: 0xA8A8B0),
        quiet: Color(hex: 0x36363B), quietText: Color(hex: 0xF2F2F5),
        main: Color(hex: 0x3A70DC), mainText: .white,
        track: Color(hex: 0x3A3A43), ring: Color(hex: 0x7C7C88), accent: Color(hex: 0x5B8DEF),
        face: Color(hex: 0x37373C), tick: Color(hex: 0x8A8A93), slice: Color(hex: 0xEE4F35))

    private static let alertLight = alert(ground: 0xD43820, quiet: 0xB02B16)
    private static let alertDark = alert(ground: 0xC7331C, quiet: 0xA32713)

    private static func alert(ground: UInt32, quiet: UInt32) -> Theme {
        Theme(ground: Color(hex: ground), line: .white.opacity(0.14), ink: .white, muted: .white,
              quiet: Color(hex: quiet), quietText: .white,
              main: .white, mainText: Color(hex: 0x9E2410),
              track: Color(hex: quiet), ring: .white, accent: .white,
              face: .white.opacity(0.18), tick: .white, slice: .white)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
