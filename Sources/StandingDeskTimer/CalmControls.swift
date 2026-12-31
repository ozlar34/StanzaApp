import SwiftUI

/// A kitchen timer. Full is 25 minutes at the desk or 5 minutes of break, one mark
/// is a 25th part. It is drawn again only when the second changes and never animates.
struct Dial: View {
    let seconds: Int
    let onBreak: Bool
    let theme: Theme
    var size: CGFloat = 112
    var paused = false

    private var done: Bool { onBreak && seconds <= 0 }
    private var fraction: Double {
        done ? 1 : min(1, max(0, Double(seconds) / Double(onBreak ? TimerEngine.awayDuration : TimerEngine.deskDuration)))
    }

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
            let plate = radius * 0.8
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
            if done {
                var check = Path()
                check.move(to: CGPoint(x: center.x - plate * 0.34, y: center.y + plate * 0.03))
                check.addLine(to: CGPoint(x: center.x - plate * 0.09, y: center.y + plate * 0.27))
                check.addLine(to: CGPoint(x: center.x + plate * 0.36, y: center.y - plate * 0.25))
                context.stroke(check, with: .color(.white),
                               style: StrokeStyle(lineWidth: plate * 0.14, lineCap: .round, lineJoin: .round))
            } else {
                var hand = Path()
                hand.move(to: center)
                hand.addLine(to: point(fraction, plate + 2))
                context.stroke(hand, with: .color(theme.ink), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                context.fill(disc(plate * 0.13), with: .color(theme.ink))
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The large clock of the panel and the break card.
struct ClockText: View {
    let seconds: Int
    var size: CGFloat = 44
    var suffix = ""

    var body: some View {
        Text(TimerEngine.clock(seconds))
            .font(.system(size: size, weight: .semibold)).monospacedDigit().tracking(-1)
            .lineLimit(1)
            .accessibilityLabel(TimerEngine.spokenTime(seconds) + suffix)
    }
}

/// Every button in the panel and on the card.
struct CalmButton: ButtonStyle {
    enum Kind { case main, quiet, plain }
    let theme: Theme
    var kind = Kind.quiet
    /// Icon only.
    var square = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = Capsule()
        let words = kind == .main ? theme.mainText : kind == .quiet ? theme.quietText : theme.muted
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(words)
            .padding(.horizontal, square ? 0 : kind == .plain ? 10 : 13)
            .frame(width: square ? 36 : nil, height: 36)
            .background(shape.fill(kind == .main ? theme.main : kind == .quiet ? theme.quiet : .clear))
            .overlay(shape.fill(words.opacity(!enabled ? 0 : configuration.isPressed ? 0.16 : hovered ? 0.08 : 0)))
            .overlay(shape.strokeBorder(contrast == .increased ? words : .clear))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(enabled ? 1 : 0.45)
            .fixedSize()
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}

/// Break, change position and the snooze times, each one click away.
struct ReminderActions<Actions: View>: View {
    let theme: Theme
    var compact = false
    let onSnooze: (Int) -> Void
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: compact ? 5 : 7) {
            actions
            HStack(spacing: 0) {
                ForEach(TimerEngine.snoozeMinutes, id: \.self) { minutes in
                    SnoozeButton(minutes: minutes, theme: theme, compact: compact) { onSnooze(minutes) }
                }
            }
            .padding(.horizontal, 3)
            .background(Capsule().fill(theme.quiet))
        }
    }
}

private struct SnoozeButton: View {
    let minutes: Int
    let theme: Theme
    let compact: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text("+\(minutes)" + (!compact && minutes == TimerEngine.snoozeMinutes.last ? " min" : ""))
                .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                .foregroundStyle(theme.quietText)
                .padding(.horizontal, compact ? 5 : 8).frame(height: 36)
                .background(Capsule().fill(theme.quietText.opacity(hovered ? 0.14 : 0)).padding(.vertical, 3))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovered = $0 }
        .accessibilityLabel("Snooze for \(minutes) minutes")
        .help("Remind me again in \(minutes) minutes")
    }
}
