import AppKit
import Carbon.HIToolbox
import Combine
import IOKit.pwr_mgt
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var menuPanel: MenuPanel?
    private var menuPanelCloseMonitor: Any?
    private var menuPanelKeyMonitor: Any?
    private var menuPanelCursorMonitor: Any?
    private let engine = TimerEngine()
    private var tickTimer: Timer?
    private var persistTimer: Timer?
    private var streamDeckObserver: NSObjectProtocol?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyEventHandler: EventHandlerRef?
    private let preferences = Preferences()
    private var callMonitor = CallMonitor()
    private let callWatcher = CallHardwareWatcher()
    private var statusWatcher: AnyCancellable?
    private var callsPrefWatcher: AnyCancellable?
    private var secondsPrefWatcher: AnyCancellable?
    private var sawLock = false
    private var displayHeld = false
    /// Counts sleep and wake reports, so a delayed answer to an old one does nothing.
    private var powerReports = 0
    private var beats = 0
    private var shownStatus: Status?
    private var lastAnnouncement = ""
    private lazy var breakAlert = BreakAlertController(engine: engine, preferences: preferences)

    func applicationDidFinishLaunching(_ notification: Notification) {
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
        setupCallDetection()
        if Self.isSessionLocked() { sawLock = true; engine.systemPause() }
        checkMeeting()
        _ = breakAlert
        statusWatcher = engine.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateStatusBarTitle() }
        secondsPrefWatcher = preferences.$showSeconds.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateStatusBarTitle() }
        tickTimer = repeatingTimer(every: 1) { [weak self] in self?.heartbeat() }
        tickTimer?.tolerance = 0.15
        engine.saveState()
        persistTimer = repeatingTimer(every: 10) { [weak self] in self?.engine.saveState() }
        persistTimer?.tolerance = 2

        // Stream Deck uses a distributed notification independently of the panel shortcut.
        streamDeckObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.oguz.stanza.toggle"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.engine.keyPress()
        }

        preferences.updateShortcut = { [weak self] in self?.registerGlobalHotKey() }
        registerGlobalHotKey()
        if firstLaunch {
            preferences.page = .welcome
            DispatchQueue.main.async { [weak self] in self?.openMenuPanel() }
        }
    }

    private func repeatingTimer(every seconds: TimeInterval, action: @escaping () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: true) { _ in action() }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private func setupCallDetection() {
        callWatcher.onChange = { [weak self] in self?.checkMeeting() }
        if preferences.calls { callWatcher.start() }
        callsPrefWatcher = preferences.$calls.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                if enabled {
                    self.callWatcher.start()
                } else {
                    self.callWatcher.stop()
                    self.callMonitor.reset()
                }
                self.checkMeeting()
            }
    }

    private func checkMeeting() {
        guard preferences.calls else {
            engine.setMeeting(false)
            return
        }
        // Inspect Core Audio processes only when a microphone is actually active;
        // camera state comes from the hardware listener at zero polling cost.
        let signal = callWatcher.cameraActive || (callWatcher.micDeviceActive && CallMonitor.hasTwoWayAudio())
        let active = callMonitor.update(signalActive: signal, now: Date())
        engine.setMeeting(active)
    }

    private func heartbeat() {
        // Look again right before a card or a chime, so none lands in a call that just began.
        let needsCallTick = preferences.calls && (callWatcher.micDeviceActive || callWatcher.cameraActive || callMonitor.isTracking)
        if beats % 5 == 0 || engine.isAboutToPrompt {
            checkSystem()
        } else if needsCallTick {
            checkMeeting()
        }
        beats += 1
        let idle = Self.secondsSinceLastInput()
        // The same before an absence counts as a break.
        if !displayHeld && idle >= TimerEngine.awayThreshold - 1 { displayHeld = Self.displaySleepPrevented() }
        engine.tick(idle: idle, displayHeld: displayHeld, locked: sawLock)
    }

    /// These questions go to other processes, so ask every five seconds.
    /// macOS reports a lock or unlock itself. This check catches a missed report.
    private func checkSystem() {
        checkMeeting()
        displayHeld = Self.displaySleepPrevented()
        let locked = Self.isSessionLocked()
        if locked { engine.systemPause(idleSeconds: displayHeld ? 0 : Self.secondsSinceLastInput()) }
        else if sawLock { engine.systemResume() }
        sawLock = locked
    }

    private func registerSleepObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            wsCenter.addObserver(self, selector: #selector(systemDidSleep(_:)), name: name, object: nil)
        }
        // A system wake may arrive without a separate display wake.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            wsCenter.addObserver(self, selector: #selector(systemDidWake(_:)), name: name, object: nil)
        }

        // Screen lock / unlock. These names are not in Apple's public docs but
        // are widely used and need no entitlement.
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(screenDidLock(_:)),
                        name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(screenDidUnlock(_:)),
                        name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
    }

    @objc private func systemDidSleep(_ notification: Notification) {
        // Keep the observable engine on the main thread.
        DispatchQueue.main.async { [weak self] in
            self?.powerReports += 1
            self?.pauseForSystem()
        }
    }

    @objc private func screenDidLock(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            // The regular check then resumes the timer if the unlock report gets lost.
            self?.sawLock = true
            self?.pauseForSystem()
        }
    }

    private func pauseForSystem() {
        engine.systemPause(idleSeconds: Self.displaySleepPrevented() ? 0 : Self.secondsSinceLastInput())
    }

    @objc private func screenDidUnlock(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.sawLock = false
            self?.engine.systemResume()
        }
    }

    @objc private func systemDidWake(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.powerReports += 1
            let report = self.powerReports
            // Give the lock screen a moment to come up before checking it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, self.powerReports == report, !Self.isSessionLocked() else { return }
                self.sawLock = false
                self.engine.systemResume()
            }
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
        tickTimer?.invalidate()
        persistTimer?.invalidate()
        callWatcher.stop()
        if let streamDeckObserver { DistributedNotificationCenter.default().removeObserver(streamDeckObserver) }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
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
            updateStatusBarTitle()
            preferences.notice = .message("⌃⇧⌘S unavailable. Shortcut disabled.")
            return
        }
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem?.button {
            button.imagePosition = .imageLeft
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.action = #selector(statusItemClicked(_:))
            button.target = self
        }
    }

    /// Everything the menu bar shows. Equal values need no drawing.
    private struct Status: Equatable {
        let icon: PostureIcon
        let paused, meeting, overdue, breakDone: Bool
        let time, description, help: String

        func sameIcon(as other: Status?) -> Bool {
            icon == other?.icon && paused == other?.paused && meeting == other?.meeting
        }
    }

    private func updateStatusBarTitle() {
        guard let button = statusItem?.button else { return }

        let away = engine.activeMode == .away
        let description = engine.statusDescription
        var helpParts = [description]
        if let current = engine.oneThing.current { helpParts.append(current) }
        if preferences.shortcut { helpParts.append("⌃⇧⌘S") }
        let overdue = engine.isRunning && !away && engine.isOvertime
        let breakDone = engine.isRunning && away && engine.isOvertime
        let status = Status(icon: away ? .away : engine.posture.icon,
                            paused: engine.state == .paused, meeting: engine.pauseReason == .meeting,
                            overdue: overdue, breakDone: breakDone,
                            time: engine.menuBarTime(showSeconds: preferences.showSeconds),
                            description: description,
                            help: helpParts.joined(separator: "  ·  "))
        guard status != shownStatus else { return }
        if !status.sameIcon(as: shownStatus) {
            button.image = status.icon.statusImage(paused: status.paused, meeting: status.meeting)
        }
        shownStatus = status
        button.toolTip = status.help
        button.setAccessibilityLabel(description)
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
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5,
                                                    weight: (status.overdue || status.breakDone) ? .semibold : .regular),
            .baselineOffset: -0.5
        ]
        if status.overdue {
            attributes[.foregroundColor] = NSColor.systemOrange
        } else if status.breakDone {
            attributes[.foregroundColor] = NSColor.systemBlue
        }
        button.attributedTitle = NSAttributedString(string: status.time, attributes: attributes)
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            showQuickMenu()
        } else {
            togglePopover(sender)
        }
    }

    private func showQuickMenu() {
        closeMenuPanel()
        guard let statusItem, let button = statusItem.button else { return }
        let menu = NSMenu()
        func addItem(_ title: String, action: @escaping () -> Void) {
            let item = ClosureMenuItem(title: title, action: action)
            menu.addItem(item)
        }

        switch engine.state {
        case .paused:
            addItem(engine.pauseReason == .meeting ? "Resume now" : "Resume") { [weak self] in self?.engine.start() }
            if engine.activeMode == .desk {
                addItem(engine.postureAction) { [weak self] in self?.engine.switchPosture() }
            }
        case .desk:
            addItem("Break") { [weak self] in self?.engine.takeBreak() }
            if !engine.isBreakDue {
                addItem(engine.postureAction) { [weak self] in self?.engine.switchPosture() }
            }
            if engine.isBreakDue {
                let snoozeMenu = NSMenu()
                for minutes in TimerEngine.snoozeMinutes {
                    snoozeMenu.addItem(ClosureMenuItem(title: "\(minutes) minutes") { [weak self] in
                        self?.engine.snooze(minutes: minutes)
                    })
                }
                let snoozeItem = NSMenuItem(title: "Snooze for…", action: nil, keyEquivalent: "")
                snoozeItem.submenu = snoozeMenu
                menu.addItem(snoozeItem)
            }
            addItem("Pause") { [weak self] in self?.engine.pause() }
        case .away:
            addItem("Back to desk") { [weak self] in self?.engine.backToDesk() }
            if engine.canUndoBreak {
                addItem("Undo break") { [weak self] in self?.engine.undoBreak() }
            }
            addItem("Pause") { [weak self] in self?.engine.pause() }
        }

        if engine.isRunning {
            let timedMenu = NSMenu()
            for minutes in [15, 30, 60] {
                timedMenu.addItem(ClosureMenuItem(title: "\(minutes) minutes") { [weak self] in
                    self?.engine.pause(minutes: minutes)
                })
            }
            let timedItem = NSMenuItem(title: "Pause for…", action: nil, keyEquivalent: "")
            timedItem.submenu = timedMenu
            menu.addItem(timedItem)
        }

        menu.addItem(.separator())
        addItem(engine.activeMode == .away ? "Restart break" : "Restart 25 min") { [weak self] in
            self?.engine.restartTimer()
        }
        addItem("Open Stanza") { [weak self] in self?.openMenuPanel() }
        menu.addItem(.separator())
        addItem("Quit Stanza") { NSApplication.shared.terminate(nil) }

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func togglePopover(_ sender: Any?) {
        if menuPanel?.isVisible == true {
            closeMenuPanel()
        } else {
            openMenuPanel()
        }
    }

    // MARK: - Menu Panel

    // A borderless panel lets us position the menu just below the status button.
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
        let panel: MenuPanel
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
                if panel.editText(event) { return nil }
                let handled = PanelCommand.handle(event, engine: self.engine, preferences: self.preferences,
                                                  close: self.closeMenuPanel)
                return handled ? nil : event
            }
        }

        // SwiftUI Text can otherwise install an I-beam over nonselectable labels.
        if menuPanelCursorMonitor == nil {
            menuPanelCursorMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.mouseMoved, .mouseEntered]
            ) { [weak self] event in
                if event.window === self?.menuPanel {
                    (self?.menuPanel?.isOverText == true ? NSCursor.iBeam : .arrow).set()
                }
                return event
            }
        }
    }

    private func closeMenuPanel() {
        preferences.page = .timer
        menuPanel?.orderOut(nil)
        // A closed panel then has nothing to update each second.
        menuPanel?.contentView = nil
        for monitor in [menuPanelCloseMonitor, menuPanelKeyMonitor, menuPanelCursorMonitor].compactMap({ $0 }) {
            NSEvent.removeMonitor(monitor)
        }
        menuPanelCloseMonitor = nil
        menuPanelKeyMonitor = nil
        menuPanelCursorMonitor = nil
    }
}

