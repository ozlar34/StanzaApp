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
    static let cardSize = NSSize(width: 400, height: 228)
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
/// lift/sink), whether it is on screen, and whether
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
    /// Warm near-black: the card's own surface, not the stock grey blur.
    static let surface = Color(red: 0.075, green: 0.066, blue: 0.058)
    private static let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    /// The display typeface. Two candidates while Oguz picks one.
    enum Display { case compressed, serif }
    static var display: Display = .compressed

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
    /// Seconds of stepping away still needed before the break counts.
    private var creditLeft: Int { max(0, TimerEngine.minMoveSeconds - engine.moveAwaySeconds) }
    private var overSeconds: Int { max(0, -motion.seconds) }

    private var eyebrow: String {
        if !isBack { return "TIME TO MOVE" }
        return counted ? "BREAK COUNTED" : "KEEP MOVING"
    }

    /// The hero: "Now", "+7", "1:50" or "Done".
    private var hero: String {
        if counted { return "Done" }
        if isBack { return Self.clock(creditLeft) }
        return overSeconds < 60 ? "Now" : "+\(overSeconds / 60)"
    }

    private var heroUnit: String? { !isBack && overSeconds >= 60 ? "min over" : nil }

    private var subtitle: String {
        if counted { return "Head back when you like." }
        if isBack { return "Step away from the keyboard." }
        // A snooze chain or a break that did not count keeps the sit going.
        let streak = engine.sittingStreakSeconds
        if streak <= TimerEngine.cleanSitLimit {
            let left = (TimerEngine.cleanSitLimit - streak) / 60 + 1
            return "Move within \(left) min to stay clean."
        }
        let m = streak / 60
        let text = m < 60 ? "\(m) min" : (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min")
        return "Sitting \(text) straight."
    }

    /// Accent for the label, the hero and the tide.
    private var accent: Color { counted || isBack ? Self.sittingColor : Self.standingColor }
    private var heroInk: Color {
        if counted { return MenuView.sitInk }
        return isBack ? Color(white: 0.96) : MenuView.moveInk
    }

    /// The tide: colour rising from the bottom of the card. Sitting overtime:
    /// amber, the longer you sit. Moving: indigo, as the break counts; full
    /// when it counted.
    private var tide: Double {
        if counted { return 1 }
        if isBack { return 1 - Double(creditLeft) / Double(TimerEngine.minMoveSeconds) }
        return Self.overtimeProgress(engine)
    }

    var body: some View {
        content
            .id(motion.mode)            // sit → move crossfades
            .transition(.opacity)
            .frame(width: BreakAlertController.cardSize.width, height: BreakAlertController.cardSize.height)
            .background(
                ZStack(alignment: .bottom) {
                    Self.surface
                    GeometryReader { geo in
                        // A soft top edge, so the tide reads as rising light,
                        // not a band cutting through the text.
                        let h = geo.size.height * tide
                        LinearGradient(stops: [
                            .init(color: accent.opacity(0), location: 0),
                            .init(color: accent.opacity(counted ? 0.34 : 0.24), location: min(1, 56 / max(h, 1))),
                        ], startPoint: .top, endPoint: .bottom)
                            .frame(height: h)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .animation(.spring(response: 0.9, dampingFraction: 0.9), value: tide)
                    .animation(.easeInOut(duration: 0.5), value: counted)
                }
            )
            .clipShape(Self.shape)
            .overlay(Self.shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .environment(\.colorScheme, .dark)
            .scaleEffect(motion.scale)
    }

    private var heroFont: Font {
        switch Self.display {
        case .compressed: return .system(size: 96, weight: .bold).width(.compressed)
        case .serif: return .system(size: 76, weight: .regular, design: .serif)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(eyebrow)
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.8)
                .foregroundColor(accent)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(hero)
                    .font(heroFont)
                    .tracking(Self.display == .serif ? -2 : -1)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.4, dampingFraction: 0.85), value: hero)
                    .foregroundColor(heroInk)
                    .lineLimit(1)
                if let heroUnit {
                    Text(heroUnit)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(heroInk.opacity(0.7))
                }
            }
            .padding(.top, Self.display == .serif ? 0 : -6)
            Text(subtitle)
                .font(.system(size: 13))
                .foregroundColor(Color(white: 0.96).opacity(0.6))
                .padding(.top, Self.display == .serif ? 0 : -6)
            Spacer(minLength: 16)
            if isBack {
                ActionBar(secondary: "Hide", secondaryHelp: "Hide until you sit down (the move time keeps counting)",
                          onSecondary: onHide, picking: .constant(false), onSnooze: nil,
                          primary: "Back to desk", primaryHelp: "Switch to sitting",
                          fill: counted ? Self.sittingColor : Color.white.opacity(0.10),
                          ink: counted ? .white : Color(white: 0.96), onPrimary: onSwitch)
                    .animation(.easeInOut(duration: 0.4), value: counted)
            } else {
                ActionBar(secondary: "Snooze", secondaryHelp: "Sit a bit longer: pick 5, 10 or 15 minutes",
                          onSecondary: nil, picking: $motion.pickingSnooze, onSnooze: onSnooze,
                          primary: "Move now", primaryHelp: "Start the move break",
                          fill: Self.standingColor, ink: Color(red: 0.12, green: 0.06, blue: 0.01),
                          onPrimary: onSwitch)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 24)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Bottom row: a plain-text secondary action on the left, one solid main
/// button on the right. Snooze opens "5 · 10 · 15 min" in place; the main
/// button stays one click away.
private struct ActionBar: View {
    let secondary: String
    let secondaryHelp: String
    let onSecondary: (() -> Void)?
    @Binding var picking: Bool
    let onSnooze: ((Int) -> Void)?
    let primary: String
    let primaryHelp: String
    let fill: Color
    let ink: Color
    let onPrimary: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let quiet = Color(white: 0.96).opacity(0.6)

    var body: some View {
        HStack(spacing: 4) {
            if picking, let onSnooze {
                ForEach(BreakAlertController.snoozeMinutes, id: \.self) { m in
                    textButton("\(m)", help: "Sit \(m) more minutes", ink: Color(white: 0.96)) { onSnooze(m) }
                }
                Text("min").font(.system(size: 13)).foregroundColor(Self.quiet)
            } else {
                textButton(secondary, help: secondaryHelp, ink: Self.quiet) {
                    if let onSecondary { onSecondary() } else {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) {
                            picking = true
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            Button(action: onPrimary) {
                HStack(spacing: 8) {
                    Text(primary)
                    Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold))
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(ink)
                .padding(.horizontal, 20)
                .frame(height: 40)
                .background(Capsule().fill(fill))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(primaryHelp)
        }
        .frame(height: 40)
    }

    private func textButton(_ title: String, help: String, ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(ink)
                .padding(.horizontal, 8)
                .frame(minWidth: 32, minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
