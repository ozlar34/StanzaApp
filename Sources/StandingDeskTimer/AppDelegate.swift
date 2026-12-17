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
    private let preferences = Preferences()
    private var teams = TeamsMonitor()
    private var statusWatcher: AnyCancellable?
    private var sawLock = false
    private var lastAnnouncement = ""
    private lazy var breakAlert = BreakAlertController(engine: engine, preferences: preferences)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide from Dock
        NSApp.setActivationPolicy(.accessory)

        engine.onPhaseDue = { [weak self] in
            guard let self else { return }
            if self.preferences.sounds == .both ||
                (self.preferences.sounds == .reminders && self.engine.isBreakDue) {
                Chime.play()
            }
        }
        engine.onSaveFailure = { [weak self] in self?.preferences.notice = .message("Couldn’t load or save timer state.") }
        let firstLaunch = !FileManager.default.fileExists(atPath: TimerEngine.defaultStateFileURL.path)
        engine.restoreState()
        setupStatusItem()
        registerSleepObservers()
        if Self.isSessionLocked() { sawLock = true; engine.systemPause() }
        checkMeeting()
        _ = breakAlert
        statusWatcher = engine.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateStatusBarTitle() }
        let tt = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.heartbeat() }
        RunLoop.main.add(tt, forMode: .common)
        tickTimer = tt
        engine.saveState()
        let pt = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.engine.saveState() }
        RunLoop.main.add(pt, forMode: .common)
        persistTimer = pt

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

        preferences.updateShortcut = { [weak self] in self?.registerGlobalHotKey() }
        registerGlobalHotKey()
        if firstLaunch {
            preferences.welcome = true
            DispatchQueue.main.async { [weak self] in self?.openMenuPanel() }
        }
    }

    private func checkMeeting() {
        let active = preferences.teams && teams.update(inputActive: TeamsMonitor.hasInput(), now: Date())
        engine.setMeeting(active)
    }

    private func heartbeat() {
        checkMeeting()
        let locked = Self.isSessionLocked()
        let held = Self.displaySleepPrevented()
        let idle = Self.secondsSinceLastInput()
        if locked { engine.systemPause(idleSeconds: held ? 0 : idle) }
        else if sawLock { engine.systemResume() }
        sawLock = locked
        engine.tick(idle: idle, displayHeld: held, locked: locked)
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
        // Keep the observable engine on the main thread.
        DispatchQueue.main.async { [weak self] in
            self?.engine.systemPause(idleSeconds: Self.displaySleepPrevented() ? 0 : Self.secondsSinceLastInput())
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

    /// Seconds since the last keyboard, mouse or trackpad event. Needs no
    /// Accessibility permission (it reads a counter, not the events).
    private static func secondsSinceLastInput() -> TimeInterval {
        let anyInput = CGEventType(rawValue: ~0)!  // kCGAnyInputEventType
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    /// Apps keeping the display awake can indicate passive viewing.
    /// This is independent of Teams call detection.
    private static func displaySleepPrevented() -> Bool {
        var status: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess,
              let dict = status?.takeRetainedValue() as? [String: Int] else { return false }
        return (dict["PreventUserIdleDisplaySleep"] ?? 0) > 0
    }

    private static func isSessionLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeShortcut()
        engine.saveState(appRunning: false)
    }

    private func removeShortcut() {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
        if let handler = hotKeyEventHandler { RemoveEventHandler(handler) }
        hotKeyRef = nil
        hotKeyEventHandler = nil
    }

    private func registerGlobalHotKey() {
        removeShortcut()
        updateStatusBarTitle()
        guard preferences.shortcut else { return }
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
                appDelegate.togglePopover(nil)
            }
            return noErr
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, selfPtr, &hotKeyEventHandler) == noErr,
              RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef) == noErr else {
            removeShortcut()
            preferences.shortcut = false
            preferences.notice = .message("⌃⇧⌘S unavailable. Shortcut disabled.")
            return
        }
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

        let away = activeMode == .away
        let icon: PostureIcon = away ? .away : engine.posture.icon
        button.image = icon.statusImage(paused: engine.state == .paused,
                                        meeting: engine.pauseReason == .meeting)
        button.toolTip = engine.statusDescription + (preferences.shortcut ? "  ·  ⌃⇧⌘S" : "")
        button.setAccessibilityLabel(engine.statusDescription)
        let announcement = engine.caption + ", " + (away ? "Away" : engine.posture.title)
        if announcement != lastAnnouncement {
            if !lastAnnouncement.isEmpty {
                NSAccessibility.post(element: button, notification: .announcementRequested, userInfo: [
                    .announcement: announcement, .priority: NSAccessibilityPriorityLevel.medium.rawValue
                ])
            }
            lastAnnouncement = announcement
        }

        // The + sign also distinguishes overtime without color.
        let past = engine.isRunning && engine.isOvertime
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: past ? .semibold : .regular),
            .baselineOffset: -0.5
        ]
        if past {
            attributes[.foregroundColor] = NSColor.systemOrange
        }
        button.attributedTitle = NSAttributedString(string: engine.menuBarTime, attributes: attributes)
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

    private var statusButtonFrame: NSRect? {
        guard let button = statusItem?.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private func openMenuPanel() {
        guard let buttonFrameOnScreen = statusButtonFrame else { return }

        preferences.login = SMAppService.mainApp.status == .enabled
        if preferences.login && preferences.notice == .login { preferences.notice = nil }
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
            // A corner reminder can appear directly beneath the status item.
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            panel.hidesOnDeactivate = false
            panel.isMovable = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.acceptsMouseMovedEvents = true

            menuPanel = panel
        }

        // Use a subclassed hosting view that forces the arrow cursor.
        // Default NSHostingView sets I-beam cursor rects around SwiftUI
        // Text views — misleading here since no text is selectable.
        let hostingView = ArrowCursorHostingView(rootView: MenuView(engine: engine, preferences: preferences))
        hostingView.frame = NSRect(origin: .zero, size: MenuView.size)
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = MenuView.cornerRadius
        hostingView.layer?.cornerCurve = .continuous
        hostingView.layer?.masksToBounds = true
        panel.contentView = hostingView

        let panelSize = MenuView.size
        let buttonCenterX = buttonFrameOnScreen.midX
        var originX = buttonCenterX - panelSize.width / 2 + Self.menuOffsetX
        if let visible = statusItem?.button?.window?.screen?.visibleFrame {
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
            ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.12
            panel.animator().alphaValue = 1
        }
        // Make key without activating the app so our tracking areas own
        // cursor updates over other apps' windows.
        panel.makeKey()

        // Dismiss when the user clicks outside the panel (transient behavior).
        if menuPanelCloseMonitor == nil {
            menuPanelCloseMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] event in
                // Let the button toggle once. Closing on mouse-down would
                // cause its mouse-up action to reopen the panel.
                if event.type == .leftMouseDown,
                   self?.statusButtonFrame?.contains(NSEvent.mouseLocation) == true {
                    return
                }
                self?.closeMenuPanel()
            }
        }

        // Only handle keys in the focused dropdown. The reminder never takes focus.
        if menuPanelKeyMonitor == nil {
            menuPanelKeyMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.keyDown]
            ) { [weak self] event in
                guard let self, let panel = self.menuPanel, event.window === panel else { return event }
                let handled = PanelCommand.handle(event, engine: self.engine, preferences: self.preferences,
                                                  close: self.closeMenuPanel)
                return handled ? nil : event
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
        preferences.welcome = false
        preferences.page = .timer
        menuPanel?.orderOut(nil)
        // Detach the meadow player even though we reuse the panel.
        menuPanel?.contentView = nil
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