/// NSPanel subclass that can become key while still not activating its app.
/// Needed so our panel's tracking areas win cursor updates over other apps'
/// windows (a non-key window loses cursor resolution even with `.activeAlways`).
final class MenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // The shared text editor of a window doesn't record undo on its own.
    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        let editor = super.fieldEditor(createFlag, for: object)
        (editor as? NSTextView)?.allowsUndo = true
        return editor
    }

    var isOverText: Bool { isOverText(at: mouseLocationOutsideOfEventStream) }

    func isOverText(at point: NSPoint) -> Bool {
        let hit = contentView?.hitTest(point)
        return hit is NSTextView || (hit as? NSTextField)?.isEditable == true
    }

    /// The app has no Edit menu, so the usual editing keys need a route to the text.
    /// They only apply while typing. Otherwise ⌘Z still undoes a break.
    func editText(_ event: NSEvent) -> Bool {
        guard let text = firstResponder as? NSTextView,
              let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        switch (event.modifierFlags.intersection([.command, .option, .control, .shift]), key) {
        case (.command, "x"): text.cut(nil)
        case (.command, "c"): text.copy(nil)
        case (.command, "v"): text.pasteAsPlainText(nil)
        case (.command, "a"): text.selectAll(nil)
        case (.command, "z"), ([.command, .shift], "z"):
            guard let undo = text.undoManager else { return true }
            if event.modifierFlags.contains(.shift) {
                if undo.canRedo { undo.redo() }
            } else if undo.canUndo { undo.undo() }
            // Undo changes the text without telling the SwiftUI field.
            text.didChangeText()
        default: return false
        }
        return true
    }
}

/// Keep the arrow over the panel even when an underlying window owns cursor updates.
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

private final class ClosureMenuItem: NSMenuItem {
    private let perform: () -> Void

    init(title: String, action: @escaping () -> Void) {
        self.perform = action
        super.init(title: title, action: #selector(invoke), keyEquivalent: "")
        self.target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func invoke() { perform() }
}
