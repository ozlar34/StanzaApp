import AppKit
import Combine
import SwiftUI

/// Shows the warning as a glass card and the break on the screen you used last. With
/// the corner style both are one small card and no screen is covered.
final class BreakAlertController {
    private let engine: TimerEngine
    private let preferences: Preferences
    let hold: BreakHold
    private(set) var card: CardPanel?
    /// The screen with the words comes first.
    private(set) var screens: [BreakPanel] = []
    private var coveredFrames: [NSRect] = []
    let model = CardModel()
    /// What the covered screens show. It follows the timer only during a break, so a break
    /// that fades out keeps its last picture.
    let screen = CardModel()
    private var watchers: [AnyCancellable] = []
    private var shown: CardModel.Kind?
    private var openings = 0
    private let hangGuard = HangGuard()

    /// The gap between the menu bar and the card.
    private static let gap: CGFloat = 18
    var activeScreen: () -> NSScreen? = { ActiveScreen.current }

    init(engine: TimerEngine, preferences: Preferences, hold: BreakHold? = nil) {
        self.preferences = preferences
        self.engine = engine
        self.hold = hold ?? BreakHold(engine: engine)
        // Follow every change, whoever made it: hotkey, Stream Deck, panel,
        // sleep or wake. @Published fires in willSet, so read on the next turn.
        watchers = [
            engine.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.sync() },
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.screensChanged() },
            // Typing must not reach an app that is hidden behind the break. System
            // dialogs, such as a password prompt, belong to no regular app and keep the keyboard.
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
                .receive(on: DispatchQueue.main).sink { [weak self] note in
                    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    if app?.activationPolicy == .regular { self?.takeKeyboard() }
                }
        ]
        sync()
    }

    // MARK: - Following the timer

    private func sync() {
        guard let kind = CardModel.visibleKind(for: engine) else { return close() }
        update(model, kind)
        if kind == .onBreak { update(screen, kind) }
        if shown == nil { model.compact = preferences.corner }
        guard shown != kind else { return fitCard() }
        let first = shown == nil
        shown = kind
        openings += 1
        if kind == .onBreak && !model.compact {
            closeCard()
            coverScreens()
        } else {
            uncoverScreens()
            showCard(moving: first || card == nil)
        }
    }

    private func update(_ model: CardModel, _ kind: CardModel.Kind) {
        func set<Value: Equatable>(_ path: ReferenceWritableKeyPath<CardModel, Value>, _ value: Value) {
            if model[keyPath: path] != value { model[keyPath: path] = value }
        }
        set(\.kind, kind)
        set(\.total, engine.intervalSeconds)
        set(\.lead, engine.warningSeconds)
        set(\.until, engine.deadline)
        set(\.canUndoBreak, engine.canUndoBreak)
        set(\.isLongBreak, engine.isLongBreak)
        set(\.pendingPosture, engine.pendingPosture)
        set(\.skipNextSwitch, engine.skipNextSwitch)
        set(\.snoozed, engine.snoozed)
        set(\.canSnooze, engine.canSnoozeBreak)
        set(\.snoozes, engine.settings.snoozes)
        set(\.breakLengths, engine.settings.breakLengths)
        set(\.autoBreak, engine.settings.autoBreak)
        set(\.longBreakNext, engine.rhythm.nextBreakIsLong)
        set(\.nextBreakMinutes, engine.rhythm.nextBreakIsLong ? engine.settings.longBreak : engine.settings.shortBreak)
        set(\.postureAfterBreak, engine.postureAfterBreak)
        if let posture = engine.postureCard { set(\.posture, posture) }
        switch kind {
        case .onBreak:
            // A completed break shows no time, so it needs no new drawing each second.
            set(\.seconds, max(0, engine.currentSeconds))
            set(\.wallClock, Date().formatted(date: .omitted, time: .shortened))
            set(\.cue, engine.cue)
        case .reminder:
            // Seconds before the break, and whole minutes after it was due.
            set(\.seconds, engine.currentSeconds > 0 ? engine.currentSeconds : engine.currentSeconds / 60 * 60)
        case .posture: break
        }
    }

    private func close() {
        guard shown != nil else { return }
        shown = nil
        openings += 1
        hold.cancel()
        closeCard()
        uncoverScreens()
    }

    private func screensChanged() {
        guard let shown else { return }
        if shown == .onBreak && !model.compact {
            let frames = NSScreen.screens.map(\.frame)
            guard coveredFrames != frames else { return }
            // A button that disappears with its screen can no longer be let go.
            hold.cancel()
            screens.forEach(Self.remove)
            screens = []
            coverScreens(fading: false)
        } else if let card, !NSScreen.screens.contains(where: { $0.frame.intersects(card.frame) }) {
            placeCard(card)
        }
    }

    // MARK: - The break

    private var actions: CardActions {
        CardActions(
            start: { [weak self] in
                guard let self, self.engine.breakIsNear else { return }
                self.engine.takeBreak()
            },
            length: { [weak self] in self?.engine.setBreak(minutes: $0) },
            close: { [weak self] in self?.engine.dismiss() },
            undo: { [weak self] in self?.engine.undoBreak() },
            toggleSkip: { [weak self] in self?.engine.toggleSkipNextSwitch() },
            keepPosture: { [weak self] in self?.engine.keepPosture() },
            closePosture: { [weak self] in self?.engine.closePostureCard() })
    }

    private func coverScreens(fading: Bool = true) {
        coveredFrames = NSScreen.screens.map(\.frame)
        let others = preferences.otherScreens
        guard let first = activeScreen() ?? NSScreen.screens.first else { return }
        let rest = others == .free ? [] : NSScreen.screens.filter { $0 != first }
        let entrance = fading && !reduceMotion
        screens = ([first] + rest).map { screen in
            let panel = BreakPanel(frame: screen.frame)
            panel.onKey = { [weak self] in self?.key($0) ?? false }
            panel.onKeyboardLost = { [weak self] in self?.hold.end(.escape) }
            let host: NSView = screen == first || others == .same
                ? FirstClickHostingView(rootView: BreakScreen(model: self.screen, hold: hold, size: screen.frame.size, actions: actions, entrance: entrance))
                : FirstClickHostingView(rootView: QuietScreen(model: self.screen, look: others, size: screen.frame.size, entrance: entrance))
            host.frame = NSRect(origin: .zero, size: screen.frame.size)
            host.wantsLayer = true
            host.layer?.allowsGroupOpacity = true
            host.alphaValue = fading ? 0 : 1
            panel.contentView = host
            // A click that was meant for the app underneath must not press a button you cannot see yet.
            if fading { panel.deafUntil = Date().addingTimeInterval(entrance ? 0.9 : 0.26) }
            panel.orderFrontRegardless()
            return panel
        }
        takeKeyboard()
        if fading { fade(screens, to: 1, duration: 0.62) }
        hangGuard.start()
    }

    private func uncoverScreens() {
        guard !screens.isEmpty else { return }
        let old = screens
        screens = []
        hangGuard.stop()
        old.forEach { $0.ignoresMouseEvents = true; $0.givesKeyboardBack = true }
        fade(old, to: 0, duration: 0.36) { old.forEach(Self.remove) }
    }

    private static func remove(_ panel: NSPanel) {
        panel.orderOut(nil)
        panel.contentView = nil
    }

    /// The panel takes the keyboard without making Stanza the active app. When it
    /// leaves the screen, macOS gives the keyboard back to the app you were in.
    func takeKeyboard() {
        screens.first?.makeKey()
    }

    /// Returns true for the keys that mean something during a break. All others stop here.
    private func key(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.type == .keyDown, !event.isARepeat, engine.state == .away, !engine.breakRunning {
            engine.backToDesk()
            return true
        }
        if event.keyCode == 53 {
            if event.type == .keyUp { hold.end(.escape) }
            else if flags.isEmpty && !event.isARepeat { hold.begin(.escape) }
            return true
        }
        if event.type == .keyDown, flags == .command, event.charactersIgnoringModifiers?.lowercased() == "z" {
            engine.undoBreak()
            return true
        }
        return false
    }

    // MARK: - The card

    private func showCard(moving: Bool) {
        let card = self.card ?? makeCard()
        self.card = card
        fitCard()
        if moving { placeCard(card) }
        card.ignoresMouseEvents = true
        // Ordering the panel without making it key leaves typing in the current app.
        card.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0.16 : 0.4
            card.animator().alphaValue = 1
        }
        // Don't intercept clicks intended for the application underneath on arrival.
        let opening = openings
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.08 : 0.26)) { [weak self] in
            guard let self, self.openings == opening, self.card === card else { return }
            card.ignoresMouseEvents = false
        }
    }

    private func closeCard() {
        guard let card else { return }
        self.card = nil
        card.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduceMotion ? 0.16 : 0.3
            card.animator().alphaValue = 0
        }, completionHandler: { Self.remove(card) })
    }

    /// The card is as high as its words. It grows down from where it is.
    private func fitCard() {
        guard let card, let host = card.contentView else { return }
        let size = host.fittingSize
        guard size != card.frame.size else { return }
        card.setFrame(NSRect(x: card.frame.midX - size.width / 2, y: card.frame.maxY - size.height,
                             width: size.width, height: size.height), display: true)
    }

    private func placeCard(_ card: NSPanel) {
        guard let visible = activeScreen()?.visibleFrame else { return }
        let size = card.frame.size, room = Glass.shadowRoom
        card.setFrameOrigin(NSPoint(x: model.compact ? visible.maxX - size.width + room - 14 : visible.midX - size.width / 2,
                                    y: visible.maxY - size.height + room - (model.compact ? 14 : Self.gap)))
    }

    private func makeCard() -> CardPanel {
        let panel = CardPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.animationBehavior = .none
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        // The card draws its own shadow. The system one adds a dark outline.
        panel.hasShadow = false
        // Shows over full-screen apps and on every Space.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.alphaValue = 0
        model.pointed = false // The last card may have closed under the pointer.
        let host = FirstClickHostingView(rootView: CardView(model: model, hold: hold, actions: actions).padding(Glass.shadowRoom))
        panel.contentView = host
        return panel
    }

    // MARK: - Fading

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // Commit once. Each screen's compositor can then sample the same curve at
    // its own refresh rate, even when the main run loop is busy.
    private func fade(_ panels: [BreakPanel], to target: CGFloat, duration: TimeInterval, completion: (() -> Void)? = nil) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(completion)
        for panel in panels {
            guard let view = panel.contentView, let layer = view.layer else { continue }
            // Reverse in flight from the image on screen, not the last target.
            let start = layer.presentation()?.opacity ?? layer.opacity
            view.alphaValue = target
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = start
            fade.toValue = target
            fade.duration = reduceMotion ? 0.16 : duration
            // The default cadence can be lower than an external display's refresh rate.
            if let fps = panel.screen?.maximumFramesPerSecond, fps > 60 {
                fade.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: Float(fps), preferred: Float(fps))
            }
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(fade, forKey: "opacity")
        }
        CATransaction.commit()
    }
}

