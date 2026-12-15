import AppKit
import Combine
import SwiftUI

/// The center-screen break card, over a dim backdrop on every screen.
/// Sitting overtime: the "time to stand" card; the dim deepens the longer you
/// keep sitting. Up phase: the same card turns into "I'm back" and waits for
/// you, under a flat dim, so you can walk away from the desk.
/// Visibility follows the timer state, not the 0:00 tick, so a card closed
/// by a short screen sleep comes back on wake.
final class BreakAlertController {
    private let engine: TimerEngine
    private var panel: NSPanel?
    private var backdrops: [NSWindow] = []
    private let motion = CardMotion()
    private var watcher: AnyCancellable?
    /// True from present() until close(); animation completions check it so a
    /// late fade-out never hides a card that was shown again meanwhile.
    private var isShown = false
    /// Hide / X: no card for the rest of this phase (the +10 sitting reminder
    /// clears it). Resets when the phase changes.
    private var hiddenThisPhase = false
    private var lastMode: TimerState
    /// Counts animated dim changes; per-tick dim updates wait while one runs.
    private var dimAnimation = 0
    private var dimAnimating = false

    static let snoozeMinutes = [5, 10, 15]
    static let cardSize = NSSize(width: 360, height: 184)
    static let upDim: CGFloat = 0.38
    private static let enterDuration = 0.25
    private static let morphDuration = 0.3
    private static let exitDuration = 0.15

    init(engine: TimerEngine) {
        self.engine = engine
        lastMode = engine.activeMode
        // Follow every change: the hotkey, the Stream Deck key, the popover,
        // the banner, a pause, a snooze, a sleep or a wake.
        // @Published fires in willSet, so read the engine on the next turn.
        watcher = Publishers.CombineLatest3(engine.$state, engine.$currentSeconds, engine.$isRunning)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
    }

    private var isSitOvertime: Bool {
        engine.isRunning && engine.state == .sitting && engine.isOvertime
    }

    private var shouldShow: Bool {
        (isSitOvertime || (engine.isRunning && engine.state == .standing)) && !hiddenThisPhase
    }

    /// Sitting: 40% black at 0:00 over, deepening to 60% by the 10-minute
    /// reminder. Up: flat 38% the whole phase, overtime included.
    private var dimLevel: CGFloat {
        if engine.state == .standing { return Self.upDim }
        return 0.40 + 0.20 * BreakAlertView.overtimeProgress(engine)
    }

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func sync() {
        if engine.activeMode != lastMode {
            lastMode = engine.activeMode
            hiddenThisPhase = false
        }
        guard shouldShow else { return close() }
        guard isShown else { return present() }
        if motion.mode != engine.state {
            morph()
        } else {
            motion.seconds = engine.currentSeconds
            if !dimAnimating { backdrops.forEach { $0.alphaValue = dimLevel } }
        }
    }

    /// Sitting ran out (0:00), or the 10-minute reminder. Clears a Hide; a
    /// card already up gets one small bump, so a card you stopped seeing is
    /// noticed again.
    func remind() {
        hiddenThisPhase = false
        if isShown, panel?.isVisible == true, motion.mode == .sitting {
            panel?.orderFrontRegardless()
            if !reduceMotion { springIn(from: 0.97) }
            return
        }
        sync()
    }

    /// Hide / X: card and dim leave until the next phase.
    func hide() {
        hiddenThisPhase = true
        close(lift: false)
    }

    private func present() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        isShown = true
        motion.mode = engine.state
        motion.seconds = engine.currentSeconds
        motion.pickingSnooze = false

