import AppKit
import Combine
import SwiftUI

/// A nonactivating reminder or break timer. The screens behind it stay as they are.
final class BreakAlertController {
    private let engine: TimerEngine
    private let preferences: Preferences
    private var panel: NSPanel?
    private let model = CardModel()
    private var watcher: AnyCancellable?
    private var isShown = false
    private var openings = 0

    static let cardSize = NSSize(width: 468, height: 196)
    static let compactSize = NSSize(width: 344, height: 176)
    /// Room for the shadow around the card.
    private static let shadowInset: CGFloat = 44
    private var size: NSSize {
        let card = model.compact ? Self.compactSize : Self.cardSize
        return NSSize(width: card.width + 2 * Self.shadowInset, height: card.height + 2 * Self.shadowInset)
    }

    init(engine: TimerEngine, preferences: Preferences) {
        self.preferences = preferences
        self.engine = engine
        // Follow every change, whoever made it: hotkey, Stream Deck, panel,
        // sleep or wake. @Published fires in willSet, so read on the next turn.
        watcher = engine.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
        sync()
    }

    private func sync() {
        guard let kind = CardModel.visibleKind(for: engine) else { return close() }
        // A completed break shows no time, so it needs no new picture each second.
        let seconds = max(0, engine.currentSeconds)
        if model.canUndoBreak != engine.canUndoBreak { model.canUndoBreak = engine.canUndoBreak }
        if model.until != engine.deadline { model.until = engine.deadline }
        if model.posture != engine.posture { model.posture = engine.posture }
        let thing = preferences.thingOnCard ? engine.oneThing : OneThing()
        if model.thing != thing { model.thing = thing }
        if !isShown {
            model.compact = preferences.corner
            model.show(kind, seconds: seconds)
            present()
        } else if model.kind != kind {
            model.show(kind, seconds: seconds)
        } else if kind == .onBreak, model.seconds != seconds {
            model.seconds = seconds
        }
    }

    private func present() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.setContentSize(size)
        isShown = true
        openings += 1
        let opening = openings

        // The screen under the mouse is the one you are looking at.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let point = model.compact
                ? NSPoint(x: visible.maxX - size.width + Self.shadowInset - 16,
                          y: visible.maxY - size.height + Self.shadowInset - 16)
                : NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
            panel.setFrameOrigin(point)
        }
        panel.ignoresMouseEvents = true
        panel.contentView?.layoutSubtreeIfNeeded()
        // Ordering the panel without making it key leaves typing in the current app.
        panel.orderFrontRegardless()
        fade(to: 1, duration: 0.48)
        // Don't intercept clicks intended for the application underneath on arrival.
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.08 : 0.26)) { [weak self] in
            guard let self, self.isShown, self.openings == opening else { return }
            panel.ignoresMouseEvents = false
        }
    }

    private func close() {
        guard isShown, let panel else { return }
        isShown = false
        panel.ignoresMouseEvents = true
        fade(to: 0, duration: 0.36) { [weak self] in
            guard let self, !self.isShown, self.panel === panel else { return }
            panel.orderOut(nil)
            panel.contentView = nil
            self.panel = nil
        }
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Core Animation runs the fade, so it stays smooth when the main run loop is busy.
    private func fade(to target: CGFloat, duration: TimeInterval, completion: (() -> Void)? = nil) {
        guard let panel, let view = panel.contentView, let layer = view.layer else {
            completion?()
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(completion)
        // Reverse in flight from the image on screen, not the last target.
        let start = layer.presentation()?.opacity ?? layer.opacity
        view.alphaValue = target
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = start
        fade.toValue = target
        fade.duration = reduceMotion ? 0.16 : duration
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(fade, forKey: "opacity")
        CATransaction.commit()
    }

    private func makePanel() -> NSPanel {
        let panel = CardPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.animationBehavior = .none
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        // The system shadow leaves a dark outline as the content fades out.
        // The card draws its own shadow instead.
        panel.hasShadow = false
        // Shows over full-screen apps and on every Space.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let host = FirstClickHostingView(rootView: BreakCardView(
            model: model,
            onBreak: { [weak self] in
                guard let self, self.engine.isBreakDue else { return }
                self.engine.takeBreak()
            },
            onPosture: { [weak self] in
                guard let self, self.engine.isBreakDue else { return }
                self.engine.switchPosture()
            },
            onSnooze: { [weak self] minutes in self?.engine.snooze(minutes: minutes) },
            onBack: { [weak self] in self?.engine.backToDesk() },
            onClose: { [weak self] in self?.engine.dismiss() },
            onUndo: { [weak self] in self?.engine.undoBreak() },
            onCheck: { [weak self] in self?.engine.checkThing() },
            onUncheck: { [weak self] in self?.engine.uncheckThing() }
        )
        .padding(Self.shadowInset))
        host.frame = NSRect(origin: .zero, size: size)
        host.wantsLayer = true
        // Fade the card and its shadow as one picture.
        host.layer?.allowsGroupOpacity = true
        host.alphaValue = 0
        panel.contentView = host
        return panel
    }
}

/// What the card shows. A copy of the engine's values, so the card keeps its
/// last picture while it fades out.
final class CardModel: ObservableObject {
    enum Kind { case reminder, onBreak }
    @Published private(set) var kind: Kind = .reminder
    @Published var compact = false
    @Published var posture: Posture = .sitting
    @Published var seconds = 0
    /// When the break ends.
    @Published var until: Date?
    @Published var canUndoBreak = false
    @Published var thing = OneThing()

