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

    static let snoozeSeconds = 300
    static let cardSize = NSSize(width: 360, height: 200)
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
        let over = Double(-engine.currentSeconds)
        return 0.40 + 0.20 * min(1, over / Double(TimerEngine.sitReminderAfter))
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
        // Already up (the 10-minute reminder): just bring it forward again.
        if wasShown && panel.isVisible {
            panel.orderFrontRegardless()
            return
        }

        // Rebuilt on every show so a screen plugged in since then is covered.
        backdrops.forEach { $0.orderOut(nil) }
        backdrops = NSScreen.screens.map(Self.makeBackdrop)
        backdrops.forEach { $0.alphaValue = 0; $0.orderFrontRegardless() }

        // No makeKey / activate: the card must never take your typing, so a
        // keystroke mid-sentence cannot press one of its buttons.
        panel.alphaValue = 0
        motion.settled = reduceMotion  // Reduce Motion: fade only, no scale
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
        if !reduceMotion {
            // Next turn, so SwiftUI first draws the 96% state it springs from.
            DispatchQueue.main.async { [motion] in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                    motion.settled = true
                }
            }
        }
    }

    func close() {
        guard isShown else { return }
        isShown = false
        isEntering = false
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
            onSnooze: { [weak self] in self?.engine.snooze(bySeconds: Self.snoozeSeconds) },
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

/// Drives the card's scale-in: 96% before it settles, 100% after.
final class CardMotion: ObservableObject {
    @Published var settled = true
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
    let onSnooze: () -> Void
    let onDismiss: () -> Void

    static let standingColor = Color(red: 1.0, green: 0.60, blue: 0.20)
    private static let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 14) {
                HStack(spacing: 16) {
                    OvertimeRing(text: engine.formattedTime)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Time to stand")
                            .font(.system(size: 22, weight: .semibold))
                        Text("Stand up and move for \(TimerEngine.standingDuration / 60) min.")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 10) {
                    Button(action: onSnooze) {
                        Text("+\(BreakAlertController.snoozeSeconds / 60) min")
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help("Sit \(BreakAlertController.snoozeSeconds / 60) more minutes")

                    UpButton(action: onUp)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 26)
            .padding(.bottom, 20)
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
        .background(VisualEffectBackground())
        .clipShape(Self.shape)
        .overlay(Self.shape.strokeBorder(Color.white.opacity(0.08)))
        .scaleEffect(motion.settled ? 1 : 0.96)
    }
}

/// Small static amber ring with the overtime counter inside — quiet on purpose.
private struct OvertimeRing: View {
    let text: String

    var body: some View {
        ZStack {
            Circle()
                .stroke(BreakAlertView.standingColor, lineWidth: 5)
            Text(text)
                .font(.system(size: text.count > 6 ? 12 : 14, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(BreakAlertView.standingColor)
        }
        .frame(width: 72, height: 72)
    }
}

/// "I'm up" — the card's one moving part: a slow amber glow that breathes.
private struct UpButton: View {
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow = false

    var body: some View {
        Button(action: action) {
            Text("I'm up")
                .fontWeight(.semibold)
                .foregroundColor(.black)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(RoundedRectangle(cornerRadius: 9).fill(BreakAlertView.standingColor))
                .shadow(color: BreakAlertView.standingColor.opacity(glow ? 0.75 : 0.15),
                        radius: glow ? 10 : 3)
        }
        .buttonStyle(.plain)
        .help("Switch to standing")
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                glow = true
            }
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
