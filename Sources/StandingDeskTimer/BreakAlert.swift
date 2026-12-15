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
    static let cardSize = NSSize(width: 496, height: 206)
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
    private static let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    private static let paper = Color(red: 1, green: 0.97, blue: 0.91)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 0 when sitting overtime starts, 1 at the 10-minute reminder.
    static func overtimeProgress(_ engine: TimerEngine) -> Double {
        min(1, Double(max(0, -engine.currentSeconds)) / Double(TimerEngine.sitReminderAfter))
    }

    /// "4:05" style.
    static func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    // The engine clears credit immediately on Back to desk. Hold the last
    // reading through the panel's fade so the sunrise doesn't flash back.
    private struct Credit: Equatable {
        let counted: Bool
        let secondsLeft: Int
    }
    @State private var lastCredit = Credit(counted: false, secondsLeft: TimerEngine.minMoveSeconds)
    private var credit: Credit {
        guard engine.activeMode == .standing else { return lastCredit }
        return Credit(counted: engine.breakCredited,
                      secondsLeft: max(0, TimerEngine.minMoveSeconds - engine.moveAwaySeconds))
    }

    private var moving: Bool { motion.mode == .standing }
    private var counted: Bool { moving && credit.counted }
    private var creditLeft: Int { credit.secondsLeft }
    private var overMinutes: Int { max(0, -motion.seconds / 60) }

    private var progress: Double {
        moving ? 1 - Double(creditLeft) / Double(TimerEngine.minMoveSeconds) : 0
    }

    private var sittingDetail: String {
        let streak = engine.sittingStreakSeconds
        if streak <= TimerEngine.cleanSitLimit {
            let remaining = TimerEngine.cleanSitLimit - streak
            if remaining == 0 { return "Move now to stay clean." }
            let left = (remaining + 59) / 60
            return "Move within \(left) min to stay clean."
        }
        let m = streak / 60
        let text = m < 60 ? "\(m) min" : (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min")
        return "Sitting \(text) straight."
    }

    private var headline: Text {
        if counted { return Text("Break ") + Text("counted.").italic().foregroundColor(MenuView.sitInk) }
        if moving { return Text("Keep ") + Text("moving.").italic().foregroundColor(MenuView.moveInk) }
        return Text("Time to ") + Text("move.").italic().foregroundColor(MenuView.moveInk)
    }

    @ViewBuilder private var detail: some View {
        if counted {
            Text("Head back when you like.")
        } else if moving {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("Step away for")
                Text(Self.clock(creditLeft))
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(Self.paper)
                    .accessibilityLabel("\(creditLeft) seconds")
                Text("to make it count.")
            }
        } else {
            HStack(spacing: 6) {
                if overMinutes > 0 {
                    Text("\(overMinutes) min over")
                        .fontWeight(.semibold)
                        .foregroundColor(MenuView.moveInk)
                    Text("·").accessibilityHidden(true)
                }
                Text(sittingDetail)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                headline
                    .font(.custom("Georgia", size: 41))
                    .tracking(-1.25)
                    .foregroundColor(Self.paper)
                    .padding(.leading, -1)
                detail
                    .font(.system(size: 14))
                    .foregroundColor(Self.paper.opacity(0.82))
                    .frame(height: 26)
                    .accessibilityElement(children: .combine)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.84)
            .frame(width: 304, alignment: .leading)
            .id(motion.mode)
            .id(counted)
            .transition(.opacity)

            Spacer()
            actions
        }
        .padding(.leading, 32)
        .padding(.vertical, 32)
        .frame(width: BreakAlertController.cardSize.width, height: BreakAlertController.cardSize.height,
               alignment: .leading)
        .background {
            BreakLandscape(progress: progress, counted: counted)
                .id(counted)
                .transition(.opacity)
        }
        .background(BreakLandscape.ink)
        .clipShape(Self.shape)
        .overlay(Self.shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .animation(reduceMotion ? nil : .timingCurve(0.22, 0.7, 0.25, 1, duration: 0.45), value: counted)
        .environment(\.colorScheme, .dark)
        .scaleEffect(motion.scale)
        .onAppear { lastCredit = credit }
        .onChange(of: credit) { lastCredit = $0 }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button(action: onSwitch) {
                Text(moving ? "Back to desk" : "Move now")
                    .fontWeight(.semibold)
                    .frame(width: 112)
            }
            .buttonStyle(BreakButton(fill: counted ? MenuView.sitInk : moving ? nil : Self.standingColor))
            .help(moving ? "Switch to sitting" : "Start the move break")

            if moving {
                Button("Hide", action: onHide)
                    .buttonStyle(BreakButton(quiet: true))
                    .help("Hide until you sit down. The move timer keeps running.")
            } else if motion.pickingSnooze {
                HStack(spacing: 4) {
                    ForEach(BreakAlertController.snoozeMinutes, id: \.self) { minutes in
                        Button("\(minutes)m") { onSnooze(minutes) }
                            .buttonStyle(BreakButton())
                            .accessibilityLabel("Snooze for \(minutes) minutes")
                    }
                }
            } else {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                        motion.pickingSnooze = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Snooze")
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }
                }
                .buttonStyle(BreakButton(quiet: true))
                .help("Sit a bit longer. Pick 5, 10 or 15 minutes.")
            }
        }
        .frame(height: 44)
    }
}

