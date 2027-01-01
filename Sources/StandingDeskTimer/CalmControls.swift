import SwiftUI

/// The clock of the panel: a thin ring with the time inside. A full ring is
/// one desk session or the whole break. It is drawn again only when the
/// second changes and never animates.
struct RingClock: View {
    let seconds: Int
    let total: Int
    let onBreak: Bool
    let theme: Theme
    var size: CGFloat = 178
    var paused = false
    /// What the time counts to.
    var words = ""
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
                VStack(spacing: 0) {
                    Text(time)
                        .font(.system(size: size * 0.24, weight: .semibold)).tracking(-0.8).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(paused ? theme.muted : theme.ink)
                    if !words.isEmpty {
                        Text(words).font(.system(size: max(10.5, size * 0.064), weight: .medium))
                            .foregroundStyle(theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .frame(width: size * 0.78)
                // The line under the time has more empty room below it than the digits have above.
                .offset(y: words.isEmpty ? -size * 0.005 : -size * 0.024)
            }
        }
        .frame(width: size - width, height: size - width)
        .padding(width / 2)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TimerEngine.spokenTime(seconds) + (words.isEmpty ? "" : " " + words))
    }
}

/// Stanza's sign: a warm tile with the marks of a kitchen timer. The app icon is its large brother.
struct Badge: View {
    let size: CGFloat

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

/// The buttons of the panel and the settings.
struct CalmButton: ButtonStyle {
    enum Kind { case main, quiet, plain }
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
            .padding(.bottom, 1)
            .padding(.horizontal, wide ? 4 : kind == .plain ? 10 : 16)
            .frame(maxWidth: wide ? .infinity : nil)
            .frame(height: kind == .plain ? 26 : height)
            .background {
                if filled { shape.fill(contrast == .increased ? Theme.strong : Theme.warm) }
                else if kind == .quiet || kind == .main { shape.fill(theme.quiet) }
            }
            .overlay(shape.fill((filled ? Color.white : theme.ink)
                .opacity(!enabled ? 0 : configuration.isPressed ? 0.16 : hovered ? 0.08 : 0)))
            .overlay(shape.strokeBorder(contrast == .increased ? words : .clear))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(enabled ? 1 : 0.45)
            .fixedSize(horizontal: !wide, vertical: true)
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}

/// The snooze times, each to be held: pills in the panel, keys on the cards and the break
/// screen. The minute mark (′) stands for the word; VoiceOver and the tooltip say it in full.
struct SnoozePills: View {
    @ObservedObject var hold: BreakHold
    let minutes: [Int]
    let ink: Color
    /// Set on the cards and the break screen: keys of one width with this corner, not pills that share the row.
    var corner: CGFloat?
    var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: (corner == nil ? 8 : 5) * scale) {
            ForEach(minutes, id: \.self) {
                HoldButton(hold: hold, ink: ink, action: .snooze($0), scale: scale, width: corner == nil ? nil : 46, height: 34, corner: corner)
            }
        }
    }
}

/// The words beside or above the pills. They answer a hold, and a click that was too short.
struct SnoozeLabel: View {
    @ObservedObject var hold: BreakHold
    let color: Color
    let size: CGFloat
    /// The colour while you hold. Without it the words keep theirs.
    var holding: Color?
    var alignment = Alignment.leading

    var body: some View {
        // Both are always there, so the pills keep their place.
        ZStack(alignment: alignment) {
            Text("Hold to snooze").foregroundStyle(color).opacity(hold.isSnoozing ? 0 : 1)
            Text("Keep holding…").foregroundStyle(holding ?? color).opacity(hold.isSnoozing ? 1 : 0)
        }
        .font(.system(size: size, weight: .medium)).lineLimit(1).fixedSize()
        .accessibilityHidden(true)
    }
}

/// The length of this break. Shorter lengths that already passed are dimmed.
struct BreakLength: View {
    @ObservedObject var model: CardModel
    let ink: Color
    var scale: CGFloat = 1
    var labelled = true
    let action: (Int) -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let strong = contrast == .increased
        HStack(spacing: 2 * scale) {
            if labelled {
                Text("Length").font(.system(size: 12.5 * scale, weight: .medium)).foregroundStyle(ink.opacity(strong ? 1 : 0.62))
                    .fixedSize().padding(.bottom, scale).padding(.trailing, 8 * scale).accessibilityHidden(true)
            }
            ForEach(model.breakLengths, id: \.self) { value in
                let chosen = value * 60 == model.total
                let allowed = chosen || model.seconds + value * 60 - model.total > 0
                let shape = RoundedRectangle(cornerRadius: 10 * scale, style: .continuous)
                Button { action(value) } label: {
                    Text("\(value)′").monospacedDigit()
                        .font(.system(size: 14 * scale, weight: chosen ? .semibold : .medium))
                        .foregroundStyle(ink.opacity(chosen || strong && allowed ? 1 : allowed ? 0.6 : strong ? 0.45 : 0.22))
                        .padding(.bottom, scale)
                        .frame(width: 42 * scale, height: 34 * scale)
                        .background(shape.fill(ink.opacity(chosen ? 0.16 : 0)))
                        .overlay(shape.strokeBorder(ink.opacity(chosen && strong ? 1 : 0)))
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .disabled(!allowed)
                .accessibilityLabel("Break for \(value) minutes")
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .help("Make this break \(value) minutes long")
            }
        }
    }
}