/// What the card and the break screen show. A copy of the engine's values, so
/// they keep their last picture while they fade out.
final class CardModel: ObservableObject {
    enum Kind { case reminder, onBreak, posture }
    @Published var kind: Kind = .reminder
    @Published var compact = false
    @Published var seconds = 0
    /// The length of the interval in seconds.
    @Published var total = TimerSettings().work * 60
    /// How many seconds before the break the card comes.
    @Published var lead = TimerSettings().warning
    /// When the break ends.
    @Published var until: Date?
    @Published var cue = BreakCue.all[0]
    /// The time of day.
    @Published var wallClock = ""
    @Published var canUndoBreak = false
    @Published var isLongBreak = false
    @Published var longBreakNext = false
    @Published var nextBreakMinutes = TimerSettings().shortBreak
    @Published var postureAfterBreak: Posture?
    /// The position the card after a break asks for.
    @Published var posture = Posture.standing
    /// A break that came by itself can still be moved.
    @Published var canSnooze = false
    @Published var autoBreak = true
    @Published var snoozes = TimerSettings().snoozes
    @Published var breakLengths = TimerSettings().breakLengths
    @Published var snoozed = false
    @Published var pendingPosture: Posture?
    @Published var skipNextSwitch = false
    /// The pointer is on the card.
    @Published var pointed = false