private struct BreakButton: ButtonStyle {
    var fill: Color?
    var quiet = false
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        configuration.label
            .font(.system(size: 15, weight: fill == nil ? .medium : .semibold))
            .foregroundColor(fill == nil ? .white.opacity(quiet ? 0.76 : 0.92) : Color(white: 0.085))
            .padding(.horizontal, quiet ? 14 : 8)
            .frame(minWidth: 44, minHeight: 44)
            .background(shape.fill(fill ?? .white.opacity(quiet ? 0 : 0.09)))
            .overlay(shape.fill(.white.opacity(hovered ? 0.11 : 0)))
            .brightness(configuration.isPressed ? -0.15 : 0)
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}

/// The sun clears the ridge as time away accumulates. The path echoes
/// the ribbon on Stanza's icon. Coordinates are in the card's point space.
private struct BreakLandscape: View {
    let progress: Double
    let counted: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let ink = Color(red: 0.065, green: 0.074, blue: 0.135)

    private var sky: [Color] {
        counted
            ? [Color(red: 0.49, green: 0.65, blue: 1), Color(red: 0.22, green: 0.27, blue: 0.55), Self.ink]
            : [Color(red: 1, green: 0.68, blue: 0.29),
               Color(red: 0.61, green: 0.27, blue: 0.21),
               Color(red: 0.22, green: 0.14, blue: 0.21), Self.ink]
    }