        // The screen under the mouse is the one you are looking at.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) }
            ?? NSScreen.main ?? NSScreen.screens.first
        if let visible = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(
                x: visible.midX - Self.cardSize.width / 2,
                y: visible.midY - Self.cardSize.height / 2
            ))
        }

        // Rebuilt on every show so a screen plugged in since then is covered.
        backdrops.forEach { $0.orderOut(nil) }
        backdrops = NSScreen.screens.map(Self.makeBackdrop)
        backdrops.forEach { $0.alphaValue = 0; $0.orderFrontRegardless() }

        // No makeKey / activate: the card must never take your typing, so a
        // keystroke mid-sentence cannot press one of its buttons.
        panel.alphaValue = 0
        motion.isShown = true
        panel.orderFrontRegardless()

        animate(duration: Self.enterDuration, curve: .easeOut, panel: panel, dim: dimLevel) { [weak self] in
            self?.panel?.invalidateShadow()  // the shadow was taken at 96% scale
        }
        if reduceMotion { motion.scale = 1 } else { springIn(from: 0.96) }  // Reduce Motion: fade only
    }

    /// The card changes in place (stand → "I'm back"): same windows, same
    /// spot, so the screens never flash bright between the two.
    private func morph() {
        withAnimation(.easeInOut(duration: Self.morphDuration)) {
            motion.pickingSnooze = false
            motion.mode = engine.state
            motion.seconds = engine.currentSeconds
        }
        animate(duration: Self.morphDuration, curve: .easeInEaseOut, panel: nil, dim: dimLevel) {}
    }

    /// Fades the backdrops (and the panel, when given) to their targets.
    private func animate(duration: Double, curve: CAMediaTimingFunctionName,
                         panel: NSPanel?, dim: CGFloat, done: @escaping () -> Void) {
        dimAnimation += 1
        let this = dimAnimation
        dimAnimating = true
        let backdrops = self.backdrops
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: curve)
            panel?.animator().alphaValue = 1
            backdrops.forEach { $0.animator().alphaValue = dim }
        }, completionHandler: { [weak self] in
            // A newer animation (close, re-show) owns the windows now.
            guard let self, self.dimAnimation == this else { return }
            self.dimAnimating = false
            done()
        })
    }

    /// Draws the card at `scale` now, then springs it to full size.
    private func springIn(from scale: CGFloat) {
        motion.scale = scale
        // Next turn, so SwiftUI first draws the state it springs from.
        DispatchQueue.main.async { [motion] in
            withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                motion.scale = 1
            }
        }
    }

    /// `lift` nil: lift when the phase switched (I'm up / I'm back), sink
    /// otherwise (snooze, pause, Hide).
    private func close(lift: Bool? = nil) {
        guard isShown else { return }
        isShown = false
        motion.isShown = false
        dimAnimation += 1  // a running enter or morph no longer counts
        dimAnimating = false
        if !reduceMotion {
            let lift = lift ?? (engine.activeMode != motion.mode)
            withAnimation(.easeIn(duration: Self.exitDuration)) {
                motion.scale = lift ? 1.03 : 0.96
            }
        }
        let windows = [panel].compactMap { $0 } + backdrops
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = Self.exitDuration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            windows.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: { [weak self] in
            guard let self, !self.isShown else { return }  // shown again meanwhile
            windows.forEach { $0.orderOut(nil) }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.cardSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        // Shows over full-screen apps and on every Space.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        // Kept out of screen sharing and recordings.
        panel.sharingType = .none

        let view = BreakAlertView(
            engine: engine,
            motion: motion,
            onSwitch: { [weak self] in self?.engine.switchNow() },
            onSnooze: { [weak self] minutes in self?.engine.snooze(bySeconds: minutes * 60) },
            onHide: { [weak self] in self?.hide() }
        )
        let host = FirstClickHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: Self.cardSize)
        panel.contentView = host
        return panel
    }

    /// A black veil over one whole screen. It ignores the mouse and can never
    /// become key, so clicks and typing still reach the app underneath.
    private static func makeBackdrop(for screen: NSScreen) -> NSWindow {
        let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.setFrame(screen.frame, display: false)
        w.backgroundColor = .black
        w.isOpaque = false
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        // Under the menu bar and the card, over normal app windows.
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        w.sharingType = .none
        return w
    }
}

/// What the controller tells the card: which card it is and the seconds it
/// shows (both frozen while the card fades out, so it never flips to the next
/// phase on the way out), its scale (enter spring, reminder bump, exit
/// lift/sink), whether it is on screen (the glow runs only then), and whether
/// the snooze choices are open.
final class CardMotion: ObservableObject {
    @Published var mode: TimerState = .sitting
    @Published var seconds = 0
    @Published var scale: CGFloat = 1
    @Published var isShown = false
    @Published var pickingSnooze = false
}

