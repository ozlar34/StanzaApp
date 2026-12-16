import SwiftUI

/// Every colour of the panel and the card, in light and dark.
struct Theme {
    let background, text, secondary: Color
    let selected, quietFill, separator: Color
    let sitting, standing: Color
    let action, actionText: Color
    let border: Color

    static func of(_ scheme: ColorScheme) -> Theme { scheme == .dark ? dark : light }

    static let light = Theme(
        background: Color(hex: 0xFFF9F2), text: Color(hex: 0x232338), secondary: Color(hex: 0x605A69),
        selected: Color(hex: 0xECE9FA), quietFill: Color(hex: 0xF0EAE5), separator: Color(hex: 0xDED7D1),
        sitting: Color(hex: 0x4745A6), standing: Color(hex: 0x8E390D),
        action: Color(hex: 0x983D13), actionText: .white,
        border: .black.opacity(0.10))

    static let dark = Theme(
        background: Color(hex: 0x151627), text: Color(hex: 0xFFF6E8), secondary: Color(hex: 0xC1BDCF),
        selected: Color(hex: 0x323451), quietFill: Color(hex: 0x292A3E), separator: Color(hex: 0x3B3C50),
        sitting: Color(hex: 0xABB6FF), standing: Color(hex: 0xFFB36B),
        action: Color(hex: 0xFFB36B), actionText: Color(hex: 0x261608),
        border: .white.opacity(0.14))

    func accent(_ posture: Posture) -> Color { posture == .sitting ? sitting : standing }
}

/// The card's landscape: sunset until the break is over, then twilight.
struct Scenery {
    let sky, horizon, sunTop, sunBottom: Color
    let far, middle, near, foreground: Color
    let trailTop, trailBottom: Color

    static func of(_ scheme: ColorScheme, twilight: Bool) -> Scenery {
        switch (scheme == .dark, twilight) {
        case (false, false): return Scenery(
            sky: Color(hex: 0xF9D7C2), horizon: Color(hex: 0xFFAA65),
            sunTop: Color(hex: 0xFFF3BA), sunBottom: Color(hex: 0xFFC46B),
            far: Color(hex: 0xDE8766), middle: Color(hex: 0xA85C61), near: Color(hex: 0x583D58),
            foreground: Color(hex: 0x352D48), trailTop: Color(hex: 0xFFD086), trailBottom: Color(hex: 0xF79A4B))
        case (true, false): return Scenery(
            sky: Color(hex: 0x382436), horizon: Color(hex: 0xA54B35),
            sunTop: Color(hex: 0xFFE5A3), sunBottom: Color(hex: 0xFF9933),
            far: Color(hex: 0xC35D3F), middle: Color(hex: 0x783843), near: Color(hex: 0x49283D),
            foreground: Color(hex: 0x151627), trailTop: Color(hex: 0xFFD67D), trailBottom: Color(hex: 0xFFAC55))
        case (false, true): return Scenery(
            sky: Color(hex: 0xDBE3FA), horizon: Color(hex: 0xB8B9EB),
            sunTop: .white, sunBottom: Color(hex: 0xEEF1FF),
            far: Color(hex: 0x9294C6), middle: Color(hex: 0x66689C), near: Color(hex: 0x4A4C7E),
            foreground: Color(hex: 0x352D48), trailTop: .white, trailBottom: Color(hex: 0xABB6FF))
        case (true, true): return Scenery(
            sky: Color(hex: 0x24294F), horizon: Color(hex: 0x686FBC),
            sunTop: .white, sunBottom: Color(hex: 0xD1E0FF),
            far: Color(hex: 0x4A529C), middle: Color(hex: 0x343A74), near: Color(hex: 0x1F2350),
            foreground: Color(hex: 0x151627), trailTop: .white, trailBottom: Color(hex: 0x668CFF))
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