    var body: some View {
        ZStack {
            RadialGradient(colors: sky, center: UnitPoint(x: 0.824, y: 0.53), startRadius: 22, endRadius: 205)
            Canvas { context, _ in
                if counted {
                    for (x, y, radius): (CGFloat, CGFloat, CGFloat) in [
                        (311, 54, 1), (337, 76, 1.4), (344, 33, 1), (363, 62, 0.7),
                        (456, 28, 1), (480, 65, 1.3), (460, 82, 0.8), (327, 16, 0.6)
                    ] {
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)),
                                     with: .color(.white.opacity(0.8)))
                    }
                } else {
                    for (x, y, span): (CGFloat, CGFloat, CGFloat) in [(329, 66, 7), (347, 52, 5)] {
                        var wings = Path()
                        wings.move(to: CGPoint(x: x - span, y: y - 2))
                        wings.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - 2, y: y - 3))
                        wings.addQuadCurve(to: CGPoint(x: x + span, y: y - 4), control: CGPoint(x: x + 1, y: y - 4))
                        context.stroke(wings, with: .color(MenuView.moveInk), lineWidth: 1.3)
                    }
                }
            }
            Circle()
                .fill(LinearGradient(colors: counted ? [.white, Color(red: 0.82, green: 0.88, blue: 1)] :
                                      [Color(red: 1, green: 0.96, blue: 0.75), MenuView.moveColor],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 78, height: 78)
                .shadow(color: (counted ? MenuView.sitInk : MenuView.moveColor).opacity(0.55), radius: 25)
                .position(x: 407, y: 106 - progress * 49)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.75), value: progress)

            Canvas { context, size in
                func hill(_ path: Path, _ color: Color) {
                    var ridge = path
                    ridge.addLine(to: CGPoint(x: size.width, y: size.height))
                    ridge.addLine(to: CGPoint(x: 0, y: size.height))
                    ridge.closeSubpath()
                    context.fill(ridge, with: .linearGradient(Gradient(colors: [color, Self.ink]),
                        startPoint: CGPoint(x: 412, y: 102), endPoint: CGPoint(x: 464, y: 239)))
                }

                var far = Path()
                far.move(to: CGPoint(x: 0, y: 100))
                far.addCurve(to: CGPoint(x: 390, y: 115), control1: CGPoint(x: 260, y: 122), control2: CGPoint(x: 318, y: 130))
                far.addCurve(to: CGPoint(x: 496, y: 85), control1: CGPoint(x: 449, y: 101), control2: CGPoint(x: 466, y: 82))
                hill(far, counted ? Color(red: 0.27, green: 0.32, blue: 0.64) : Color(red: 0.82, green: 0.37, blue: 0.22))

                var middle = Path()
                middle.move(to: CGPoint(x: 0, y: 119))
                middle.addCurve(to: CGPoint(x: 496, y: 142), control1: CGPoint(x: 340, y: 84), control2: CGPoint(x: 346, y: 151))
                hill(middle, counted ? Color(red: 0.18, green: 0.21, blue: 0.45) : Color(red: 0.50, green: 0.22, blue: 0.24))

                var near = Path()
                near.move(to: CGPoint(x: 0, y: 170))
                near.addCurve(to: CGPoint(x: 496, y: 102), control1: CGPoint(x: 315, y: 126), control2: CGPoint(x: 401, y: 164))
                hill(near, counted ? Color(red: 0.11, green: 0.13, blue: 0.32) : Color(red: 0.31, green: 0.16, blue: 0.24))

                var foreground = Path()
                foreground.move(to: CGPoint(x: 0, y: 170))
                foreground.addCurve(to: CGPoint(x: 496, y: 183), control1: CGPoint(x: 316, y: 109), control2: CGPoint(x: 358, y: 190))
                hill(foreground, Self.ink)

                var trail = Path()
                trail.move(to: CGPoint(x: 409, y: 135))
                trail.addCurve(to: CGPoint(x: 431, y: 159), control1: CGPoint(x: 318, y: 147), control2: CGPoint(x: 415, y: 146))
                trail.addCurve(to: CGPoint(x: 378, y: 206), control1: CGPoint(x: 465, y: 177), control2: CGPoint(x: 378, y: 174))
                trail.addLine(to: CGPoint(x: 340, y: 206))
                trail.addCurve(to: CGPoint(x: 422, y: 160), control1: CGPoint(x: 346, y: 173), control2: CGPoint(x: 454, y: 173))
                trail.addCurve(to: CGPoint(x: 409, y: 135), control1: CGPoint(x: 401, y: 153), control2: CGPoint(x: 307, y: 148))
                context.fill(trail, with: .linearGradient(Gradient(colors: counted ? [.white, MenuView.sitColor] :
                    [Color(red: 1, green: 0.84, blue: 0.49), MenuView.moveColor]),
                    startPoint: CGPoint(x: 409, y: 135), endPoint: CGPoint(x: 383, y: 206)))
            }
            LinearGradient(stops: [.init(color: Self.ink, location: 0.48), .init(color: Self.ink.opacity(0.83), location: 0.58),
                                   .init(color: Self.ink.opacity(0), location: 0.735)], startPoint: .leading, endPoint: .trailing)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
