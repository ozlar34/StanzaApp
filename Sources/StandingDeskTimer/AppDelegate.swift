import AppKit
import Carbon.HIToolbox
import Combine
import IOKit.pwr_mgt
import ServiceManagement
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var menuPanel: NSPanel?
    private var menuPanelCloseMonitor: Any?
    private var menuPanelKeyMonitor: Any?
    private var menuPanelCursorMonitor: Any?
    private let engine = TimerEngine()
    private var tickTimer: Timer?
    private var persistTimer: Timer?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyEventHandler: EventHandlerRef?
    private var modeChangeSaver: AnyCancellable?
    private lazy var breakAlert = BreakAlertController(engine: engine)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide from Dock
        NSApp.setActivationPolicy(.accessory)

        engine.secondsSinceInput = Self.secondsSinceLastInput
        engine.isSessionLocked = Self.isSessionLocked
        engine.onPhaseDue = { [weak self] in
            guard let self else { return }
            Chime.play()
            // The break card follows the timer state on its own.
            if self.engine.state == .desk { self.breakAlert.remind() }
        }

        // Desk time ran out while the app was closed → that reminder is still
        // owed. One that was already shown stays quiet.
        let owedReminder = engine.restoreState()
        _ = breakAlert  // starts watching now, so a restored break shows its card
        if owedReminder { engine.onPhaseDue?() }

        // Create menu bar item
        setupStatusItem()

        // Update menu bar title every second
        let tt = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.checkAway()
            self?.updateStatusBarTitle()
        }
        RunLoop.main.add(tt, forMode: .common)
        tickTimer = tt

        // Persist state every 10 seconds
        let pt = Timer(timeInterval: 10.0, repeats: true) { [weak self] _ in
            self?.engine.saveState()
        }
        RunLoop.main.add(pt, forMode: .common)
        persistTimer = pt

        // Also persist on every mode change (desk <-> away, pause <-> resume)
        // so external readers (the Stream Deck plugin) see it within seconds.
        // @Published fires in willSet, so hop to the next main-loop turn
        // before saving, or saveState() would read the old values.
        modeChangeSaver = Publishers.CombineLatest(engine.$state, engine.$isRunning)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.engine.saveState() }

        // External pause/resume trigger (used by the Stream Deck plugin).
        // A distributed notification needs no Accessibility permission,
        // unlike synthesizing the global hotkey.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.oguz.stanza.toggle"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.engine.keyPress()
        }

        // Initial title update
        updateStatusBarTitle()

        // Register for launch at login
        registerLoginItem()

        // Register global hotkey: Ctrl+Shift+Cmd+S
        registerGlobalHotKey()

        // Auto-pause when the Mac sleeps or the screen locks, and auto-resume
        // when the user is back, so the timer is never silently stopped.
        registerSleepObservers()
    }

    private func registerSleepObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(
            self,
            selector: #selector(systemDidSleep(_:)),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        wsCenter.addObserver(
            self,
            selector: #selector(systemDidSleep(_:)),
            name: NSWorkspace.screensDidSleepNotification,
            object: nil
        )
        // Display wake without a lock screen (no password set) — resume only if
        // the session is not locked. The screen can also wake while still locked
        // (a notification, a mouse bump), so the lock check matters.
        wsCenter.addObserver(
            self,
            selector: #selector(systemDidWake(_:)),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )

        // Screen lock / unlock. These names are not in Apple's public docs but
        // are widely used and need no entitlement.
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(systemDidSleep(_:)),
                        name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(screenDidUnlock(_:)),
                        name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
    }

    @objc private func systemDidSleep(_ notification: Notification) {
        // NSWorkspace power notifications are not guaranteed main-thread; hop
        // explicitly before touching @Published state and invalidating the
        // main-runloop Timer.
        DispatchQueue.main.async { [weak self] in
            self?.engine.systemPause()
        }
    }

    @objc private func screenDidUnlock(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.engine.systemResume()
        }
    }

    @objc private func systemDidWake(_ notification: Notification) {
        // Give the lock screen a moment to come up before checking it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, !Self.isSessionLocked() else { return }
            self.engine.systemResume()
        }
    }

    private var lastVideoAt = Date.distantPast

    /// Left the desk without locking or telling the app: 5 min without input
    /// and no video playing count as a break. Runs every second, in both
    /// postures. The engine goes back to the desk on the first input.
    private func checkAway() {
        let now = Date()
        if Self.isVideoPlaying() { lastVideoAt = now }
        guard engine.state == .desk, let started = engine.clockStartedAt else { return }
        // Count only from the later of: the clock's start (a Stream Deck
        // resume or a relaunch is not keyboard input) and the last video.
        let away = min(Self.secondsSinceLastInput(),
                       now.timeIntervalSince(started), now.timeIntervalSince(lastVideoAt))
        if away >= TimeInterval(TimerEngine.awayThreshold) {
            engine.detectBreak(idleSeconds: Int(away))
        }
    }

    /// Seconds since the last keyboard, mouse or trackpad event. Needs no
    /// Accessibility permission (it reads a counter, not the events).
    private static func secondsSinceLastInput() -> TimeInterval {
        let anyInput = CGEventType(rawValue: ~0)!  // kCGAnyInputEventType
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    /// True while an app keeps the display awake — video players (Safari,
    /// Chrome, QuickTime, IINA) do this only during playback. Watching a
    /// video with hands off the keyboard must not count as away.
    /// Only the display flag counts: system-sleep assertions (caffeinate,
    /// powerd) are on most of the time and say nothing about video.
    private static func isVideoPlaying() -> Bool {
        var status: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess,
              let dict = status?.takeRetainedValue() as? [String: Int] else { return false }
        return (dict["PreventUserIdleDisplaySleep"] ?? 0) > 0
    }

    private static func isSessionLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    private func registerLoginItem() {
        let service = SMAppService.mainApp
        if service.status != .enabled {
            do {
                try service.register()
                print("[AppDelegate] Registered for launch at login")
            } catch {
                print("[AppDelegate] Failed to register login item: \(error)")
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let h = hotKeyEventHandler {
            RemoveEventHandler(h)
            hotKeyEventHandler = nil
        }
        engine.saveState()
    }

    // MARK: - Global Hot Key

    private func registerGlobalHotKey() {
        // Ctrl+Shift+Cmd+S → toggle start/pause
        let modifiers: UInt32 = UInt32(controlKey | shiftKey | cmdKey)
        let keyCode: UInt32 = UInt32(kVK_ANSI_S)

        var hotKeyID = EventHotKeyID()
        hotKeyID.signature = OSType(0x53445424) // "SDT$"
        hotKeyID.id = 1

        var eventType = EventTypeSpec()
        eventType.eventClass = OSType(kEventClassKeyboard)
        eventType.eventKind = UInt32(kEventHotKeyPressed)

        let handler: EventHandlerUPP = { _, event, userData -> OSStatus in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let appDelegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                appDelegate.engine.keyPress()
            }
            return noErr
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, selfPtr, &hotKeyEventHandler)
        RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem?.button {
            button.imagePosition = .imageLeft
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
    }

    private func updateStatusBarTitle() {
        guard let button = statusItem?.button else { return }

        // engine.activeMode is the mode on the clock, paused or not — so the
        // icon stays right after a switch while paused or a paused relaunch.
        let activeMode = engine.activeMode

        // 1. One symbol each for sitting, standing and away.
        let away = activeMode == .away
        let symbolName = away ? "figure.walk" : engine.posture.symbol

        Self.logSymbolChoiceOnce(symbolName)

        // 2. Build the image — paused renders a pause.fill + dimmed mode symbol composite.
        // Wrap each symbol in a fixed-size drawn canvas so the menu bar reserves the same
        // footprint regardless of which symbol is active (figure.stand is slightly wider
        // than figure.seated.side and would otherwise nudge everything to its left).
        let image: NSImage?
        if engine.state == .paused {
            image = Self.pausedComposite(modeSymbol: symbolName)
        } else {
            let pointSize: CGFloat = symbolName.hasPrefix("figure.seated") ? 15 : 17
            image = Self.fixedCanvasSymbol(
                name: symbolName,
                pointSize: pointSize,
                accessibility: away ? "Away" : engine.posture.title
            )
        }
        button.image = image

        // 3. Countdown title. A due break turns amber and bolder, so a
        // missed reminder still shows at a glance.
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: engine.isBreakDue ? .semibold : .regular),
            .baselineOffset: -0.5
        ]
        if engine.isBreakDue {
            attributes[.foregroundColor] = NSColor.systemOrange
        }
        button.attributedTitle = NSAttributedString(string: engine.formattedTime, attributes: attributes)
    }

    // MARK: - Menu bar symbol helpers

    private static var didLogSymbol = false
    private static func logSymbolChoiceOnce(_ name: String) {
        guard !didLogSymbol else { return }
        didLogSymbol = true
        print("[AppDelegate] Menu bar mode symbol loaded: \(name)")
    }

    /// Canvas reserved for the active-mode icon. All symbols
    /// are drawn centered into this fixed box so the NSStatusItem width does not
    /// shift when the mode changes.
    private static let modeIconCanvas = NSSize(width: 22, height: 18)

    /// Draws an SF Symbol centered into `modeIconCanvas`, so every mode renders
    /// at the same layout width regardless of the symbol's intrinsic aspect.
    private static func fixedCanvasSymbol(name: String, pointSize: CGFloat, accessibility: String) -> NSImage? {
        guard let raw = NSImage(systemSymbolName: name, accessibilityDescription: accessibility)?
                .withSymbolConfiguration(.init(pointSize: pointSize, weight: .regular)) else {
            return nil
        }
        let canvas = modeIconCanvas
        let image = NSImage(size: canvas, flipped: false) { _ in
            let drawSize = raw.size
            let origin = NSPoint(
                x: (canvas.width - drawSize.width) / 2,
                y: (canvas.height - drawSize.height) / 2
            )
            raw.draw(
                in: NSRect(origin: origin, size: drawSize),
                from: .zero, operation: .sourceOver, fraction: 1.0
            )
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Builds the paused composite image: `pause.fill` on the left at full alpha,
    /// then the active-mode symbol at ~40% alpha on the right. Rendered as a
    /// template NSImage so it inherits the menu bar tint in light and dark mode.
    private static func pausedComposite(modeSymbol: String) -> NSImage? {
        guard let mode = NSImage(systemSymbolName: modeSymbol, accessibilityDescription: "Paused"),
              let pause = NSImage(systemSymbolName: "pause.fill", accessibilityDescription: "Paused") else {
            return nil
        }

        let h: CGFloat = max(mode.size.height, pause.size.height)
        let gap: CGFloat = 2
        let w: CGFloat = pause.size.width + gap + mode.size.width

        let composite = NSImage(size: NSSize(width: w, height: h), flipped: false) { _ in
            pause.draw(
                in: NSRect(x: 0, y: (h - pause.size.height) / 2, width: pause.size.width, height: pause.size.height),
                from: .zero, operation: .sourceOver, fraction: 1.0
            )
            mode.draw(
                in: NSRect(x: pause.size.width + gap, y: (h - mode.size.height) / 2, width: mode.size.width, height: mode.size.height),
                from: .zero, operation: .sourceOver, fraction: 0.4
            )
            return true
        }
        composite.isTemplate = true
        return composite
    }

    @objc private func togglePopover(_ sender: Any?) {
        if menuPanel?.isVisible == true {
            closeMenuPanel()
        } else {
            openMenuPanel()
        }
    }

    // MARK: - Menu Panel
    //
    // We use a borderless NSPanel (not NSPopover) because NSPopover attached to
    // a status item clamps its anchor to the button — there is no supported way
    // to add a gap between the menu bar and the popover, or to horizontally
    // offset it. A panel gives us full control over positioning.

    /// Horizontal offset applied AFTER centering the panel under the status
    /// item button. Positive = right, negative = left.
    private static let menuOffsetX: CGFloat = 6
    /// Vertical gap between the menu bar and the panel's top edge.
    private static let menuGapBelowMenuBar: CGFloat = 6

    private func openMenuPanel() {
        guard let button = statusItem?.button,
              let buttonWindow = button.window else { return }

        let panel: NSPanel
        if let existing = menuPanel {
            panel = existing
        } else {
            panel = MenuPanel(
                contentRect: NSRect(origin: .zero, size: MenuView.size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.hidesOnDeactivate = false
            panel.isMovable = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.acceptsMouseMovedEvents = true

            // Use a subclassed hosting view that forces the arrow cursor.
            // Default NSHostingView sets I-beam cursor rects around SwiftUI
            // Text views — misleading here since no text is selectable.
            let hostingView = ArrowCursorHostingView(rootView: MenuView(engine: engine))
            hostingView.frame = NSRect(origin: .zero, size: MenuView.size)
            hostingView.wantsLayer = true
            hostingView.layer?.cornerRadius = 10
            hostingView.layer?.masksToBounds = true
            panel.contentView = hostingView

            menuPanel = panel
        }

        // Convert the status item button's frame to screen coordinates so we
        // can position the panel below it with our own offset + gap.
        let buttonFrameInWindow = button.convert(button.bounds, to: nil)
        let buttonFrameOnScreen = buttonWindow.convertToScreen(buttonFrameInWindow)

        let panelSize = MenuView.size
        let buttonCenterX = buttonFrameOnScreen.midX
        var originX = buttonCenterX - panelSize.width / 2 + Self.menuOffsetX
        if let visible = buttonWindow.screen?.visibleFrame {
            originX = max(visible.minX + 8, min(originX, visible.maxX - panelSize.width - 8))
        }
        let originY = buttonFrameOnScreen.minY - Self.menuGapBelowMenuBar - panelSize.height

        panel.setFrame(
            NSRect(origin: NSPoint(x: originX, y: originY), size: panelSize),
            display: true
        )

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
        // Make key without activating the app so our tracking areas own
        // cursor updates over other apps' windows.
        panel.makeKey()

        // Dismiss when the user clicks outside the panel (transient behavior).
        if menuPanelCloseMonitor == nil {
            menuPanelCloseMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] _ in
                self?.closeMenuPanel()
            }
        }

        // Dismiss on Esc. Local monitor (inside the panel) — returning nil
        // swallows the keystroke so Esc doesn't leak to other responders.
        if menuPanelKeyMonitor == nil {
            menuPanelKeyMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.keyDown]
            ) { [weak self] event in
                guard event.window === self?.menuPanel else { return event }
                if event.keyCode == 53 {  // Esc
                    self?.closeMenuPanel()
                    return nil
                }
                return event
            }
        }

        // Force the arrow cursor over the entire panel. NSHostingView adds
        // I-beam cursor rects around SwiftUI Text views that we can't easily
        // override from the SwiftUI side, so we intercept mouseMoved events
        // and set the arrow cursor ourselves while the panel is open.
        if menuPanelCursorMonitor == nil {
            menuPanelCursorMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.mouseMoved, .mouseEntered]
            ) { [weak self] event in
                if event.window === self?.menuPanel {
                    NSCursor.arrow.set()
                }
                return event
            }
        }
    }

    private func closeMenuPanel() {
        menuPanel?.orderOut(nil)
        if let monitor = menuPanelCloseMonitor {
            NSEvent.removeMonitor(monitor)
            menuPanelCloseMonitor = nil
        }
        if let monitor = menuPanelKeyMonitor {
            NSEvent.removeMonitor(monitor)
            menuPanelKeyMonitor = nil
        }
        if let monitor = menuPanelCursorMonitor {
            NSEvent.removeMonitor(monitor)
            menuPanelCursorMonitor = nil
        }
    }

}

/// NSPanel subclass that can become key while still not activating its app.
/// Needed so our panel's tracking areas win cursor updates over other apps'
/// windows (a non-key window loses cursor resolution even with `.activeAlways`).
final class MenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// NSHostingView subclass that forces the arrow cursor over its entire bounds.
///
/// Two problems it solves, both caused by our panel being a `.nonactivatingPanel`:
///   1. AppKit installs I-beam cursor rects around SwiftUI Text views.
///   2. When the panel is not key (always, for a non-activating panel), cursor
///      rect resolution falls through to the window underneath — so hovering
///      over e.g. a Safari text field through our panel shows an I-beam.
///
/// `.activeAlways` tracking areas claim cursor updates regardless of key state,
/// and `cursorUpdate(with:)` is our chance to force `.arrow` for every pixel
/// of the panel.
final class ArrowCursorHostingView<Content: View>: NSHostingView<Content> {
    private var arrowTracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = arrowTracking {
            removeTrackingArea(existing)
            arrowTracking = nil
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .cursorUpdate, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        arrowTracking = area
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    override func mouseEntered(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    override func resetCursorRects() {
        discardCursorRects()
        addCursorRect(bounds, cursor: .arrow)
    }
}