    var nextPostureChange: Posture? {
        kind == .onBreak && !skipNextSwitch ? pendingPosture : nil
    }
    var complete: Bool { seconds <= 0 }
    /// What a finished break says.
    var completeTitle: String { nextPostureChange?.next ?? "Break complete" }
    var tone: Dusk.Tone { complete ? .over : isLongBreak ? .long : .rest }

    static func visibleKind(for engine: TimerEngine) -> Kind? {
        switch engine.state {
        case .away: return engine.breakHidden || engine.breakUncovered ? nil : .onBreak
        case .desk: return engine.reminderVisible ? .reminder : engine.postureCard == nil ? nil : .posture
        case .paused: return nil
        }
    }
}

final class CardPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Covers one screen, with the menu bar. Keys stop here: the app behind it cannot be seen.
final class BreakPanel: NSPanel {
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onKeyboardLost: () -> Void = {}
    /// While it fades out, it no longer asks for the keyboard.
    var givesKeyboardBack = false
    /// Clicks before this moment do nothing. The keys work at once.
    var deafUntil = Date.distantPast

    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setFrame(frame, display: false)
        animationBehavior = .none
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        // Over app windows and the menu bar, under the panel of Stanza.
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        setAccessibilityLabel("Stanza break")
    }

    override var canBecomeKey: Bool { !givesKeyboardBack }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown, .keyUp: _ = onKey(event)
        case .leftMouseDown where Date() < deafUntil: break
        default: super.sendEvent(event)
        }
    }

    /// Command keys come here first.
    override func performKeyEquivalent(with event: NSEvent) -> Bool { onKey(event) }

    override func resignKey() {
        super.resignKey()
        onKeyboardLost()
    }
}

/// These windows need not be key, so their buttons must react to the first click
/// instead of spending it on focusing the window.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
