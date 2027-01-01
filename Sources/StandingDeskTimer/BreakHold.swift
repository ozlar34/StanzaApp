import AppKit
import Combine

/// The buttons that need to be held: "Hold to skip" ends a running break, and the
/// snooze times move one. A hold can use the mouse, a key or the Stream Deck key.
/// Every button shows the same hold, on all screens.
final class BreakHold: ObservableObject {
    enum Action: Equatable { case skip, snooze(Int) }
    /// How long the orange takes to drain after letting go early.
    static let drain: TimeInterval = 0.35
    /// The Stream Deck key repeats its message while it is down. Silence means it is up.
    static let beatTimeout: TimeInterval = 0.8

    /// `assist` is VoiceOver, where a press cannot be held. It waits the same time.
    /// `key` is a key of the panel, whose key-up can get lost while ⌘ is down.
    enum Source: Equatable { case pointer, escape, streamDeck, assist, key(UInt16) }

    @Published private(set) var source: Source?
    private(set) var action = Action.skip
    var isHeld: Bool { source != nil }
    var isSnoozing: Bool { isHeld && action != .skip }
    func holds(_ action: Action) -> Bool { isHeld && self.action == action }

    private let allowed: (Action) -> Bool
    private let done: (Action) -> Void
    /// How many seconds an action takes.
    let seconds: (Action) -> TimeInterval
    private var began: TimeInterval = 0
    private var lastLook: TimeInterval = 0
    private var lastBeat: TimeInterval = 0
    private var timer: Timer?
    /// Stands still during sleep.
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var pointerIsDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 == 1 }
    var keyIsDown: (UInt16) -> Bool = { CGEventSource.keyState(.combinedSessionState, key: $0) }

    init(seconds: @escaping (Action) -> TimeInterval = { $0 == .skip ? 3 : 2 },
         allowed: @escaping (Action) -> Bool, done: @escaping (Action) -> Void) {
        self.seconds = seconds
        self.allowed = allowed
        self.done = done
    }

    convenience init(engine: TimerEngine) {
        self.init(seconds: { [weak engine] action in
            let settings = engine?.settings ?? TimerSettings()
            return TimeInterval(action == .skip ? settings.skipHold : settings.snoozeHold)
        }, allowed: { [weak engine] action in
            (action == .skip ? engine?.breakRunning : engine?.canSnooze) == true
        }, done: { [weak engine] action in
            switch action {
            case .skip: engine?.backToDesk()
            case .snooze(let minutes): engine?.snooze(minutes: minutes)
            }
        })
        // The break waits for a finger that is already on a snooze button.
        engine.isBeingSnoozed = { [weak self] in self?.isSnoozing == true }
    }

    /// Repeats of the same press keep the hold alive and never restart it.
    func begin(_ new: Source, _ action: Action = .skip) {
        let now = clock()
        if source == new { lastBeat = now; return }
        guard source == nil, allowed(action) else { return }
        began = now
        lastLook = now
        lastBeat = now
        self.action = action
        source = new
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.look() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func end(_ old: Source) {
        if source == old { cancel() }
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        if source != nil { source = nil }
    }

    /// Letting go can get lost: a screen is unplugged, another app takes the
    /// keyboard, the plugin stops. So look at the button itself, and count only
    /// time in which Stanza could have noticed.
    func look() {
        guard let source else { return }
        let now = clock()
        if now - lastLook > 0.5 { began += now - lastLook }
        lastLook = now
        var up = false
        switch source {
        case .pointer: up = !pointerIsDown()
        case .streamDeck: up = now - lastBeat > Self.beatTimeout
        case .key(let code): up = !keyIsDown(code)
        case .escape, .assist: break
        }
        if up || !allowed(action) { return cancel() }
        guard now - began >= seconds(action) else { return }
        let action = action
        cancel()
        done(action)
    }
}
