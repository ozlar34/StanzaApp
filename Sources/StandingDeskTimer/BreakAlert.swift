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
    static let cardSize = NSSize(width: 384, height: 232)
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

    static let standingColor = Color(red: 1.0, green: 0.60, blue: 0.20)
    static let sittingColor = Color(red: 0.40, green: 0.55, blue: 1.0)  // same as MenuView
    private static let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    /// 0 when sitting overtime starts, 1 at the 10-minute reminder.
    static func overtimeProgress(_ engine: TimerEngine) -> Double {
        min(1, Double(max(0, -engine.currentSeconds)) / Double(TimerEngine.sitReminderAfter))
    }

    /// "1h 5m" style, for the day totals.
    static func compact(_ seconds: Int) -> String {
        let m = seconds / 60
        if m < 60 { return "\(m)m" }
        return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
    }

    /// "4:05" style, for the up countdown.
    static func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private var isBack: Bool { motion.mode == .standing }
    /// Up time is over: the "I'm back" card turns indigo.
    private var upDone: Bool { isBack && motion.seconds <= 0 }
    private var accent: Color { upDone ? Self.sittingColor : Self.standingColor }

    /// After a snooze, or once overtime is long, say how long you have really
    /// been sitting: the countdown alone would hide a snooze chain.
    private var standSubtitle: String {
        let streak = engine.sittingStreakSeconds
        guard streak >= TimerEngine.sittingDuration + TimerEngine.standingDuration else {
            return "Stand up and move."
        }
        let m = streak / 60
        let text = m < 60 ? "\(m) min" : (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min")
        return "Sitting \(text) straight."
    }

    private var backSubtitle: String {
        let s = motion.seconds
        if s > 0 { return "Walk, stretch, get water. \(Self.clock(s)) left." }
        if s > -60 { return "\(TimerEngine.standingDuration / 60) min up. Stay longer if you like." }
        return "\(-s / 60) min extra up. Nice."
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            content
                .id(motion.mode)            // stand → back crossfades
                .transition(.opacity)

            Button(action: onHide) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isBack ? "Hide until you sit down (the up time keeps counting)"
                         : "Hide (overtime keeps counting)")
            .padding(8)
        }
        .frame(width: BreakAlertController.cardSize.width, height: BreakAlertController.cardSize.height)
        .background(
            ZStack {
                VisualEffectBackground()
                // Light from behind the ring: amber, deepening with sitting
                // overtime; flat while up; indigo once up time is done.
                RadialGradient(
                    gradient: Gradient(stops: [
                        .init(color: accent.opacity(washStrength), location: 0),
                        .init(color: accent.opacity(0.05), location: 0.5),
                        .init(color: .clear, location: 0.78),
                    ]),
                    center: UnitPoint(x: 0.16, y: 0.28),
                    startRadius: 0,
                    endRadius: 300
                )
                .animation(.easeInOut(duration: 0.4), value: upDone)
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
        if upDone { return 0.30 }
        if isBack { return 0.20 }
        return 0.20 + 0.12 * Self.overtimeProgress(engine)
    }

    private var content: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                PhaseRing(seconds: motion.seconds, isBack: isBack)
                    .animation(.easeInOut(duration: 0.4), value: upDone)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: "figure.stand")
                            .font(.system(size: 11, weight: .semibold))
                        Text(eyebrow)
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(1.5)
                    }
                    .foregroundColor(accent)
                    Text(isBack ? (upDone ? "Ready to sit?" : "Up and moving") : "Time to stand")
                        .font(.system(size: 22, weight: .semibold))
                    Text(isBack ? backSubtitle : standSubtitle)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
            }
            Group {
                if isBack {
                    BackRow(done: upDone, glowing: motion.isShown, onHide: onHide, onBack: onSwitch)
                } else {
                    ActionRow(picking: $motion.pickingSnooze, glowing: motion.isShown,
                              onUp: onSwitch, onSnooze: onSnooze)
                }
            }
            .padding(.top, 18)
            // While up, the faint part is what is left of this break.
            DayBalance(standing: engine.todayStandingSeconds, sitting: engine.todaySittingSeconds,
                       next: isBack ? max(0, motion.seconds) : TimerEngine.standingDuration)
                .padding(.top, 16)
        }
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var eyebrow: String {
        if !isBack { return "UP · \(TimerEngine.standingDuration / 60) MIN" }
        return upDone ? "UP · DONE" : "UP · MOVING"
    }
}

/// The card's ring. Stand card: full amber ring, "now" then "N / min over".
/// Up, before 0:00: amber arc counting down M:SS. Up, after: full indigo
/// ring, "5 / min up" then "+N / min up".
private struct PhaseRing: View {
    let seconds: Int
    let isBack: Bool

    private static let amber = [Color(red: 1.0, green: 0.74, blue: 0.40), BreakAlertView.standingColor,
                                Color(red: 0.88, green: 0.46, blue: 0.08)]
    private static let indigo = [Color(red: 0.62, green: 0.71, blue: 1.0), BreakAlertView.sittingColor,
                                 Color(red: 0.27, green: 0.38, blue: 0.90)]
    private static let amberInk = Color(red: 1.0, green: 0.70, blue: 0.34)
    private static let indigoInk = Color(red: 0.62, green: 0.71, blue: 1.0)

