import AppKit

/// The two short menus: a right-click on the clock in the menu bar, and ⋯ in the
/// panel. Everything you set once lives in the settings window.
final class TimerMenu {
    private let engine: TimerEngine
    private let preferences: Preferences
    var openPanel: () -> Void = {}
    var openSettings: () -> Void = {}
    var quit: () -> Void = { NSApplication.shared.terminate(nil) }

    init(engine: TimerEngine, preferences: Preferences) {
        self.engine = engine
        self.preferences = preferences
    }

    /// Everything that changes the clock, without opening the panel.
    func quick() -> NSMenu {
        let menu = NSMenu()
        for command in PanelCommand.available(for: engine) { menu.addItem(item(command.title, command.perform)) }
        clockItems(menu)
        menu.addItem(.separator())
        menu.addItem(item("Open Stanza", openPanel))
        endItems(menu, keys: false)
        return menu
    }

    /// Only what the panel doesn't show as a button.
    func options() -> NSMenu {
        let menu = NSMenu()
        for command in PanelCommand.available(for: engine) where command.key == "." {
            menu.addItem(item(command.title, key: command.key, command.perform))
        }
        clockItems(menu)
        endItems(menu, keys: true)
        return menu
    }

    private func clockItems(_ menu: NSMenu) {
        if engine.activeMode == .desk && !engine.isBreakDue { menu.addItem(item(engine.postureAction, engine.switchPosture)) }
        if engine.isRunning {
            let pauses = NSMenu()
            for minutes in [15, 30, 60] {
                pauses.addItem(item("\(minutes) minutes") { [engine] in engine.pause(minutes: minutes) })
            }
            let pause = NSMenuItem(title: "Pause for…", action: nil, keyEquivalent: "")
            pause.submenu = pauses
            menu.addItem(pause)
        }
        menu.addItem(item(engine.activeMode == .away ? "Restart break" : "Restart timer", engine.restartTimer))
    }

    private func endItems(_ menu: NSMenu, keys: Bool) {
        if menu.items.last?.isSeparatorItem == false { menu.addItem(.separator()) }
        menu.addItem(item("Settings…", key: keys ? "," : "", openSettings))
        menu.addItem(item("Quit Stanza", quit))
    }

    private func item(_ title: String, key: String = "", _ action: @escaping () -> Void) -> NSMenuItem {
        ClosureMenuItem(title: title, key: key, action: action)
    }
}

private final class ClosureMenuItem: NSMenuItem {
    private let perform: () -> Void

    init(title: String, key: String, action: @escaping () -> Void) {
        perform = action
        super.init(title: title, action: #selector(invoke), keyEquivalent: key)
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func invoke() { perform() }
}
