import SwiftUI

/// The clock of the panel: a thin ring with the time inside. A full ring is 25
/// minutes at the desk or the whole break. It is drawn again only when the
/// second changes and never animates.
struct RingClock: View {
    let seconds: Int
    var total = TimerEngine.deskDuration
    let onBreak: Bool
    let theme: Theme
    var size: CGFloat = 178
    var paused = false
    @Environment(\.colorSchemeContrast) private var contrast

    private var done: Bool { onBreak && seconds <= 0 }
    /// Full again when the time is over, so the ring itself asks you to move.
    private var fraction: Double { seconds <= 0 ? 1 : min(1, Double(seconds) / Double(max(1, total))) }
    private var width: CGFloat { max(4, size * 0.028) }
    private var time: String {
        seconds > 0 ? TimerEngine.short(seconds) : (seconds <= -60 ? "+" : "") + TimerEngine.short(seconds <= -60 ? seconds : 0)
    }

    var body: some View {
        ZStack {
            Circle().stroke(theme.track, lineWidth: width)
            Circle().trim(from: 0, to: fraction)
                .stroke(paused ? AnyShapeStyle(theme.ink.opacity(0.35)) : AnyShapeStyle(theme.ring(onBreak: onBreak, strong: contrast == .increased)),
                        style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if done {
                Image(systemName: "checkmark").font(.system(size: size * 0.27, weight: .semibold))
                    .foregroundStyle(paused ? AnyShapeStyle(theme.muted) : AnyShapeStyle(theme.ring(onBreak: true, strong: contrast == .increased)))
            } else {
                Text(time)
                    .font(.system(size: size * 0.24, weight: .semibold)).tracking(-0.8).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(paused ? theme.muted : theme.ink)
                    .frame(width: size * 0.78)
            }
        }
        .frame(width: size - width, height: size - width)
        .padding(width / 2)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TimerEngine.spokenTime(seconds) + (paused ? " remaining" : ""))
    }
}

/// Stanza's sign: a warm tile with the marks of a kitchen timer. The app icon is its large brother.
struct Badge: View {
    var size: CGFloat = 46

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        Canvas { context, canvas in
            let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
            let radius = canvas.width * 0.35
            func point(_ angle: Double, _ part: CGFloat) -> CGPoint {
                CGPoint(x: center.x + radius * part * sin(angle), y: center.y - radius * part * cos(angle))
            }
            for mark in 1..<12 {
                let angle = Double(mark) / 12 * 2 * .pi
                var line = Path()
                line.move(to: point(angle, 1))
                line.addLine(to: point(angle, 0.82))
                context.stroke(line, with: .color(.white.opacity(0.62)),
                               style: StrokeStyle(lineWidth: canvas.width * 0.035, lineCap: .round))
            }
            var hand = Path()
            hand.move(to: point(0, 1.02))
            hand.addLine(to: point(0, 0.38))
            context.stroke(hand, with: .color(.white), style: StrokeStyle(lineWidth: canvas.width * 0.075, lineCap: .round))
        }
        .frame(width: size, height: size)
        .background(shape.fill(Theme.warm))
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
        .accessibilityHidden(true)
    }
}

/// Every button in the panel and on the cards.
struct CalmButton: ButtonStyle {
    enum Kind { case main, quiet, plain, outline }
    let theme: Theme
    var kind = Kind.quiet
    /// Shares the row equally with its neighbours.
    var wide = false
    var height: CGFloat = 36
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = Capsule()
        let filled = kind == .main && enabled
        let words: Color = filled ? .white : kind == .plain ? theme.muted : theme.ink
        configuration.label
            .font(.system(size: kind == .plain ? 13 : 14, weight: kind == .main ? .semibold : .medium))
            .lineLimit(1)
            .foregroundStyle(words)
            .padding(.horizontal, wide ? 4 : kind == .plain ? 10 : 16)
            .frame(maxWidth: wide ? .infinity : nil)
            .frame(height: kind == .plain ? 26 : height)
            .background {
                if filled { shape.fill(contrast == .increased ? Theme.strong : Theme.warm) }
                else if kind == .quiet || kind == .main { shape.fill(theme.quiet) }
            }
            .overlay(shape.fill((filled ? Color.white : theme.ink)
                .opacity(!enabled ? 0 : configuration.isPressed ? 0.16 : hovered ? 0.08 : 0)))
            .overlay(shape.strokeBorder(contrast == .increased ? words : kind == .outline ? theme.line : .clear))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(enabled ? 1 : 0.45)
            .fixedSize(horizontal: !wide, vertical: true)
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}

/// The snooze times as pills. The minute mark (′) stands for the word; VoiceOver
/// and the tooltip say it in full.
struct SnoozePills: View {
    let theme: Theme
    var height: CGFloat = 34
    let action: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(TimerEngine.snoozeMinutes, id: \.self) { value in
                Button { action(value) } label: { Text("\(value)′").monospacedDigit() }
                    .buttonStyle(CalmButton(theme: theme, kind: .outline, wide: true, height: height))
                    .accessibilityLabel("Snooze for \(value) minutes")
                    .help("Snooze for \(value) minutes")
            }
        }
    }
}