    static func visibleKind(for engine: TimerEngine) -> Kind? {
        switch engine.state {
        case .away: return engine.breakHidden ? nil : .onBreak
        case .desk: return engine.reminderVisible ? .reminder : nil
        case .paused: return nil
        }
    }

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
    let onPosture: () -> Void
    let onSnooze: (_ minutes: Int) -> Void
    let onBack: () -> Void
    let onClose: () -> Void
    var onUndo: () -> Void = {}
    var onCheck: () -> Void = {}
    var onUncheck: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var compact: Bool { model.compact }
    private var size: NSSize { compact ? BreakAlertController.compactSize : BreakAlertController.cardSize }
    private var onABreak: Bool { model.kind == .onBreak }
    private var complete: Bool { onABreak && model.seconds <= 0 }
    private var theme: Theme { .of(scheme, alert: !onABreak) }
    private var next: String? { model.thing.current.map { "Next: " + $0 } }

    private var dialSize: CGFloat { compact ? 88 : 112 }
    /// Words stay left of the dial.
    private var dialRoom: CGFloat { dialSize + (compact ? 18 : 22) }

    private var headline: String {
        complete ? "Break complete" : onABreak ? "On a break" : "Time to move"
    }

    private var prompt: String {
        if complete { return next ?? "Your timer starts when you type or move the mouse." }
        return "Take five minutes to " + (model.posture == .sitting ? "stretch" : "rest") + " your legs."
    }

    var body: some View {
        ZStack(alignment: .leading) {
            content
                .id(headline)
                .transition(swap)
        }
        .animation(.default, value: headline)
        .padding(compact ? 20 : 24)
        .frame(width: size.width, height: size.height, alignment: .leading)
        .foregroundStyle(theme.ink)
        .background(surface.animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.3), value: onABreak))
        .overlay(alignment: .topTrailing) {
            Dial(seconds: model.seconds, onBreak: onABreak, theme: theme, size: dialSize)
                .padding(.top, compact ? 20 : 18).padding(.trailing, compact ? 30 : 34)
        }
        .overlay(alignment: .topTrailing) { closeButton }
    }

    // The shadow belongs to the shape behind the words. A new second on the
    // clock then never draws the shadow again.
    private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let dark = scheme == .dark
        return shape.fill(theme.ground)
            .shadow(color: .black.opacity(dark ? 0.45 : 0.22), radius: 14, y: 8)
            .overlay(shape.strokeBorder(theme.line, lineWidth: 1))
    }

    // Let outgoing text clear before its replacement becomes legible.
    private var swap: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: reduceMotion ? 0.08 : 0.17)
                        .delay(reduceMotion ? 0.04 : 0.09)),
                    removal: .opacity.animation(.easeIn(duration: reduceMotion ? 0.05 : 0.11)))
    }

    @ViewBuilder private var content: some View {
        if complete {
            title
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if onABreak { countdown } else { title }
                Spacer(minLength: 0)
                if onABreak {
                    if let next { Text(next).font(.system(size: 14)).lineLimit(1).padding(.trailing, dialRoom) }
                } else if let thing = model.thing.shown {
                    ThingLabel(text: thing, done: model.thing.current == nil, theme: theme,
                               onCheck: onCheck, onUncheck: onUncheck)
                        .padding(.trailing, dialRoom)
                }
                Spacer(minLength: 0)
                actions
            }
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(headline)
                .font(.system(size: compact ? 22 : 26, weight: .semibold)).tracking(-0.4)
                .accessibilityAddTraits(.isHeader)
            Text(prompt)
                .font(.system(size: 13.5)).foregroundStyle(theme.muted)
                .lineLimit(compact || complete ? 3 : 2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.trailing, dialRoom)
    }

    private var countdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(TimerEngine.until("On a break", model.until))
                .font(.system(size: 13.5)).foregroundStyle(theme.muted).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .padding(.trailing, dialRoom)
            ClockText(seconds: model.seconds, size: compact ? 38 : 44)
        }
    }

    @ViewBuilder private var actions: some View {
        if onABreak {
            HStack(spacing: 6) {
                Button("Back to desk", action: onBack).buttonStyle(CalmButton(theme: theme))
                if model.canUndoBreak {
                    Button("Undo break", action: onUndo).buttonStyle(CalmButton(theme: theme))
                        .help("Restore the previous desk countdown")
                }
                Button("Hide timer", action: onClose).buttonStyle(CalmButton(theme: theme, kind: .plain))
            }
        } else {
            ReminderActions(theme: theme, compact: compact, onSnooze: onSnooze) {
                Button(action: onBreak) {
                    HStack(spacing: 6) {
                        if !compact { PostureIcon.away.panelImage }
                        Text("Break")
                    }
                }
                .buttonStyle(CalmButton(theme: theme, kind: .main))
                .help("Start a 5-minute break")
                Button(model.posture.alternative, action: onPosture)
                    .buttonStyle(CalmButton(theme: theme))
                    .help("Starts a new 25-minute interval")
                    .accessibilityValue("Now " + model.posture.title.lowercased())
                    .accessibilityHint("Starts a new 25-minute interval")
            }
        }
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.muted)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(4)
        .accessibilityLabel(onABreak ? "Hide break timer" : "Dismiss reminder")
        .help(onABreak ? "Hide timer. The break continues in the menu bar." : "Dismiss for this interval. The timer stays overdue.")
        .accessibilityHint(onABreak ? "The break continues in the menu bar." : "No more prompts this interval. The timer stays overdue.")
    }
}