    private var counting: Bool { isBack && seconds > 0 }
    private var done: Bool { isBack && seconds <= 0 }
    private var ink: Color { done ? Self.indigoInk : Self.amberInk }
    private var color: Color { done ? BreakAlertView.sittingColor : BreakAlertView.standingColor }
    private var gradient: LinearGradient {
        LinearGradient(colors: done ? Self.indigo : Self.amber,
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    /// Share of the up time used; a custom time longer than 5 min starts empty.
    private var used: Double {
        max(0, min(1, 1 - Double(seconds) / Double(TimerEngine.standingDuration)))
    }

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.24))
            if counting {
                Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 5.5)
                Circle()
                    .inset(by: 2.75)
                    .trim(from: 0, to: used)
                    .stroke(gradient, style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: color.opacity(0.35), radius: 10)
                Text(BreakAlertView.clock(seconds))
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundColor(ink)
                    .frame(width: 58)
            } else {
                Circle()
                    .strokeBorder(gradient, lineWidth: 5.5)
                    .shadow(color: color.opacity(0.35), radius: 10)
                label
            }
        }
        .frame(width: 76, height: 76)
    }

    @ViewBuilder private var label: some View {
        let over = max(0, -seconds)
        if !isBack && over < 60 {
            Text("now")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundColor(ink)
        } else {
            let big = !isBack ? "\(over / 60)"
                : (over < 60 ? "\(TimerEngine.standingDuration / 60)" : "+\(over / 60)")
            VStack(spacing: 1) {
                Text(big)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundColor(ink)
                Text(isBack ? "min up" : "min over")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(color.opacity(0.85))
            }
            .frame(width: 58)
        }
    }
}

/// A quiet glass button: Snooze, Hide, and "I'm back" before 0:00.
private struct QuietButton: View {
    let title: String
    let help: String
    let action: () -> Void
    private static let pill = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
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

/// Snooze | I'm up. Snooze opens 5m / 10m / 15m in place, and "I'm up" stays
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

            GlowButton(title: "I'm up", help: "Switch to standing",
                       fill: [Color(red: 1.0, green: 0.65, blue: 0.25), Color(red: 1.0, green: 0.57, blue: 0.14)],
                       ink: Color(red: 0.08, green: 0.04, blue: 0.01),
                       glow: BreakAlertView.standingColor, glowing: glowing, action: onUp)
        }
        .frame(height: 38)
    }
}

/// Hide | I'm back. Before 0:00 "I'm back" is quiet (finishing early is fine,
/// but not the point); at 0:00 it becomes the glowing indigo main button.
private struct BackRow: View {
    let done: Bool
    let glowing: Bool
    let onHide: () -> Void
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            QuietButton(title: "Hide", help: "Hide until you sit down (the up time keeps counting)",
                        action: onHide)
                .frame(width: 96)
            if done {
                GlowButton(title: "I'm back, going to work", help: "Switch to sitting",
                           fill: [Color(red: 0.42, green: 0.57, blue: 1.0), Color(red: 0.33, green: 0.47, blue: 0.93)],
                           ink: .white,
                           glow: BreakAlertView.sittingColor, glowing: glowing, action: onBack)
                    .transition(.opacity)
            } else {
                QuietButton(title: "I'm back", help: "Switch to sitting", action: onBack)
                    .transition(.opacity)
            }
        }
        .frame(height: 38)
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

/// Today's up vs sitting time as one bar. The faint amber part is the break
/// you are about to take (or what is left of it, while up); the tick marks
/// the goal of 5 up in every 30 minutes.
private struct DayBalance: View {
    let standing: Int
    let sitting: Int
    let next: Int
    private static let goal = Double(TimerEngine.standingDuration)
        / Double(TimerEngine.sittingDuration + TimerEngine.standingDuration)

    var body: some View {
        VStack(spacing: 6) {
            Rectangle()
                .fill(Color.white.opacity(0.07))
                .frame(height: 1)
                .padding(.bottom, 6)
            GeometryReader { geo in
                let w = geo.size.width
                let total = Double(standing + sitting + next)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    if standing + sitting > 0 {
                        HStack(spacing: 0) {
                            Rectangle().fill(BreakAlertView.standingColor)
                                .frame(width: w * Double(standing) / total)
                            Rectangle().fill(BreakAlertView.standingColor.opacity(0.28))
                                .frame(width: w * Double(next) / total)
                            Rectangle().fill(BreakAlertView.sittingColor.opacity(0.75))
                        }
                        .clipShape(Capsule())
                    }
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.white.opacity(0.45))
                        .frame(width: 1.5, height: 10)
                        .offset(x: w * Self.goal - 0.75)
                }
            }
            .frame(height: 6)
            .help("Today: up vs sitting. The faint part is this break; the tick is the 5-of-30-minutes goal.")
            HStack {
                legend("figure.stand", "\(BreakAlertView.compact(standing)) up", BreakAlertView.standingColor)
                Spacer()
                legend("figure.seated.side", "\(BreakAlertView.compact(sitting)) sitting", BreakAlertView.sittingColor)
            }
        }
    }

    private func legend(_ symbol: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 10)).foregroundColor(color)
            Text(text).font(.system(size: 11.5)).monospacedDigit().foregroundColor(.secondary)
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
