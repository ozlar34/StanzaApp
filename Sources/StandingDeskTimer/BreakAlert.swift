import AppKit
import Combine
import SwiftUI

/// A nonactivating reminder or break timer, with a click-through dim behind it.
final class BreakAlertController {
    private let engine: TimerEngine
    private let preferences: Preferences
    private var panel: NSPanel?
    private(set) var backdrops: [NSWindow] = []
    private let model = CardModel()
    private var watcher: AnyCancellable?
    private var prefsWatcher: AnyCancellable?
    private var screenWatcher: AnyCancellable?
    private var isShown = false
    private var openings = 0

    static let cardSize = NSSize(width: 284, height: 380)
    static let compactSize = NSSize(width: 236, height: 316)
    /// Room for the shadow around the card.
    private static let shadowInset: CGFloat = 44
    private var size: NSSize {
        let card = model.compact ? Self.compactSize : Self.cardSize
        return NSSize(width: card.width + 2 * Self.shadowInset, height: card.height + 2 * Self.shadowInset)
    }
    var dimLevel: CGFloat { model.kind == .onBreak ? 0.24 : 0.34 }

    init(engine: TimerEngine, preferences: Preferences) {
        self.preferences = preferences
        self.engine = engine
        // Follow every change, whoever made it: hotkey, Stream Deck, panel,
        // sleep or wake. @Published fires in willSet, so read on the next turn.
        watcher = engine.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
        prefsWatcher = preferences.$thingOnCard.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
        screenWatcher = NotificationCenter.default
            .publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncBackdrops() }
        sync()
    }

    private func sync() {
        guard let kind = CardModel.visibleKind(for: engine) else { return close() }
        // A completed break shows no time, and a due reminder shows 00:00 for the first
        // minute, so avoid redrawing the card on seconds where the image doesn't change.
        let seconds: Int
        switch kind {
        case .onBreak:
            seconds = max(0, engine.currentSeconds)
        case .reminder:
            seconds = engine.currentSeconds > -60 ? max(0, engine.currentSeconds) : engine.currentSeconds
        }
        if model.canUndoBreak != engine.canUndoBreak { model.canUndoBreak = engine.canUndoBreak }
        if model.total != engine.intervalSeconds { model.total = engine.intervalSeconds }
        if model.until != engine.deadline { model.until = engine.deadline }
        if model.posture != engine.posture { model.posture = engine.posture }
        if model.isLongBreak != engine.isLongBreak { model.isLongBreak = engine.isLongBreak }
        if model.pendingPosture != engine.pendingPosture { model.pendingPosture = engine.pendingPosture }
        if model.skipNextSwitch != engine.skipNextSwitch { model.skipNextSwitch = engine.skipNextSwitch }
        let thing = preferences.thingOnCard ? engine.oneThing : OneThing()
        if model.thing != thing { model.thing = thing }
        if !isShown {
            model.compact = preferences.corner
            model.show(kind, seconds: seconds)
            present()
        } else if model.kind != kind {
            model.show(kind, seconds: seconds)
            fade(cardTo: 1, dimTo: dimLevel, duration: 0.40)
        } else if model.seconds != seconds {
            model.seconds = seconds
        }
    }

    private func syncBackdrops() {
        guard isShown, !model.compact else { return }
        let frames = NSScreen.screens.map(\.frame)
        guard backdrops.map(\.frame) != frames else { return }
        backdrops.forEach { $0.orderOut(nil) }
        backdrops = NSScreen.screens.map(Self.makeBackdrop)
        for backdrop in backdrops {
            backdrop.contentView?.alphaValue = dimLevel
            backdrop.orderFrontRegardless()
        }
        panel?.orderFrontRegardless()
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
        let frames = model.compact ? [] : NSScreen.screens.map(\.frame)
        if backdrops.map(\.frame) != frames {
            backdrops.forEach { $0.orderOut(nil) }
            backdrops = model.compact ? [] : NSScreen.screens.map(Self.makeBackdrop)
            for backdrop in backdrops {
                backdrop.orderFrontRegardless()
            }
        }
        panel.contentView?.layoutSubtreeIfNeeded()
        // Ordering the panel without making it key leaves typing in the current app.
        panel.orderFrontRegardless()
        fade(cardTo: 1, dimTo: dimLevel, duration: 0.62)
        // Don't intercept clicks intended for the application underneath on arrival.
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.08 : 0.26)) { [weak self] in
            guard let self, self.isShown, self.openings == opening else { return }
            panel.ignoresMouseEvents = false
        }
    }

    private func close() {
        guard isShown, let panel else { return }
        isShown = false
        let closing = openings
        panel.ignoresMouseEvents = true
        fade(cardTo: 0, dimTo: 0, duration: 0.36) { [weak self] in
            guard let self, !self.isShown, self.openings == closing, self.panel === panel else { return }
            panel.orderOut(nil)
            panel.contentView = nil
            self.panel = nil
            self.backdrops.forEach { $0.orderOut(nil) }
            self.backdrops.removeAll()
        }
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // Commit once. Each screen's compositor can then sample the same curve at
    // its own refresh rate, even when the main run loop is busy.
    private func fade(cardTo cardAlpha: CGFloat, dimTo dimAlpha: CGFloat, duration: TimeInterval,
                      completion: (() -> Void)? = nil) {
        let duration = reduceMotion ? 0.16 : duration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(completion)
        func animate(_ window: NSWindow, to target: CGFloat, over seconds: TimeInterval) {
            guard let view = window.contentView, let layer = view.layer else { return }
            // Reverse in flight from the image on screen, not the last target.
            let start = layer.presentation()?.opacity ?? layer.opacity
            view.alphaValue = target
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = start
            fade.toValue = target
            fade.duration = seconds
            // The default cadence can be lower than an external display's refresh rate.
            if let fps = window.screen?.maximumFramesPerSecond, fps > 60 {
                fade.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: Float(fps), preferred: Float(fps))
            }
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(fade, forKey: "opacity")
        }
        // Let the card come into focus just ahead of the surrounding dim.
        if let panel { animate(panel, to: cardAlpha, over: min(duration, 0.48)) }
        for backdrop in backdrops { animate(backdrop, to: dimAlpha, over: duration) }
        CATransaction.commit()
    }

    /// Black, click-through, never key: typing still reaches the app below.
    private static func makeBackdrop(for screen: NSScreen) -> NSWindow {
        let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.setFrame(screen.frame, display: false)
        w.animationBehavior = .none
        w.backgroundColor = .clear
        let shade = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        shade.wantsLayer = true
        shade.layer?.backgroundColor = NSColor.black.cgColor
        shade.alphaValue = 0
        w.contentView = shade
        w.isOpaque = false
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        // Over app windows, under the card (.statusBar) and the menu bar.
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        w.sharingType = .none
        return w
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
            onSnooze: { [weak self] minutes in self?.engine.snooze(minutes: minutes) },
            onLength: { [weak self] minutes in self?.engine.setBreak(minutes: minutes) },
            onBack: { [weak self] in self?.engine.backToDesk() },
            onClose: { [weak self] in self?.engine.dismiss() },
            onUndo: { [weak self] in self?.engine.undoBreak() },
            onCheck: { [weak self] in self?.engine.checkThing() },
            onUncheck: { [weak self] in self?.engine.uncheckThing() },
            onToggleSkip: { [weak self] in self?.engine.toggleSkipNextSwitch() }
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
    /// The length of the break in seconds.
    @Published var total = TimerEngine.awayDuration
    /// When the break ends.
    @Published var until: Date?
    @Published var canUndoBreak = false
    @Published var isLongBreak = false
    @Published var pendingPosture: Posture?
    @Published var skipNextSwitch = false
    @Published var thing = OneThing()

    var nextPostureChange: Posture? {
        guard kind == .onBreak, !skipNextSwitch else { return nil }
        return pendingPosture
    }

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
    let onSnooze: (_ minutes: Int) -> Void
    var onLength: (_ minutes: Int) -> Void = { _ in }
    let onBack: () -> Void
    let onClose: () -> Void
    var onUndo: () -> Void = {}
    var onCheck: () -> Void = {}
    var onUncheck: () -> Void = {}
    var onToggleSkip: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var compact: Bool { model.compact }
    private var size: NSSize { compact ? BreakAlertController.compactSize : BreakAlertController.cardSize }
    private var onABreak: Bool { model.kind == .onBreak }
    private var complete: Bool { onABreak && model.seconds <= 0 }
    private var theme: Theme { .of(scheme, alert: !onABreak) }
    private var next: String? { model.thing.current.map { "Next: " + $0 } }
    private var hasSwitchBanner: Bool { onABreak && !complete && model.pendingPosture != nil }

    private var headline: String {
        if complete {
            if let change = model.nextPostureChange {
                return change == .standing ? "Stand up next" : "Sit down next"
            }
            return "Break complete"
        }
        return onABreak ? (model.isLongBreak ? "Long break" : "On a break") : "Time to move"
    }

    var body: some View {
        ZStack {
            content
                .id(headline)
                .transition(swap)
        }
        .animation(.default, value: headline)
        .padding(compact ? 15 : 18)
        .frame(width: size.width, height: size.height)
        .foregroundStyle(theme.ink)
        .background(surface.animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.3), value: onABreak))
        .overlay(alignment: .topTrailing) { closeButton }
    }

    // The shadow belongs to the shape behind the words. A new second on the
    // clock then never draws the shadow again.
    private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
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

    private var hasThingText: Bool {
        onABreak ? next != nil : model.thing.shown != nil
    }

    private var ringSize: CGFloat {
        if compact {
            if hasSwitchBanner { return hasThingText ? 96 : 108 }
            return hasThingText && !complete ? 112 : 124
        }
        if complete { return model.pendingPosture != nil ? 160 : 176 }
        if hasSwitchBanner { return hasThingText ? 116 : 128 }
        return 152
    }

    private var content: some View {
        VStack(spacing: 0) {
            if onABreak && !complete {
                HStack(spacing: 5) {
                    if model.isLongBreak { TomatoMark(size: 13, theme: theme) }
                    Text(TimerEngine.until(headline, model.until))
                }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(theme.muted)
                .accessibilityAddTraits(.isHeader)
            } else {
                Text(headline)
                    .font(.system(size: compact ? 18 : 21, weight: .semibold)).tracking(-0.4)
                    .foregroundStyle(complete && model.nextPostureChange != nil ? theme.accent : theme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            if complete {
                Text("Type or move the mouse to start.")
                    .font(.system(size: 13)).foregroundStyle(theme.muted).padding(.top, 3)
            }
            Spacer(minLength: 4)
            RingClock(seconds: model.seconds, total: onABreak ? model.total : TimerEngine.deskDuration,
                      onBreak: onABreak, theme: theme, size: ringSize)
            Spacer(minLength: 4)
            if onABreak {
                if complete, let pending = model.pendingPosture {
                    let current = pending.opposite
                    Button(model.skipNextSwitch
                           ? (pending == .standing ? "Stand up next instead" : "Sit down next instead")
                           : "Stay \(current.title.lowercased()) instead",
                           action: onToggleSkip)
                        .buttonStyle(CalmButton(theme: theme, kind: .plain))
                } else {
                    VStack(spacing: 6) {
                        if let pending = model.pendingPosture {
                            PostureSwitchBanner(target: pending, skipped: model.skipNextSwitch,
                                                compact: compact, theme: theme, onToggle: onToggleSkip)
                        }
                        if let next {
                            Text(next)
                                .font(.system(size: compact ? 12.5 : 13.5))
                                .multilineTextAlignment(.center)
                                .lineLimit(hasSwitchBanner ? 1 : 2).truncationMode(.tail)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } else if let thing = model.thing.shown {
                ThingLabel(text: thing, done: model.thing.current == nil, theme: theme,
                           onCheck: onCheck, onUncheck: onUncheck)
            }
            Spacer(minLength: 4)
            if !complete { actions }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: compact ? 7 : 10) {
            if onABreak {
                HStack(spacing: 8) {
                    Button("Back to desk", action: onBack).buttonStyle(CalmButton(theme: theme, wide: true))
                    if model.canUndoBreak {
                        Button("Undo", action: onUndo).buttonStyle(CalmButton(theme: theme, wide: true))
                            .accessibilityLabel("Undo break").help("Restore the previous desk countdown")
                    }
                }
                MinuteRow(title: "Break for", minutes: TimerEngine.breakMinutes, selected: model.total / 60, theme: theme,
                          allowed: { model.seconds + $0 * 60 - model.total > 0 }, action: onLength)
            } else {
                Button(action: onBreak) {
                    HStack(spacing: 6) {
                        PostureIcon.away.panelImage
                        Text("Break")
                    }
                }
                .buttonStyle(CalmButton(theme: theme, kind: .main, wide: true))
                .help("Start a 5-minute break. You can then make it 2 or 15.")
                MinuteRow(title: "Snooze for", minutes: TimerEngine.snoozeMinutes, theme: theme, action: onSnooze)
            }
        }
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.muted)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(3)
        .accessibilityLabel(onABreak ? "Hide break timer" : "Dismiss reminder")
        .help(onABreak ? "Hide timer. The break continues in the menu bar." : "Dismiss for this interval. The timer stays overdue.")
        .accessibilityHint(onABreak ? "The break continues in the menu bar." : "No more prompts this interval. The timer stays overdue.")
    }
}

/// Calm notice shown during a break when the next session changes posture.
struct PostureSwitchBanner: View {
    let target: Posture
    let skipped: Bool
    var compact = false
    let theme: Theme
    let onToggle: () -> Void

    var body: some View {
        let current = target.opposite
        HStack(spacing: 6) {
            if !skipped {
                target.icon.smallImage
                    .foregroundStyle(theme.accent)
            }
            Text(skipped
                 ? "Staying \(current.title.lowercased())"
                 : (target == .standing ? "Stand up next" : "Sit down next"))
                .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold))
                .foregroundStyle(skipped ? theme.muted : theme.accent)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button(skipped ? "Undo" : "Stay \(current.title.lowercased())", action: onToggle)
                .buttonStyle(.plain)
                .font(.system(size: compact ? 11 : 11.5, weight: .medium))
                .foregroundStyle(theme.muted)
                .underline()
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 8 : 10)
        .padding(.vertical, compact ? 6 : 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.accent.opacity(0.11))
        )
    }
}
