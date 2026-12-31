import SwiftUI

/// A kitchen timer. Full is 25 minutes at the desk or the whole break, one mark
/// is a 25th part. It is drawn again only when the second changes and never animates.
struct Dial: View {
    let seconds: Int
    var total = TimerEngine.deskDuration
    let onBreak: Bool
    let theme: Theme
    var size: CGFloat = 160
    var paused = false
    /// A ring leaves room for the time inside.
    var ring = true

    private var done: Bool { onBreak && seconds <= 0 }
    private var fraction: Double { done ? 1 : min(1, max(0, Double(seconds) / Double(max(1, total)))) }

    var body: some View {
        Canvas { context, canvas in
            let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
            let radius = canvas.width / 2
            func point(_ part: Double, _ distance: CGFloat) -> CGPoint {
                let angle = part * 2 * .pi
                return CGPoint(x: center.x + distance * sin(angle), y: center.y - distance * cos(angle))
            }
            func disc(_ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
            }
            for mark in 0..<25 {
                let long = mark % 5 == 0
                var line = Path()
                line.move(to: point(Double(mark) / 25, radius - 1))
                line.addLine(to: point(Double(mark) / 25, radius - (long ? 8 : 5)))
                context.stroke(line, with: .color(theme.tick), style: StrokeStyle(lineWidth: long ? 2 : 1.2, lineCap: .round))
            }
            let plate = radius * (ring ? 0.86 : 0.8)
            context.fill(disc(plate), with: .color(theme.face))
            let color = paused ? theme.tick : onBreak ? theme.accent : theme.slice
            if fraction >= 1 {
                context.fill(disc(plate), with: .color(color))
            } else if fraction > 0 {
                var slice = Path()
                slice.move(to: center)
                slice.addArc(center: center, radius: plate, startAngle: .degrees(-90),
                             endAngle: .degrees(-90 + 360 * fraction), clockwise: false)
                slice.closeSubpath()
                context.fill(slice, with: .color(color))
            }
            if ring { context.fill(disc(plate * 0.82), with: .color(theme.ground)) }
            if done {
                var check = Path()
                check.move(to: CGPoint(x: center.x - plate * 0.27, y: center.y + plate * 0.03))
                check.addLine(to: CGPoint(x: center.x - plate * 0.07, y: center.y + plate * 0.22))
                check.addLine(to: CGPoint(x: center.x + plate * 0.29, y: center.y - plate * 0.2))
                context.stroke(check, with: .color(ring ? theme.accent : .white),
                               style: StrokeStyle(lineWidth: plate * 0.11, lineCap: .round, lineJoin: .round))
            } else {
                var hand = Path()
                hand.move(to: ring ? point(fraction, plate * 0.8) : center)
                hand.addLine(to: point(fraction, plate + 3))
                context.stroke(hand, with: .color(theme.ink), style: StrokeStyle(lineWidth: ring ? 4 : 3, lineCap: .round))
                if !ring { context.fill(disc(plate * 0.13), with: .color(theme.ink)) }
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The dial with the time inside. After zero it counts the time that is over.
struct RingClock: View {
    let seconds: Int
    var total = TimerEngine.deskDuration
    let onBreak: Bool
    let theme: Theme
    var size: CGFloat = 160
    var paused = false

    private var late: Bool { !onBreak && seconds <= -60 }

    var body: some View {
        Dial(seconds: seconds, total: total, onBreak: onBreak, theme: theme, size: size, paused: paused)
            .overlay {
                if !(onBreak && seconds <= 0) {
                    VStack(spacing: -1) {
                        Text(late || seconds > 0 ? TimerEngine.clock(seconds) : "00:00")
                            .font(.system(size: size * 0.205, weight: .semibold)).monospacedDigit().tracking(-0.6)
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(paused ? theme.muted : theme.ink)
                        if late { Text("over").font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.muted) }
                    }
                    .frame(width: size * 0.66)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(TimerEngine.spokenTime(seconds) + (paused ? " remaining" : ""))
                }
            }
    }
}

/// Every button in the panel and on the card.
struct CalmButton: ButtonStyle {
    enum Kind { case main, quiet, plain, outline }
    let theme: Theme
    var kind = Kind.quiet
    /// Shares the row equally with its neighbours.
    var wide = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let words = kind == .main ? (enabled ? theme.mainText : theme.muted) : kind == .plain ? theme.muted : theme.quietText
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(words)
            .padding(.horizontal, wide ? 4 : kind == .plain ? 10 : 13)
            .frame(maxWidth: wide ? .infinity : nil)
            .frame(height: kind == .plain ? 26 : 34)
            .background(shape.fill(kind == .main ? (enabled ? theme.main : theme.quiet) : kind == .quiet ? theme.quiet : .clear))
            .overlay(shape.fill(words.opacity(!enabled ? 0 : configuration.isPressed ? 0.16 : hovered ? 0.08 : 0)))
            .overlay(shape.strokeBorder(contrast == .increased ? words : kind == .outline ? words.opacity(0.38) : .clear))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(enabled || kind == .main ? 1 : 0.4)
            .fixedSize(horizontal: !wide, vertical: true)
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}

/// "Snooze for" or "Break for" with a choice of minutes. The small dials say
/// minutes without the word: each shows its part of 25.
struct MinuteRow: View {
    let title: String
    let minutes: [Int]
    var selected: Int?
    let theme: Theme
    var allowed: (Int) -> Bool = { _ in true }
    let action: (Int) -> Void

    var body: some View {
        VStack(spacing: 5) {
            Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.muted)
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                ForEach(minutes, id: \.self) { value in
                    let chosen = value == selected
                    Button { action(value) } label: {
                        HStack(spacing: 6) {
                            SmallDial(minutes: value, theme: theme)
                            Text("\(value)").monospacedDigit()
                        }
                    }
                    .buttonStyle(CalmButton(theme: theme, kind: chosen ? .quiet : .outline, wide: true))
                    .disabled(!chosen && !allowed(value))
                    .accessibilityLabel("\(title) \(value) minutes")
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    .help("\(title) \(value) minutes")
                }
            }
        }
    }
}

private struct SmallDial: View {
    let minutes: Int
    let theme: Theme

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = size.width / 2
            context.fill(Path(ellipseIn: CGRect(origin: .zero, size: size)), with: .color(theme.quietText.opacity(0.24)))
            var slice = Path()
            slice.move(to: center)
            slice.addArc(center: center, radius: radius, startAngle: .degrees(-90),
                         endAngle: .degrees(-90 + 360 * Double(minutes) / 25), clockwise: false)
            slice.closeSubpath()
            context.fill(slice, with: .color(theme.quietText))
        }
        .frame(width: 16, height: 16)
    }
}
