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
        for command in PanelCommand.available(for: engine) {
            if command.key == "5" { menu.addItem(snoozes()) } else { menu.addItem(item(command.title, command.perform)) }
        }
        clockItems(menu)
        menu.addItem(.separator())
        menu.addItem(item("Open Stanza", openPanel))
        endItems(menu, keys: false)
        return menu
    }

    /// Only what the panel doesn't show as a button. A form covers the buttons, so then they are here.
    func options(formShown: Bool) -> NSMenu {
        let menu = NSMenu()
        for command in PanelCommand.available(for: engine) where formShown || command.key == "." {
            menu.addItem(item(command.title, key: formShown ? "" : command.key, command.perform))
        }
        clockItems(menu)
        let thing = engine.oneThing
        menu.addItem(.separator())
        if thing.current != nil {
            menu.addItem(item("Mark as done", engine.checkThing))
            menu.addItem(item("Change your one thing…") { [preferences] in preferences.page = .change })
            menu.addItem(item("Clear your one thing", engine.clearThing))
        } else {
            if !formShown {
                menu.addItem(item(thing.finished != nil ? "Choose the next thing…" : "Choose one thing for today…") { [preferences] in
                    preferences.page = .choose
                })
            }
            if thing.finished != nil { menu.addItem(item("Mark as not done", engine.uncheckThing)) }
        }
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
        menu.addItem(item(engine.activeMode == .away ? "Restart break" : "Restart 25 min", engine.restartTimer))
    }

    private func snoozes() -> NSMenuItem {
        let menu = NSMenu()
        for minutes in TimerEngine.snoozeMinutes {
            menu.addItem(item("\(minutes) minutes") { [engine] in engine.snooze(minutes: minutes) })
        }
        let snooze = NSMenuItem(title: "Snooze for…", action: nil, keyEquivalent: "")
        snooze.submenu = menu
        return snooze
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
