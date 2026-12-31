import SwiftUI

/// The colours of one surface. The values come from Eave, so both apps look alike:
/// white and grey while you work, violet only when it is time to move.
struct Theme {
    let ground: [Color]
    let line, ink, muted: Color
    /// A quiet button and its words. On the violet card it has no ground.
    let quiet, quietText: Color
    /// The one filled button.
    let main, mainText: Color
    let track, ring, accent: Color
    var glow: Color?

    static func of(_ scheme: ColorScheme, glow: Bool = false) -> Theme {
        switch (scheme == .dark, glow) {
        case (false, false): return light
        case (true, false): return dark
        case (false, true): return glowLight
        case (true, true): return glowDark
        }
    }

    var fill: LinearGradient { LinearGradient(colors: ground, startPoint: .topLeading, endPoint: .bottomTrailing) }

    private static let light = Theme(
        ground: [.white], line: Color(hex: 0xE4E4EA), ink: Color(hex: 0x1B1B1F), muted: Color(hex: 0x63636B),
        quiet: Color(hex: 0xF0F0F3), quietText: Color(hex: 0x1B1B1F),
        main: Color(hex: 0x2A66D6), mainText: .white,
        track: Color(hex: 0xE4E4EA), ring: Color(hex: 0x8E8E99), accent: Color(hex: 0x5B26C9))

    private static let dark = Theme(
        ground: [Color(hex: 0x242429)], line: Color(hex: 0x3A3A42), ink: Color(hex: 0xF2F2F5), muted: Color(hex: 0xA3A3AD),
        quiet: Color(hex: 0x34343B), quietText: Color(hex: 0xF2F2F5),
        main: Color(hex: 0x3A70DC), mainText: .white,
        track: Color(hex: 0x3A3A43), ring: Color(hex: 0x7C7C88), accent: Color(hex: 0xC4A8FF))

    private static let glowLight = Theme(
        ground: [.white, Color(hex: 0xFAF6FF), Color(hex: 0xF3EAFF)],
        line: Color(hex: 0xB79AF3), ink: Color(hex: 0x1A0C30), muted: Color(hex: 0x441B96),
        quiet: .clear, quietText: Color(hex: 0x441B96),
        main: Color(hex: 0x5B26C9), mainText: .white,
        track: Color(hex: 0xE3D6FA), ring: Color(hex: 0x6442A6), accent: Color(hex: 0x5B26C9), glow: Color(hex: 0x7C3AED))

    private static let glowDark = Theme(
        ground: [Color(hex: 0x211A2E), Color(hex: 0x1A1426), Color(hex: 0x14101D)],
        line: Color(hex: 0x6B4CA8), ink: Color(hex: 0xF7F3FF), muted: Color(hex: 0xD6C2FF),
        quiet: .clear, quietText: Color(hex: 0xD6C2FF),
        main: Color(hex: 0xC4A8FF), mainText: Color(hex: 0x1A0838),
        track: Color(hex: 0x3A2E52), ring: Color(hex: 0xB99EF5), accent: Color(hex: 0xC4A8FF), glow: Color(hex: 0x9258FF))
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