/// The card never becomes key, so its buttons must react to the first click
/// instead of spending it on focusing the window.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct BreakAlertView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var motion: CardMotion
    let onSwitch: () -> Void
    let onSnooze: (_ minutes: Int) -> Void
    let onHide: () -> Void

    static let standingColor = MenuView.moveColor
    static let sittingColor = MenuView.sitColor
    private static let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    /// 0 when sitting overtime starts, 1 at the 10-minute reminder.
    static func overtimeProgress(_ engine: TimerEngine) -> Double {
        min(1, Double(max(0, -engine.currentSeconds)) / Double(TimerEngine.sitReminderAfter))
    }

    /// "4:05" style.
    static func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private var isBack: Bool { motion.mode == .standing }
    /// The move break counted: the card turns indigo.
    private var counted: Bool { isBack && engine.breakCredited }
    private var accent: Color { counted ? Self.sittingColor : Self.standingColor }
    /// Seconds of stepping away still needed before the break counts.
    private var creditLeft: Int { max(0, TimerEngine.minMoveSeconds - engine.moveAwaySeconds) }

    private var title: String {
        if !isBack { return "Time to move" }
        return counted ? "Break counted" : "Keep moving"
    }

    private var subtitle: String {
        if counted { return "Nice. Head back when you like." }
        if isBack { return "Step away from the keyboard. Counts in \(Self.clock(creditLeft))." }
        // A snooze chain or a break that did not count keeps the sit going.
        let streak = engine.sittingStreakSeconds
        if streak <= TimerEngine.cleanSitLimit {
            let left = (TimerEngine.cleanSitLimit - streak) / 60 + 1
            return "Move within \(left) min to stay clean."
        }
        let m = streak / 60
        let text = m < 60 ? "\(m) min" : (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min")
        return "Sitting \(text) straight. Move now."
    }

    var body: some View {
        content
            .id(motion.mode)            // sit → move crossfades
            .transition(.opacity)
            .frame(width: BreakAlertController.cardSize.width, height: BreakAlertController.cardSize.height)
            .background(
                ZStack {
                    VisualEffectBackground()
                    // Soft light from behind the ring: amber, deepening with
                    // sitting overtime; indigo once the break counts.
                    RadialGradient(
                        gradient: Gradient(stops: [
                            .init(color: accent.opacity(washStrength), location: 0),
                            .init(color: accent.opacity(0.04), location: 0.5),
                            .init(color: .clear, location: 0.78),
                        ]),
                        center: UnitPoint(x: 0.14, y: 0.3),
                        startRadius: 0,
                        endRadius: 280
                    )
                    .animation(.easeInOut(duration: 0.4), value: counted)
                }
            )
            .clipShape(Self.shape)
            // Lit from above: a brighter top edge reads as glass, not a flat panel.
            .overlay(Self.shape.strokeBorder(
                LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.05)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 1))
            .scaleEffect(motion.scale)
    }

    private var washStrength: Double {
        if counted { return 0.26 }
        if isBack { return 0.16 }
        return 0.16 + 0.12 * Self.overtimeProgress(engine)
    }

    private var content: some View {
        VStack(spacing: 24) {
            HStack(spacing: 16) {
                PhaseRing(isBack: isBack, counted: counted,
                          overSeconds: max(0, -motion.seconds), creditLeft: creditLeft)
                    .animation(.easeInOut(duration: 0.4), value: counted)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 20, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            Group {
                if isBack {
                    BackRow(done: counted, glowing: motion.isShown, onHide: onHide, onBack: onSwitch)
                } else {
                    ActionRow(picking: $motion.pickingSnooze, glowing: motion.isShown,
                              onUp: onSwitch, onSnooze: onSnooze)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The card's ring. Time to move: full amber ring, "now" then "+N min".
/// Moving: amber arc filling until the break counts, with the time left.
/// Counted: full indigo ring with a check.
private struct PhaseRing: View {
    let isBack: Bool
    let counted: Bool
    let overSeconds: Int
    let creditLeft: Int

    private static let amberInk = MenuView.moveInk
    private static let indigoInk = MenuView.sitInk
    private static let line: CGFloat = 5

    private var color: Color { counted ? BreakAlertView.sittingColor : BreakAlertView.standingColor }
    private var progress: Double {
        1 - Double(creditLeft) / Double(TimerEngine.minMoveSeconds)
    }

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.22))
            if isBack && !counted {
                Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: Self.line)
                Circle()
                    .inset(by: Self.line / 2)
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: Self.line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: progress)
                Text(BreakAlertView.clock(creditLeft))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(Self.amberInk)
            } else {
                Circle()
                    .strokeBorder(color, lineWidth: Self.line)
                    .shadow(color: color.opacity(0.35), radius: 8)
                label
            }
        }
        .frame(width: 64, height: 64)
    }

    @ViewBuilder private var label: some View {
        if counted {
            Image(systemName: "checkmark")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(Self.indigoInk)
        } else if overSeconds < 60 {
            Text("now")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundColor(Self.amberInk)
        } else {
            VStack(spacing: 0) {
                Text("+\(overSeconds / 60)")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("min")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundColor(Self.amberInk)
        }
    }
}

