import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import UserNotifications

class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private let engine = TimerEngine()
    private var tickTimer: Timer?
    private var persistTimer: Timer?
    private var hotKeyRef: EventHotKeyRef?

    /// Caches the last active (non-paused) mode so the menu bar can render
    /// "paused in sitting" vs "paused in standing" glanceably. TimerEngine's
    /// own `previousState` is private, so we track it here instead.
    private var previousActiveMode: TimerState = .sitting

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide from Dock
        NSApp.setActivationPolicy(.accessory)

        // Restore persisted state
        engine.restoreState()

        // Notification permission
        UNUserNotificationCenter.current().delegate = self
        NotificationManager.shared.requestAuthorization()

        // Wire cycle completion
        engine.onCycleComplete = { [weak self] in
            guard let self else { return }
            NotificationManager.shared.notifyCycleChange(newState: self.engine.state)
        }

        // Create menu bar item
        setupStatusItem()

        // Update menu bar title every second
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.updateStatusBarTitle()
        }
        RunLoop.main.add(tickTimer!, forMode: .common)

        // Persist state every 10 seconds
        persistTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            self?.engine.saveState()
        }
        RunLoop.main.add(persistTimer!, forMode: .common)

        // Save state when app is terminating
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationWillTerminate(_:)),
            name: NSApplication.willTerminateNotification,
            object: nil
        )

        // Initial title update
        updateStatusBarTitle()

        // Register for launch at login
        registerLoginItem()

        // Register global hotkey: Ctrl+Shift+Cmd+S
        registerGlobalHotKey()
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
                appDelegate.engine.toggleRunning()
            }
            return noErr
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, selfPtr, nil)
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

        // Set up popover
        let popover = NSPopover()
        popover.contentSize = NSSize(width: 200, height: 300)
        popover.behavior = .transient
        popover.animates = false

        let menuView = MenuView(engine: engine)
        popover.contentViewController = NSHostingController(rootView: menuView)

        self.popover = popover
    }

    private func updateStatusBarTitle() {
        guard let button = statusItem?.button else { return }

        // Track last active (non-paused) mode locally, since engine.previousState is private.
        if engine.state != .paused {
            previousActiveMode = engine.state
        }
        let activeMode: TimerState = (engine.state == .paused) ? previousActiveMode : engine.state

        // 1. Pick SF Symbol for the active mode, with a fallback for older macOS.
        let symbolName: String
        switch activeMode {
        case .sitting:
            if NSImage(systemSymbolName: "figure.seated.side", accessibilityDescription: "Sitting") != nil {
                symbolName = "figure.seated.side"
            } else {
                symbolName = "chair.fill"
            }
        case .standing:
            symbolName = "figure.stand"
        case .paused:
            symbolName = "figure.seated.side"  // unreachable: activeMode is derived from previousActiveMode when paused
        }

        Self.logSymbolChoiceOnce(symbolName)

        // 2. Build the image — paused renders a pause.fill + dimmed mode symbol composite.
        // Wrap each symbol in a fixed-size drawn canvas so the menu bar reserves the same
        // footprint regardless of which symbol is active (figure.stand is slightly wider
        // than figure.seated.side and would otherwise nudge everything to its left).
        let image: NSImage?
        if engine.state == .paused {
            image = Self.pausedComposite(modeSymbol: symbolName)
        } else {
            let pointSize: CGFloat = (activeMode == .standing) ? 17 : 15
            image = Self.fixedCanvasSymbol(
                name: symbolName,
                pointSize: pointSize,
                accessibility: activeMode == .sitting ? "Sitting" : "Standing"
            )
        }
        button.image = image

        // 3. Countdown title (unchanged styling).
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .regular),
            .baselineOffset: -0.5
        ]
        button.attributedTitle = NSAttributedString(string: engine.formattedTime, attributes: attributes)
    }

    // MARK: - Menu bar symbol helpers

    private static var didLogSymbol = false
    private static func logSymbolChoiceOnce(_ name: String) {
        guard !didLogSymbol else { return }
        didLogSymbol = true
        print("[AppDelegate] Menu bar mode symbol loaded: \(name)")
    }

    /// Canvas reserved for the active-mode icon. Both sitting and standing symbols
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
        guard let button = statusItem?.button, let popover else { return }

        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Show notifications even when app is in foreground
        completionHandler([.banner, .sound])
    }
}