/// "Hold to skip", or one snooze time. Orange fills the button while it is held and drains when you let go.
struct HoldButton: View {
    @ObservedObject var hold: BreakHold
    let ink: Color
    var action = BreakHold.Action.skip
    var scale: CGFloat = 1
    /// Fixed, so the button keeps its size when the words change.
    var width: CGFloat? = 164
    var height: CGFloat = 38
    /// A pill without it.
    var corner: CGFloat?
    @State private var fill: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var held: Bool { hold.holds(action) }
    private var words: String {
        switch action {
        case .skip: return held ? "Keep holding…" : "Hold to skip"
        case .snooze(let minutes): return "\(minutes)′"
        }
    }
    private var spoken: String {
        switch action {
        case .skip: return held ? "Keep the break" : "Skip break"
        case .snooze(let minutes): return held ? "Do not snooze" : "Snooze for \(minutes) minutes"
        }
    }
    private var help: String {
        let seconds = Int(hold.seconds(action)), time = "Hold for \(seconds) second\(seconds == 1 ? "" : "s") "
        switch action {
        case .skip: return time + "to end the break"
        case .snooze(let minutes): return time + "to get \(minutes) more minutes"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: (corner ?? height / 2) * scale, style: .continuous)
        Text(words).font(.system(size: 14 * scale, weight: .semibold))
            .lineLimit(1)
            .padding(.bottom, scale) // Capitals and digits sit low in their line.
            .foregroundStyle(fill > 0 ? .white : ink)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .frame(width: width.map { $0 * scale }, height: height * scale)
            .background {
                shape.fill(corner == nil ? ink.opacity(scheme == .dark ? 0.13 : 0.07) : Theme.of(scheme).key)
                LeadingPart(part: fill).fill(LinearGradient(colors: contrast == .increased ? Theme.strongColors : Theme.warmColors, startPoint: .leading, endPoint: .trailing))
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(contrast == .increased ? AnyShapeStyle(ink.opacity(0.7))
                                        : AnyShapeStyle(LinearGradient(colors: [ink.opacity(scheme == .dark ? 0.34 : 0.14), ink.opacity(0.08)],
                                                                       startPoint: .top, endPoint: .bottom)), lineWidth: 0.8))
            // While one snooze time is held, the others step back.
            .opacity(hold.isSnoozing && !held && action != .skip ? 0.48 : 1)
            .onChange(of: held) { held in
                withAnimation(held ? .linear(duration: hold.seconds(action)) : .easeOut(duration: BreakHold.drain)) { fill = held ? 1 : 0 }
            }
            .overlay(HoldArea(hold: hold, action: action))
            .help(help)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityHint(help)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { held ? hold.end(.assist) : hold.begin(.assist, action) }
    }
}

/// "Esc" or "⌘Z" beside a button on the break screen.
struct KeyHint: View {
    let key: String
    var scale: CGFloat = 1

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4.5 * scale, style: .continuous)
        Text(key).font(.system(size: 10.5 * scale, weight: .semibold)).opacity(0.5)
            .padding(.horizontal, 5 * scale).padding(.vertical, 2 * scale)
            .background(shape.fill(.white.opacity(0.07))).overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .accessibilityHidden(true)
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
    let action: BreakHold.Action

    final class Area: NSView {
        var hold: BreakHold?
        var action = BreakHold.Action.skip
        /// This button began the hold, so only this one may end it.
        private func letGo() { if hold?.holds(action) == true { hold?.end(.pointer) } }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with event: NSEvent) { hold?.begin(.pointer, action) }
        override func mouseUp(with event: NSEvent) { letGo() }
        override func viewWillMove(toWindow new: NSWindow?) {
            if new == nil { letGo() }
        }
        override func isAccessibilityElement() -> Bool { false }
    }

    func makeNSView(context: Context) -> Area {
        let area = Area()
        updateNSView(area, context: context)
        return area
    }

    func updateNSView(_ area: Area, context: Context) {
        area.hold = hold
        area.action = action
    }
}

/// "Stand up next", with a way to stay in this position once.
struct NextPosture: View {
    let target: Posture
    let skipped: Bool
    let ink: Color
    var scale: CGFloat = 1
    /// The colour of the figure. Without it the figure has the colour of the words.
    var accent: Color?
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 7 * scale) {
            (skipped ? target.opposite : target).icon.image(side: 15 * scale).foregroundStyle(accent ?? ink.opacity(0.75))
            Text(skipped ? target.stay : target.next)
                .font(.system(size: 14 * scale, weight: .medium)).lineLimit(1)
            Button(action: onToggle) {
                Text(skipped ? target.move + " instead" : target.stay)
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
