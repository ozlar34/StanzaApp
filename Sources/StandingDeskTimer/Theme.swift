import SwiftUI

/// Words and buttons on glass, light or dark. Colour is only used for the clock
/// and the one main button: warm at the desk, cool on a break.
struct Theme {
    let dark: Bool
    let ink: Color
    /// Secondary words.
    let muted: Color
    /// A quiet button, and the edge of an outlined one.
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
    static let cool = LinearGradient(colors: coolColors, startPoint: .top, endPoint: .bottom)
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
    /// The time on the break screen.
    static let glowText = LinearGradient(colors: [Color(hex: 0xFFCCA8), Color(hex: 0xFF9E8F)], startPoint: .top, endPoint: .bottom)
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
                    shape.fill(.ultraThickMaterial).overlay(shape.fill(theme.wash))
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

/// The background of the break screen: Stanza's own colours, so a wallpaper can
/// never turn them grey. It is drawn once and stands still.
struct Glow: View {
    private static let colors: [UInt32] = [
        0x0B0D2E, 0x14124A, 0x24135C, 0x3A1A66,
        0x0C1748, 0x141E6E, 0x3A2190, 0x7A2C86,
        0x0A2A66, 0x123A96, 0x2A2F8E, 0xB4456F,
        0x07183F, 0x0E2B66, 0x37246B, 0xE0705A
    ]
    private static let points: [SIMD2<Float>] = [
        [0, 0], [0.35, 0], [0.7, 0], [1, 0],
        [0, 0.30], [0.28, 0.38], [0.72, 0.26], [1, 0.34],
        [0, 0.68], [0.36, 0.72], [0.66, 0.62], [1, 0.70],
        [0, 1], [0.3, 1], [0.68, 1], [1, 1]
    ]
    /// The centre is a little darker behind the words.
    let shade: CGFloat

    var body: some View {
        Group {
            #if compiler(>=6.0)
            if #available(macOS 15, *), !TestCopy.plainLook {
                MeshGradient(width: 4, height: 4, points: Self.points, colors: Self.colors.map(Color.init(hex:)), smoothsColors: true)
            } else {
                picture
            }
            #else
            picture
            #endif
        }
        .overlay(RadialGradient(colors: [.black.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: shade))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var picture: some View {
        if let still = Self.still {
            Image(decorative: still, scale: 1).resizable().interpolation(.high)
        } else {
            Color(hex: 0x141E6E)
        }
    }

    /// The same gradient as a small picture for macOS 13 and 14. Nearby points
    /// share their colours, and the blur of scaling up hides the size.
    static let still: CGImage? = {
        let width = 192, height = 108
        let rgb = colors.map { SIMD3<Float>(Float($0 >> 16 & 255), Float($0 >> 8 & 255), Float($0 & 255)) }
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let p = SIMD2<Float>((Float(x) + 0.5) / Float(width), (Float(y) + 0.5) / Float(height))
                var sum = SIMD3<Float>(), weights: Float = 0
                for (i, q) in points.enumerated() {
                    let d = p - q
                    let weight = exp(-(d.x * d.x + d.y * d.y) / 0.035)
                    sum += rgb[i] * weight
                    weights += weight
                }
                let c = sum / max(weights, 1e-6)
                for k in 0..<3 { pixels[(y * width + x) * 4 + k] = UInt8(min(255, max(0, c[k].rounded()))) }
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }()
}