/// 2′, 5′ or 15′ for this break, in one capsule. Shorter lengths that already passed are dimmed.
struct BreakLength: View {
    @ObservedObject var model: CardModel
    let ink: Color
    var scale: CGFloat = 1
    let action: (Int) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(TimerEngine.breakMinutes, id: \.self) { value in
                let chosen = value * 60 == model.total
                let allowed = chosen || model.seconds + value * 60 - model.total > 0
                Button { action(value) } label: {
                    Text("\(value)′").monospacedDigit()
                        .font(.system(size: 14 * scale, weight: .semibold))
                        .foregroundStyle(ink.opacity(chosen ? 1 : allowed ? 0.66 : 0.25))
                        .frame(width: 42 * scale, height: 30 * scale)
                        .background(Capsule().fill(ink.opacity(chosen ? (scheme == .dark ? 0.2 : 0.12) : 0)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!allowed)
                .accessibilityLabel("Break for \(value) minutes")
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .help("Make this break \(value) minutes long")
            }
        }
        .padding(4 * scale)
        .background(Capsule().fill(ink.opacity(scheme == .dark ? 0.08 : 0.04)))
        .overlay(Capsule().strokeBorder(ink.opacity(0.14), lineWidth: 0.8).allowsHitTesting(false))
    }
}

/// "Hold to skip". Orange fills the button while it is held and drains when you let go.
struct HoldButton: View {
    @ObservedObject var hold: BreakHold
    let ink: Color
    var scale: CGFloat = 1
    /// Fixed, so the button keeps its size when the words change.
    var width: CGFloat? = 164
    var height: CGFloat = 38
    @State private var fill: CGFloat = 0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(hold.isHeld ? "Keep holding…" : "Hold to skip")
            .font(.system(size: 14 * scale, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(fill > 0 ? .white : ink)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .frame(width: width.map { $0 * scale }, height: height * scale)
            .background {
                Capsule().fill(ink.opacity(scheme == .dark ? 0.13 : 0.07))
                LeadingPart(part: fill).fill(LinearGradient(colors: Theme.warmColors, startPoint: .leading, endPoint: .trailing))
            }
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [ink.opacity(scheme == .dark ? 0.34 : 0.14), ink.opacity(0.08)],
                                                          startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
            .onChange(of: hold.isHeld) { held in
                withAnimation(held ? .linear(duration: BreakHold.seconds) : .easeOut(duration: BreakHold.drain)) { fill = held ? 1 : 0 }
            }
            .overlay(HoldArea(hold: hold))
            .help("Hold for 3 seconds to end the break")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(hold.isHeld ? "Keep the break" : "Skip break")
            .accessibilityHint("Takes three seconds")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { hold.isHeld ? hold.end(.assist) : hold.begin(.assist) }
    }
}

/// The left part of a button. It never reaches outside it.
private struct LeadingPart: Shape {
    var part: CGFloat
    var animatableData: CGFloat {
        get { part }
        set { part = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width * min(1, max(0, part)), height: rect.height))
    }
}

/// The mouse part of the hold. A plain view hears every press and release, also in a window without focus.
private struct HoldArea: NSViewRepresentable {
    let hold: BreakHold

    final class Area: NSView {
        var hold: BreakHold?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with event: NSEvent) { hold?.begin(.pointer) }
        override func mouseUp(with event: NSEvent) { hold?.end(.pointer) }
        override func viewWillMove(toWindow new: NSWindow?) {
            if new == nil { hold?.end(.pointer) }
        }
        override func isAccessibilityElement() -> Bool { false }
    }

    func makeNSView(context: Context) -> Area {
        let area = Area()
        area.hold = hold
        return area
    }

    func updateNSView(_ area: Area, context: Context) { area.hold = hold }
}

/// "Stand up next", with a way to stay in this position once.
struct NextPosture: View {
    let target: Posture
    let skipped: Bool
    let ink: Color
    var scale: CGFloat = 1
    let onToggle: () -> Void

    private func words(_ posture: Posture) -> String { posture == .standing ? "Stand up" : "Sit down" }

    var body: some View {
        HStack(spacing: 7 * scale) {
            (skipped ? target.opposite : target).icon.image(side: 15 * scale).opacity(0.75)
            Text(skipped ? "Stay \(target.opposite.title.lowercased())" : words(target) + " next")
                .font(.system(size: 14 * scale, weight: .medium)).lineLimit(1)
            Button(action: onToggle) {
                Text(skipped ? words(target) + " instead" : "Stay \(target.opposite.title.lowercased())")
                    .font(.system(size: 12.5 * scale, weight: .medium)).lineLimit(1)
                    .opacity(0.9)
                    .padding(.horizontal, 10 * scale).frame(height: 24 * scale)
                    .background(Capsule().fill(ink.opacity(0.10)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.leading, 3 * scale)
        }
        .foregroundStyle(ink)
        .fixedSize()
    }
}
