import AppKit
import Combine
import SwiftUI

/// The center-screen card. A break is due: it fades in for 20 seconds, then
/// leaves by itself. On a break: it stays with the countdown until you are
/// back or close it. It never takes keyboard focus.
final class BreakAlertController {
    private let engine: TimerEngine
    private var panel: NSPanel?
    private let model = CardModel()
    private var watcher: AnyCancellable?
    /// True from present() until close(); a late fade-out checks it so it
    /// never hides a card that was shown again meanwhile.
    private var isShown = false
    /// The running reminder leaves at this time; nil = no reminder.
    private var reminderEnds: Date?
    private var breakCardClosed = false

    static let cardSize = NSSize(width: 496, height: 224)
    static let reminderSeconds: TimeInterval = 20

    init(engine: TimerEngine) {
        self.engine = engine
        // Follow every change, whoever made it: hotkey, Stream Deck, panel,
        // sleep or wake. @Published fires in willSet, so read on the next turn.
        watcher = Publishers.CombineLatest3(engine.$state, engine.$currentSeconds, engine.$isRunning)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
    }

    var isVisible: Bool { isShown }

    /// Desk time just ran out.
    func remind() {
        reminderEnds = Date().addingTimeInterval(Self.reminderSeconds)
        sync()
    }

    private var wanted: CardModel.Kind? {
        switch engine.state {
        case .away: return breakCardClosed || engine.breakWasDetected ? nil : .onBreak
        case .desk: return engine.isOvertime && reminderEnds != nil ? .reminder : nil
        case .paused: return nil
        }
    }

    private func sync() {
        if engine.activeMode == .desk { breakCardClosed = false }
        if !engine.isBreakDue { reminderEnds = nil }
        if let ends = reminderEnds, Date() >= ends, !pointerIsOnCard { reminderEnds = nil }

        guard let kind = wanted else { return close() }
        if !isShown {
            model.show(kind, seconds: engine.currentSeconds)
            present()
        } else if model.kind != kind {
            withAnimation(.easeInOut(duration: reduceMotion ? 0.1 : 0.3)) {
                model.show(kind, seconds: engine.currentSeconds)
            }
        } else {
            model.seconds = engine.currentSeconds
        }
    }

    /// Do not pull the card away from under a click.
    private var pointerIsOnCard: Bool {
        isShown && panel?.frame.contains(NSEvent.mouseLocation) == true
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func dismiss() {
        if engine.state == .away { breakCardClosed = true }
        reminderEnds = nil
        close()
    }

    private func present() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        isShown = true

        // The screen under the mouse is the one you are looking at.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: visible.midX - Self.cardSize.width / 2,
                                         y: visible.midY - Self.cardSize.height / 2))
        }
        // No makeKey / activate: a keystroke must never press a button here.
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        fade(panel, to: 1, duration: 0.28, curve: .easeOut)
    }

    private func close() {
        guard isShown, let panel else { return }
        isShown = false
        fade(panel, to: 0, duration: 0.16, curve: .easeIn) { [weak self] in
            guard let self, !self.isShown else { return }
            panel.orderOut(nil)
        }
    }

    private func fade(_ panel: NSPanel, to alpha: CGFloat, duration: Double,
                      curve: CAMediaTimingFunctionName, done: @escaping () -> Void = {}) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduceMotion ? 0.1 : duration
            ctx.timingFunction = CAMediaTimingFunction(name: curve)
            panel.animator().alphaValue = alpha
        }, completionHandler: done)
    }

    private func makePanel() -> NSPanel {
        let panel = CardPanel(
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

        let host = FirstClickHostingView(rootView: BreakCardView(
            model: model,
            onBreak: { [weak self] in self?.engine.takeBreak() },
            onSnooze: { [weak self] in self?.engine.snooze() },
            onBack: { [weak self] in self?.engine.backToDesk() },
            onClose: { [weak self] in self?.dismiss() }
        ))
        host.frame = NSRect(origin: .zero, size: Self.cardSize)
        panel.contentView = host
        return panel
    }
}

/// What the card shows. A copy of the engine's values, so the card keeps its
/// last picture while it fades out.
final class CardModel: ObservableObject {
    enum Kind { case reminder, onBreak }
    @Published private(set) var kind: Kind = .reminder
    @Published var seconds = 0

