import AppKit
import Combine
import SwiftUI

/// The center-screen "time to stand" card. A corner banner is easy to miss in
/// deep work; this card sits in the middle of the screen until you act on it,
/// over a dim backdrop that slowly deepens the longer you keep sitting.
/// Shown only when sitting runs out — the up phase may run long on purpose.
final class BreakAlertController {
    private let engine: TimerEngine
    private var panel: NSPanel?
    private var backdrops: [NSWindow] = []
    private let motion = CardMotion()
    private var watcher: AnyCancellable?
    /// True from show() until close(); animation completions check it so a
    /// late fade-out never hides a card that was shown again meanwhile.
    private var isShown = false
    private var isEntering = false
    private var showCount = 0

    static let snoozeMinutes = [5, 10, 15]
    static let cardSize = NSSize(width: 384, height: 232)
    private static let enterDuration = 0.25
    private static let exitDuration = 0.15

    init(engine: TimerEngine) {
        self.engine = engine
        // Close as soon as sitting overtime ends any other way: the hotkey,
        // the Stream Deck key, the popover, the banner, a pause or a snooze.
        // @Published fires in willSet, so read the engine on the next turn.
        watcher = Publishers.CombineLatest(engine.$state, engine.$currentSeconds)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                guard self.isSitOvertime else { return self.close() }
                if self.isShown && !self.isEntering {
                    self.backdrops.forEach { $0.alphaValue = self.dimLevel }
                }
            }
    }

    private var isSitOvertime: Bool {
        engine.isRunning && engine.state == .sitting && engine.isOvertime
    }

    /// 40% black at 0:00 over, deepening to 60% by the 10-minute reminder.
    private var dimLevel: CGFloat {
        0.40 + 0.20 * BreakAlertView.overtimeProgress(engine)
    }

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func show() {
        guard isSitOvertime else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let wasShown = isShown
        isShown = true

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
        // Already up (the 10-minute reminder): bring it forward with one
        // small bump, so a card you stopped seeing is noticed again.
        if wasShown && panel.isVisible {
            panel.orderFrontRegardless()
            if !reduceMotion { springIn(from: 0.97) }
            return
        }
        motion.pickingSnooze = false

        // Rebuilt on every show so a screen plugged in since then is covered.
        backdrops.forEach { $0.orderOut(nil) }
        backdrops = NSScreen.screens.map(Self.makeBackdrop)
        backdrops.forEach { $0.alphaValue = 0; $0.orderFrontRegardless() }

        // No makeKey / activate: the card must never take your typing, so a
        // keystroke mid-sentence cannot press one of its buttons.
        panel.alphaValue = 0
        motion.isShown = true
        panel.orderFrontRegardless()

        isEntering = true
        showCount += 1
        let thisShow = showCount
        let dim = dimLevel
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = Self.enterDuration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            backdrops.forEach { $0.animator().alphaValue = dim }
        }, completionHandler: { [weak self] in
            // A quick close + re-show starts a new enter; only its own end counts.
            guard let self, self.showCount == thisShow else { return }
            self.isEntering = false
            self.panel?.invalidateShadow()  // the shadow was taken at 96% scale
        })
        if reduceMotion { motion.scale = 1 } else { springIn(from: 0.96) }  // Reduce Motion: fade only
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

    func close() {
        guard isShown else { return }
        isShown = false
        isEntering = false
        motion.isShown = false
        // Standing up lifts the card toward you; snooze or X sinks it away.
        if !reduceMotion {
            let lift = engine.state == .standing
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
            onUp: { [weak self] in self?.engine.switchNow() },
            onSnooze: { [weak self] minutes in self?.engine.snooze(bySeconds: minutes * 60) },
            onDismiss: { [weak self] in self?.close() }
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

/// What the controller tells the card: its scale (enter spring, reminder
/// bump, exit lift/sink), whether it is on screen (the glow runs only then),
/// and whether the snooze choices are open.
final class CardMotion: ObservableObject {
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
    let onUp: () -> Void
    let onSnooze: (_ minutes: Int) -> Void
    let onDismiss: () -> Void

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

    /// After a snooze, or once overtime is long, say how long you have really
    /// been sitting: the countdown alone would hide a snooze chain.
    private var subtitle: String {
        let streak = engine.sittingStreakSeconds
        guard streak >= TimerEngine.sittingDuration + TimerEngine.standingDuration else {
            return "Stand up and move."
        }
        let m = streak / 60
        let text = m < 60 ? "\(m) min" : (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min")
        return "Sitting \(text) straight."
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    OvertimeRing(overSeconds: max(0, -engine.currentSeconds))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Image(systemName: "figure.stand")
                                .font(.system(size: 11, weight: .semibold))
                            Text("UP · \(TimerEngine.standingDuration / 60) MIN")
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(1.5)
                        }
                        .foregroundColor(Self.standingColor)
                        Text("Time to stand")
                            .font(.system(size: 22, weight: .semibold))
                        Text(subtitle)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                ActionRow(picking: $motion.pickingSnooze, glowing: motion.isShown,
                          onUp: onUp, onSnooze: onSnooze)
                    .padding(.top, 18)
                DayBalance(standing: engine.todayStandingSeconds, sitting: engine.todaySittingSeconds)
                    .padding(.top, 16)
            }
            .padding(.horizontal, 22)
            .padding(.top, 24)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Hide (overtime keeps counting)")
            .padding(8)
        }
        .frame(width: BreakAlertController.cardSize.width, height: BreakAlertController.cardSize.height)
        .background(
            ZStack {
                VisualEffectBackground()
                // Warm light from behind the ring; it deepens with overtime.
                RadialGradient(
                    gradient: Gradient(stops: [
                        .init(color: Self.standingColor.opacity(0.20 + 0.12 * Self.overtimeProgress(engine)), location: 0),
                        .init(color: Self.standingColor.opacity(0.05), location: 0.5),
                        .init(color: .clear, location: 0.78),
                    ]),
                    center: UnitPoint(x: 0.16, y: 0.28),
                    startRadius: 0,
                    endRadius: 300
                )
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
}

/// Amber ring with how long you are past your break: "now", then "N / min over".
private struct OvertimeRing: View {
    let overSeconds: Int
    private static let ink = Color(red: 1.0, green: 0.70, blue: 0.34)

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.24))
            Circle()
                .strokeBorder(
                    LinearGradient(colors: [Color(red: 1.0, green: 0.74, blue: 0.40),
                                            BreakAlertView.standingColor,
                                            Color(red: 0.88, green: 0.46, blue: 0.08)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 5.5)
                .shadow(color: BreakAlertView.standingColor.opacity(0.35), radius: 10)
            if overSeconds < 60 {
                Text("now")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundColor(Self.ink)
            } else {
                VStack(spacing: 1) {
                    Text("\(overSeconds / 60)")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundColor(Self.ink)
                    Text("min over")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(BreakAlertView.standingColor.opacity(0.85))
                }
                .frame(width: 58)
            }
        }
        .frame(width: 76, height: 76)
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
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86)) {
                            picking = true
                        }
                    } label: {
                        Text("Snooze")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.primary.opacity(0.88))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Self.pill.fill(Color.white.opacity(0.08)))
                            .overlay(Self.pill.strokeBorder(Color.white.opacity(0.08)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Sit a bit longer: pick 5, 10 or 15 minutes")
                    .transition(.opacity)
                }
            }
            .frame(width: picking ? 184 : 116)

            UpButton(glowing: glowing, action: onUp)
        }
        .frame(height: 38)
    }
}

/// "I'm up" — the card's one moving part: a slow amber glow that breathes,
/// only while the card is on screen.
private struct UpButton: View {
    let glowing: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow = false

    var body: some View {
        Button(action: action) {
            Text("I'm up")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color(red: 0.08, green: 0.04, blue: 0.01))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(
                    LinearGradient(colors: [Color(red: 1.0, green: 0.65, blue: 0.25),
                                            Color(red: 1.0, green: 0.57, blue: 0.14)],
                                   startPoint: .top, endPoint: .bottom)))
                .shadow(color: BreakAlertView.standingColor.opacity(glow ? 0.75 : 0.15),
                        radius: glow ? 10 : 3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Switch to standing")
        .onAppear { setGlow(glowing) }
        .onChange(of: glowing) { setGlow($0) }
    }

    private func setGlow(_ on: Bool) {
        if on && !reduceMotion {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { glow = true }
        } else {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { glow = false }  // also stops the repeat
        }
    }
}

/// Today's up vs sitting time as one bar. The faint amber part is the break
/// you are about to take; the tick marks the goal of 5 up in every 30 minutes.
private struct DayBalance: View {
    let standing: Int
    let sitting: Int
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
                let next = TimerEngine.standingDuration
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
