import SwiftUI

/// Words and buttons on glass, light or dark. Colour is only used for the clock
/// and the one main button: warm at the desk, cool on a break.
struct Theme {
    let dark: Bool
    let ink: Color
    /// Secondary words.
    let muted: Color
    /// A quiet button, and the edge of a choice in the settings.
    let quiet, line: Color
    /// The empty part of the ring.
    let track: Color
    /// Laid over the blur, so words stay readable on every wallpaper.
    let wash: Color
    /// What the glass becomes with Reduce Transparency.
    let ground: Color

    static func of(_ scheme: ColorScheme) -> Theme { scheme == .dark ? night : day }

    private static let day = make(dark: false, ink: Color(hex: 0x1C1C24), ground: Color(hex: 0xF3F3F5),
                                  wash: .white.opacity(0.30), quiet: 0.07, line: 0.18)
    private static let night = make(dark: true, ink: .white, ground: Color(hex: 0x1E1E24),
                                    wash: Color(red: 0.07, green: 0.07, blue: 0.10).opacity(0.38), quiet: 0.13, line: 0.20)

    private static func make(dark: Bool, ink: Color, ground: Color, wash: Color, quiet: Double, line: Double) -> Theme {
        Theme(dark: dark, ink: ink, muted: ink.opacity(dark ? 0.70 : 0.66), quiet: ink.opacity(quiet),
              line: ink.opacity(line), track: ink.opacity(0.10), wash: wash, ground: ground)
    }

    static let warmColors = [Color(hex: 0xFF8F54), Color(hex: 0xED3D2B)]
    static let coolColors = [Color(hex: 0x9EE6FF), Color(hex: 0x5C9EFF)]
    /// White words on these reach 4.5:1. Used with Increase Contrast.
    static let strongColors = [Color(hex: 0xC2410C), Color(hex: 0xB3261E)]
    static let warm = LinearGradient(colors: warmColors, startPoint: .topLeading, endPoint: .bottomTrailing)
    /// The ring. The break is deeper on light glass, where the pale end would vanish.
    /// `strong` is for Increase Contrast: on light glass both ends then reach 3:1.
    func ring(onBreak: Bool, strong: Bool) -> LinearGradient {
        let colors = ringColors(onBreak: onBreak, strong: strong)
        return LinearGradient(colors: colors, startPoint: onBreak ? .top : .topLeading, endPoint: onBreak ? .bottom : .bottomTrailing)
    }

    func ringColors(onBreak: Bool, strong: Bool) -> [Color] {
        if dark { return onBreak ? Self.coolColors : Self.warmColors }
        if onBreak { return strong ? [Color(hex: 0x2F7BF0), Color(hex: 0x1F5FD0)] : [Color(hex: 0x58C0F0), Color(hex: 0x2F7BF0)] }
        return strong ? Self.strongColors : Self.warmColors
    }

    static let strong = LinearGradient(colors: strongColors, startPoint: .topLeading, endPoint: .bottomTrailing)

    // The cards: the words above, a tray with the buttons below.
    var tray: Color { dark ? .black.opacity(0.18) : ink.opacity(0.035) }
    /// A button in the tray, and its edge.
    var key: Color { .white.opacity(dark ? 0.08 : 0.72) }
    var keyEdge: Color { ink.opacity(dark ? 0.11 : 0.09) }
    var rule: Color { ink.opacity(0.08) }
    /// "Keep holding…"
    var holding: Color { Color(hex: dark ? 0xFF8C6B : 0xCF4326) }
    /// The figure that says sit or stand.
    var figure: Color { Color(hex: dark ? 0x89C4FA : 0x2468CC) }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// One light edge, brighter at the top.
private func edge(_ top: Double, _ bottom: Double) -> LinearGradient {
    LinearGradient(colors: [.white.opacity(top), .white.opacity(bottom)], startPoint: .top, endPoint: .bottom)
}

/// The surface of the panel and the cards: a blur of what is behind the window,
/// a wash, the system glass, one light edge and a soft shadow.
struct Glass: ViewModifier {
    /// Room a window needs around the surface for its shadow.
    static let shadowRoom: CGFloat = 46
    var radius: CGFloat = 28
    /// A card is nearly solid, so its words are readable over any window.
    var solid = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let theme = Theme.of(scheme)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                if opaque {
                    shape.fill(theme.ground)
                } else {
                    shape.fill(.ultraThickMaterial).overlay(shape.fill(solid ? theme.ground.opacity(0.82) : theme.wash))
                }
            }
            .modifier(SystemGlass(shape: shape))
            .overlay(shape.strokeBorder(contrast == .increased ? AnyShapeStyle(theme.ink.opacity(0.6))
                                        : AnyShapeStyle(theme.dark ? edge(0.34, 0.08) : edge(0.9, 0.35)), lineWidth: 0.8)
                .allowsHitTesting(false))
            .shadow(color: .black.opacity(0.28), radius: 20, y: 11)
    }
}