    func show(_ kind: Kind, seconds: Int) {
        self.kind = kind
        self.seconds = seconds
    }
}

final class CardPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The card never becomes key, so its buttons must react to the first click
/// instead of spending it on focusing the window.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct BreakCardView: View {
    @ObservedObject var model: CardModel
    let onBreak: () -> Void
    let onSnooze: () -> Void
    let onBack: () -> Void
    let onClose: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    private var theme: Theme { .of(scheme) }
    private var onABreak: Bool { model.kind == .onBreak }
    private var complete: Bool { onABreak && model.seconds <= 0 }

    private var headline: String {
        complete ? "Break complete" : onABreak ? "On a break" : "Time for a break"
    }
    private var detail: String {
        complete ? "Type or move the mouse to return."
            : onABreak ? "Come back when you're ready." : "Step away for 5 minutes."
    }

    /// 0 = the sun stands high, 1 = it has set. It sets as the break runs.
    private var sunset: Double {
        guard onABreak else { return 0 }
        return min(1, max(0, 1 - Double(model.seconds) / Double(TimerEngine.awayDuration)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(headline)
                .font(.custom("Georgia", size: 30))
                .tracking(-0.6)
                .foregroundColor(theme.text)
                .id(headline)
                .transition(.opacity)
            Text(TimerEngine.clock(model.seconds))
                .font(.system(size: 40, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundColor(onABreak ? theme.text : theme.standing)
                .padding(.top, 2)
            Text(detail)
                .font(.system(size: 14))
                .foregroundColor(theme.secondary)
                .padding(.top, 2)
                .id(detail)
                .transition(.opacity)
            Spacer(minLength: 0)
            actions
        }
        .lineLimit(1)
        .padding(.leading, 28)
        .padding(.vertical, 24)
        .frame(width: BreakAlertController.cardSize.width, height: BreakAlertController.cardSize.height,
               alignment: .leading)
        .background {
            BreakLandscape(sunset: reduceMotion ? 0.35 : sunset, twilight: complete)
                .id(complete)
                .transition(.opacity)
        }
        .background(theme.background)
        .overlay(alignment: .topTrailing) { closeButton }
        .clipShape(Self.shape)
        .overlay(Self.shape.strokeBorder(theme.border, lineWidth: 1))
        .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.6), value: complete)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if onABreak {
                Button("Back to desk", action: onBack)
                    .buttonStyle(CardButton(theme: theme, loud: complete))
            } else {
                Button("Take a break", action: onBreak)
                    .buttonStyle(CardButton(theme: theme, loud: true))
                Button("Remind in 5 min", action: onSnooze)
                    .buttonStyle(CardButton(theme: theme, loud: false))
            }
        }
        .transition(.opacity)
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(theme.text)
                .frame(width: 26, height: 26)
                .background(Circle().fill(theme.background.opacity(0.75)))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(4)
        .accessibilityLabel(onABreak ? "Hide break timer" : "Dismiss reminder")
        .help(onABreak ? "Hide. The break goes on in the menu bar." : "Dismiss")
    }
}

private struct CardButton: ButtonStyle {
    let theme: Theme
    let loud: Bool
    /// Spelled out: the `@State` macro needs full Xcode, and the Command Line
    /// Tools are enough to build Stanza.
    private let hovered = State(initialValue: false)

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(loud ? theme.actionText : theme.text)
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(shape.fill(loud ? theme.action : theme.quietFill))
            .overlay(shape.fill(theme.text.opacity(hovered.wrappedValue ? 0.08 : 0)))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(shape)
            .onHover { hovered.wrappedValue = $0 }
    }
}