/// A quiet glass button: Snooze, Hide, and "Back to desk" before the break counts.
private struct QuietButton: View {
    let title: String
    let help: String
    let action: () -> Void
    private static let pill = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.primary.opacity(0.88))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Self.pill.fill(Color.white.opacity(0.08)))
                .overlay(Self.pill.strokeBorder(Color.white.opacity(0.08)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Snooze | Move now. Snooze opens 5m / 10m / 15m in place, and "Move now" stays
/// clickable, so standing is always one click and snoozing takes two.
private struct ActionRow: View {
    @Binding var picking: Bool
    let glowing: Bool
    let onUp: () -> Void
    let onSnooze: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let pill = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if picking {
                    HStack(spacing: 4) {
                        ForEach(BreakAlertController.snoozeMinutes, id: \.self) { m in
                            Button { onSnooze(m) } label: {
                                Text("\(m)m")
                                    .font(.system(size: 13, weight: .medium))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.white.opacity(0.10)))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Sit \(m) more minutes")
                        }
                    }
                    .padding(3)
                    .background(Self.pill.fill(Color.white.opacity(0.06)))
                    .transition(.opacity)
                } else {
                    QuietButton(title: "Snooze", help: "Sit a bit longer: pick 5, 10 or 15 minutes") {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86)) {
                            picking = true
                        }
                    }
                    .transition(.opacity)
                }
            }
            .frame(width: picking ? 184 : 116)

            GlowButton(title: "Move now", help: "Start the move break",
                       fill: [Color(red: 1.0, green: 0.65, blue: 0.25), Color(red: 1.0, green: 0.57, blue: 0.14)],
                       ink: Color(red: 0.08, green: 0.04, blue: 0.01),
                       glow: BreakAlertView.standingColor, glowing: glowing, action: onUp)
        }
        .frame(height: 40)
    }
}

/// Hide | Back to desk. "Back to desk" stays quiet until the break counts,
/// then becomes the glowing indigo main button.
private struct BackRow: View {
    let done: Bool
    let glowing: Bool
    let onHide: () -> Void
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            QuietButton(title: "Hide", help: "Hide until you sit down (the move time keeps counting)",
                        action: onHide)
                .frame(width: 112)
            if done {
                GlowButton(title: "Back to desk", help: "Switch to sitting",
                           fill: [Color(red: 0.42, green: 0.57, blue: 1.0), Color(red: 0.33, green: 0.47, blue: 0.93)],
                           ink: .white,
                           glow: BreakAlertView.sittingColor, glowing: glowing, action: onBack)
                    .transition(.opacity)
            } else {
                QuietButton(title: "Back to desk", help: "Switch to sitting", action: onBack)
                    .transition(.opacity)
            }
        }
        .frame(height: 40)
        .animation(.easeInOut(duration: 0.4), value: done)
    }
}

/// The card's one moving part: a filled button whose glow breathes slowly,
/// only while the card is on screen.
private struct GlowButton: View {
    let title: String
    let help: String
    let fill: [Color]
    let ink: Color
    let glow: Color
    let glowing: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lit = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(
                    LinearGradient(colors: fill, startPoint: .top, endPoint: .bottom)))
                .shadow(color: glow.opacity(lit ? 0.75 : 0.15), radius: lit ? 10 : 3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onAppear { setGlow(glowing) }
        .onChange(of: glowing) { setGlow($0) }
    }

    private func setGlow(_ on: Bool) {
        if on && !reduceMotion {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { lit = true }
        } else {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { lit = false }  // also stops the repeat
        }
    }
}

/// Native translucent HUD material behind the card.
private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