/// macOS 26 and later. Before that the blur and the edge carry the look.
private struct SystemGlass: ViewModifier {
    let shape: RoundedRectangle

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *), !TestCopy.plainLook {
            content.glassEffect(.clear, in: shape)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// The background of the break screen: a dark sky with a soft light low down. It has
/// its own colours, so a wallpaper can never turn them grey. The light can rise once, then it stands still.
struct Dusk: View {
    /// Cool for a break, warm for a long one, a little lighter when it is over.
    enum Tone { case rest, long, over }
    var tone = Tone.rest
    /// The light comes up from below when the sky appears.
    var entrance = false
    @State private var waiting = true
    private var risen: Bool { !entrance || !waiting }

    /// The line that shows the time left.
    var accent: Color { Color(hex: tone == .rest ? 0x76B8F6 : tone == .long ? 0xF08A5D : 0x9AD5F5) }

    var body: some View {
        GeometryReader { box in
            ZStack {
                LinearGradient(stops: zip(sky, [0, 0.53, 1]).map { .init(color: Color(hex: $0), location: $1) },
                               startPoint: .top, endPoint: .bottom)
                ForEach(lights.indices, id: \.self) { index in
                    let light = lights[index]
                    EllipticalGradient(colors: [Color(hex: light.colour).opacity(light.strength), .clear],
                                       startRadiusFraction: 0, endRadiusFraction: 0.36)
                        .frame(width: 2 * light.width * box.size.width, height: 2 * light.height * box.size.height)
                        .position(x: light.x * box.size.width, y: light.y * box.size.height)
                }
                .opacity(risen ? 1 : 0).offset(y: risen ? 0 : box.size.height * 0.3)
                .animation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 1.8), value: risen)
                // The horizon.
                LinearGradient(colors: [.clear, .white.opacity(0.12), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: box.size.width * 0.76, height: 1).position(x: box.size.width / 2, y: box.size.height - 0.5)
            }
        }
        .clipped()
        .onAppear { waiting = false }
        .accessibilityHidden(true)
    }

    var sky: [UInt32] {
        switch tone {
        case .rest: return [0x090C12, 0x0E1521, 0x152234]
        case .long: return [0x0E0B0A, 0x19120F, 0x271A14]
        case .over: return [0x0B111A, 0x132030, 0x1F3449]
        }
    }

    /// Each light: its colour, how strong it is, its half size and its centre, as parts of the screen.
    var lights: [(colour: UInt32, strength: Double, width: CGFloat, height: CGFloat, x: CGFloat, y: CGFloat)] {
        switch tone {
        case .rest: return [(0x4A86C4, 0.22, 0.70, 0.48, 0.5, 0.86), (0x1C2C48, 0.34, 0.52, 0.40, 0.5, 0.14)]
        case .long: return [(0xE06C3E, 0.22, 0.72, 0.50, 0.5, 0.86), (0x663038, 0.16, 0.46, 0.42, 0.22, 0.20)]
        case .over: return [(0x78BEE8, 0.22, 0.68, 0.52, 0.5, 0.60), (0xF4C698, 0.14, 0.54, 0.28, 0.5, 0.98)]
        }
    }
}