/// The sun sinks behind the ridge as the break runs; when it is over, the
/// moon is up. The path echoes the ribbon on Stanza's icon. The scene is drawn
/// in a 496 x 206 space at the bottom of the card.
private struct BreakLandscape: View {
    let sunset: Double
    let twilight: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let scene = Scenery.of(scheme, twilight: twilight)
        ZStack(alignment: .bottom) {
            RadialGradient(colors: [scene.horizon, scene.sky], center: UnitPoint(x: 0.824, y: 0.53),
                           startRadius: 22, endRadius: 190)
            ZStack {
                if twilight && scheme == .dark { stars }
                Circle()
                    .fill(LinearGradient(colors: [scene.sunTop, scene.sunBottom], startPoint: .top, endPoint: .bottom))
                    .frame(width: 70, height: 70)
                    .shadow(color: scene.sunBottom.opacity(0.6), radius: 22)
                    .position(x: 407, y: twilight ? 58 : 58 + sunset * 62)
                hills(scene)
            }
            .frame(height: 206)
        }
        // Nothing is drawn behind the text; the scene eases in beside it.
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0.56),
                                     .init(color: .black.opacity(0.12), location: 0.61),
                                     .init(color: .black.opacity(0.80), location: 0.71),
                                     .init(color: .black, location: 0.77)],
                             startPoint: .leading, endPoint: .trailing))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var stars: some View {
        Canvas { context, _ in
            for (x, y, r): (CGFloat, CGFloat, CGFloat) in [
                (337, 76, 1.4), (344, 33, 1), (363, 62, 0.7), (456, 28, 1), (480, 65, 1.3), (460, 82, 0.8)
            ] {
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.8)))
            }
        }
    }

    private func hills(_ scene: Scenery) -> some View {
        Canvas { context, size in
            func hill(_ path: Path, _ color: Color) {
                var ridge = path
                ridge.addLine(to: CGPoint(x: size.width, y: size.height))
                ridge.addLine(to: CGPoint(x: 0, y: size.height))
                ridge.closeSubpath()
                context.fill(ridge, with: .linearGradient(Gradient(colors: [color, scene.foreground]),
                    startPoint: CGPoint(x: 412, y: 102), endPoint: CGPoint(x: 464, y: 239)))
            }

            var far = Path()
            far.move(to: CGPoint(x: 0, y: 100))
            far.addCurve(to: CGPoint(x: 390, y: 115), control1: CGPoint(x: 260, y: 122), control2: CGPoint(x: 318, y: 130))
            far.addCurve(to: CGPoint(x: 496, y: 85), control1: CGPoint(x: 449, y: 101), control2: CGPoint(x: 466, y: 82))
            hill(far, scene.far)

            var middle = Path()
            middle.move(to: CGPoint(x: 0, y: 119))
            middle.addCurve(to: CGPoint(x: 496, y: 142), control1: CGPoint(x: 340, y: 84), control2: CGPoint(x: 346, y: 151))
            hill(middle, scene.middle)

            var near = Path()
            near.move(to: CGPoint(x: 0, y: 170))
            near.addCurve(to: CGPoint(x: 496, y: 102), control1: CGPoint(x: 315, y: 126), control2: CGPoint(x: 401, y: 164))
            hill(near, scene.near)

            var foreground = Path()
            foreground.move(to: CGPoint(x: 0, y: 170))
            foreground.addCurve(to: CGPoint(x: 496, y: 183), control1: CGPoint(x: 316, y: 109), control2: CGPoint(x: 358, y: 190))
            hill(foreground, scene.foreground)

            var trail = Path()
            trail.move(to: CGPoint(x: 409, y: 135))
            trail.addCurve(to: CGPoint(x: 431, y: 159), control1: CGPoint(x: 318, y: 147), control2: CGPoint(x: 415, y: 146))
            trail.addCurve(to: CGPoint(x: 378, y: 206), control1: CGPoint(x: 465, y: 177), control2: CGPoint(x: 378, y: 174))
            trail.addLine(to: CGPoint(x: 340, y: 206))
            trail.addCurve(to: CGPoint(x: 422, y: 160), control1: CGPoint(x: 346, y: 173), control2: CGPoint(x: 454, y: 173))
            trail.addCurve(to: CGPoint(x: 409, y: 135), control1: CGPoint(x: 401, y: 153), control2: CGPoint(x: 307, y: 148))
            context.fill(trail, with: .linearGradient(Gradient(colors: [scene.trailTop, scene.trailBottom]),
                startPoint: CGPoint(x: 409, y: 135), endPoint: CGPoint(x: 383, y: 206)))
        }
    }
}
