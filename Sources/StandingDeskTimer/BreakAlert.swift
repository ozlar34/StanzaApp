import AppKit
import Combine
import SwiftUI

/// The center-screen "time to stand" card. A corner banner is easy to miss in
/// deep work; this card sits in the middle of the screen until you act on it.
/// Shown only when sitting runs out — the up phase may run long on purpose.
final class BreakAlertController {
    private let engine: TimerEngine
    private var panel: NSPanel?
    private var watcher: AnyCancellable?

    static let snoozeSeconds = 300
    private static let size = NSSize(width: 300, height: 150)

    init(engine: TimerEngine) {
        self.engine = engine
        // Close as soon as sitting overtime ends any other way: the hotkey,
        // the Stream Deck key, the popover, the banner, a pause or a snooze.
        // @Published fires in willSet, so read the engine on the next turn.
        watcher = Publishers.CombineLatest(engine.$state, engine.$currentSeconds)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, !self.isSitOvertime else { return }
                self.close()
            }
    }

    private var isSitOvertime: Bool {
        engine.isRunning && engine.state == .sitting && engine.isOvertime
    }

    func show() {
        guard isSitOvertime else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel

        // The screen under the mouse is the one you are looking at.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) }
            ?? NSScreen.main ?? NSScreen.screens.first
        if let visible = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(
                x: visible.midX - Self.size.width / 2,
                y: visible.midY - Self.size.height / 2
            ))
        }
        // No makeKey / activate: the card must never take your typing, so a
        // keystroke mid-sentence cannot press one of its buttons.
        panel.orderFrontRegardless()
    }

    func close() {
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // Shows over full-screen apps and on every Space.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        // Kept out of screen sharing and recordings.
        panel.sharingType = .none

        let view = BreakAlertView(
            engine: engine,
            onUp: { [weak self] in self?.engine.switchNow() },
            onSnooze: { [weak self] in self?.engine.snooze(bySeconds: Self.snoozeSeconds) },
            onDismiss: { [weak self] in self?.close() }
        )
        let host = FirstClickHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: Self.size)
        host.wantsLayer = true
        host.layer?.cornerRadius = 14
        host.layer?.masksToBounds = true
        panel.contentView = host
        return panel
    }
}

/// The card never becomes key, so its buttons must react to the first click
/// instead of spending it on focusing the window.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct BreakAlertView: View {
    @ObservedObject var engine: TimerEngine
    let onUp: () -> Void
    let onSnooze: () -> Void
    let onDismiss: () -> Void

    private static let standingColor = Color(red: 1.0, green: 0.60, blue: 0.20)

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 10) {
                Text("Time to stand & move")
                    .font(.system(size: 17, weight: .semibold))
                Text("Sitting \(engine.formattedTime) over")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                HStack(spacing: 10) {
                    Button(action: onSnooze) {
                        Text("+\(BreakAlertController.snoozeSeconds / 60) min")
                            .frame(width: 90, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help("Sit \(BreakAlertController.snoozeSeconds / 60) more minutes")

                    Button(action: onUp) {
                        Text("I'm up")
                            .fontWeight(.semibold)
                            .foregroundColor(.black)
                            .frame(width: 120, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Self.standingColor))
                    }
                    .buttonStyle(.plain)
                    .help("Switch to standing")
                }
                .padding(.top, 4)
            }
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
            .padding(6)
        }
        .frame(width: 300, height: 150)
        .background(VisualEffectBackground())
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
