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
            button.title = "00:00"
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
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .regular),
            .baselineOffset: -0.5
        ]
        button.attributedTitle = NSAttributedString(string: engine.formattedTime, attributes: attributes)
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
