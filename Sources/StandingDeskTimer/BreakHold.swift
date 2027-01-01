import AppKit
import Combine

/// "Hold to skip". The one way back to the desk while a break runs: three
/// seconds without letting go, with the mouse, Escape or the Stream Deck key.
/// Every button shows the same hold, on all screens.
final class BreakHold: ObservableObject {
    static let seconds: TimeInterval = 3
    /// How long the orange takes to drain after letting go early.
    static let drain: TimeInterval = 0.35
    /// The Stream Deck key repeats its message while it is down. Silence means it is up.
    static let beatTimeout: TimeInterval = 0.8

    /// `assist` is VoiceOver, where a press cannot be held. It waits the same three seconds.
    enum Source { case pointer, escape, streamDeck, assist }

    @Published private(set) var source: Source?
    var isHeld: Bool { source != nil }

    private let allowed: () -> Bool
    private let done: () -> Void
    private var began: TimeInterval = 0
    private var lastLook: TimeInterval = 0
    private var lastBeat: TimeInterval = 0
    private var timer: Timer?
    /// Stands still during sleep.
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var pointerIsDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 == 1 }

    init(allowed: @escaping () -> Bool, done: @escaping () -> Void) {
        self.allowed = allowed
        self.done = done
    }

    convenience init(engine: TimerEngine) {
        self.init(allowed: { [weak engine] in engine?.breakRunning == true },
                  done: { [weak engine] in engine?.backToDesk() })
    }

    /// Repeats of the same press keep the hold alive and never restart it.
    func begin(_ new: Source) {
        let now = clock()
        if source == new { lastBeat = now; return }
        guard source == nil, allowed() else { return }
        began = now
        lastLook = now
        lastBeat = now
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
        if !allowed() || (source == .pointer && !pointerIsDown())
            || (source == .streamDeck && now - lastBeat > Self.beatTimeout) {
            return cancel()
        }
        guard now - began >= Self.seconds else { return }
        cancel()
        done()
    }
}
