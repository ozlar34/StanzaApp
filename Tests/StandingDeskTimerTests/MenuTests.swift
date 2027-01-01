import AppKit
import SwiftUI
import XCTest
@testable import StandingDeskTimer

/// Every entry of the two menus, and the settings that took over the rest.
final class MenuTests: XCTestCase {
    var date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!
    var engine: TimerEngine!
    var preferences: Preferences!
    var menus: TimerMenu!
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUp() {
        _ = NSApplication.shared
        engine = TimerEngine(stateFileURL: directory.appendingPathComponent("state.json"))
        engine.now = { [unowned self] in self.date }
        engine.restoreState()
        engine.setEnoughForToday(true)
        preferences = Preferences()
        menus = TimerMenu(engine: engine, preferences: preferences)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func advance(_ seconds: Double, idle: Double = 0) {
        date.addTimeInterval(seconds)
        engine.tick(idle: idle)
    }

    private func titles(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "—" : $0.title } }

    private func choose(_ path: String..., in menu: NSMenu, line: UInt = #line) throws {
        var menu = menu
        for (i, title) in path.enumerated() {
            let index = menu.indexOfItem(withTitle: title)
            XCTAssertGreaterThanOrEqual(index, 0, "\(title) is missing in \(titles(menu))", line: line)
            guard index >= 0 else { return }
            if i == path.count - 1 { menu.performActionForItem(at: index) }
            else { menu = try XCTUnwrap(menu.items[index].submenu, line: line) }
        }
    }

    func testRightClickMenuInEveryState() throws {
        XCTAssertEqual(titles(menus.quick()), ["Start break", "Pause", "Stand up", "Pause for…", "Restart 25 min", "—", "Open Stanza", "—", "Settings…", "Quit Stanza"])
        advance(1500)
        XCTAssertEqual(titles(menus.quick()), ["Start break", "Snooze for…", "Close reminder", "Pause", "Pause for…", "Restart 25 min", "—", "Open Stanza", "—", "Settings…", "Quit Stanza"])
        engine.takeBreak()
        XCTAssertEqual(titles(menus.quick()), ["Pause", "Pause for…", "Restart break", "—", "Open Stanza", "—", "Settings…", "Quit Stanza"], "No way back while the break runs")
        advance(300, idle: 300)
        XCTAssertTrue(titles(menus.quick()).contains("Back to desk"))
        engine.backToDesk()
        engine.setMeeting(true)
        XCTAssertEqual(titles(menus.quick()), ["Resume now", "Stand up", "Restart 25 min", "—", "Open Stanza", "—", "Settings…", "Quit Stanza"])
    }

    func testRightClickMenuEntriesWork() throws {
        try choose("Stand up", in: menus.quick())
        XCTAssertEqual(engine.posture, .standing)
        try choose("Sit down", in: menus.quick())
        XCTAssertEqual(engine.posture, .sitting)
        for minutes in [15, 30, 60] {
            try choose("Pause for…", "\(minutes) minutes", in: menus.quick())
            XCTAssertEqual(engine.pausedUntil, date.addingTimeInterval(Double(minutes) * 60))
            try choose("Resume", in: menus.quick())
            XCTAssertTrue(engine.isRunning)
        }
        try choose("Pause", in: menus.quick())
        XCTAssertEqual(engine.pauseReason, .manual)
        try choose("Resume", in: menus.quick())
        advance(600)
        try choose("Start break", in: menus.quick())
        XCTAssertEqual(engine.state, .away)
        try choose("Undo break", in: menus.quick())
        XCTAssertEqual(engine.currentSeconds, 900)
        try choose("Restart 25 min", in: menus.quick())
        XCTAssertEqual(engine.currentSeconds, 1500)
        for minutes in TimerEngine.snoozeMinutes {
            advance(1500)
            try choose("Snooze for…", "\(minutes) minutes", in: menus.quick())
            XCTAssertEqual(engine.currentSeconds, minutes * 60)
        }
        advance(900)
        try choose("Close reminder", in: menus.quick())
        XCTAssertTrue(engine.reminderDismissed)
        engine.takeBreak()
        advance(60)
        try choose("Restart break", in: menus.quick())
        XCTAssertEqual(engine.currentSeconds, 300)
        advance(300, idle: 300)
        try choose("Back to desk", in: menus.quick())
        XCTAssertEqual(engine.state, .desk)
        engine.setMeeting(true)
        try choose("Resume now", in: menus.quick())
        XCTAssertTrue(engine.isRunning)
        var opened: [String] = []
        menus.openPanel = { opened.append("panel") }
        menus.openSettings = { opened.append("settings") }
        menus.quit = { opened.append("quit") }
        for title in ["Open Stanza", "Settings…", "Quit Stanza"] { try choose(title, in: menus.quick()) }
        XCTAssertEqual(opened, ["panel", "settings", "quit"])
    }

    func testOptionsMenuIsShortAndItsEntriesWork() throws {
        XCTAssertEqual(titles(menus.options(formShown: false)),
                       ["Stand up", "Pause for…", "Restart 25 min", "—", "Choose one thing for today…", "—", "Settings…", "Quit Stanza"])
        try choose("Choose one thing for today…", in: menus.options(formShown: false))
        XCTAssertEqual(preferences.page, .choose)
        // The form covers the buttons of the panel, so the menu has them.
        XCTAssertEqual(Array(titles(menus.options(formShown: true)).prefix(2)), ["Start break", "Pause"])
        preferences.page = .timer
        engine.startThing("Draft")
        try choose("Change your one thing…", in: menus.options(formShown: false))
        XCTAssertEqual(preferences.page, .change)
        try choose("Mark as done", in: menus.options(formShown: false))
        XCTAssertEqual(engine.oneThing.finished, "Draft")
        XCTAssertTrue(titles(menus.options(formShown: false)).contains("Choose the next thing…"))
        try choose("Mark as not done", in: menus.options(formShown: false))
        XCTAssertEqual(engine.oneThing.current, "Draft")
        try choose("Clear your one thing", in: menus.options(formShown: false))
        XCTAssertNil(engine.oneThing.current)
        try choose("Stand up", in: menus.options(formShown: false))
        XCTAssertEqual(engine.posture, .standing)
        try choose("Pause for…", "30 minutes", in: menus.options(formShown: false))
        XCTAssertEqual(engine.pauseReason, .timed)
        engine.start()
        advance(300)
        try choose("Restart 25 min", in: menus.options(formShown: false))
        XCTAssertEqual(engine.currentSeconds, 1500)
        advance(1500)
        let close = try XCTUnwrap(menus.options(formShown: false).item(withTitle: "Close reminder"))
        XCTAssertEqual(close.keyEquivalent, ".")
        try choose("Close reminder", in: menus.options(formShown: false))
        XCTAssertTrue(engine.reminderDismissed)
        engine.takeBreak()
        for shown in [false, true] {
            XCTAssertFalse(titles(menus.options(formShown: shown)).contains("Back to desk"))
        }
        var opened = false
        menus.openSettings = { opened = true }
        try choose("Settings…", in: menus.options(formShown: false))
        XCTAssertTrue(opened)
    }

    // MARK: - Settings

    private let keys = ["sounds", "teams", "showSeconds", "panelShortcut", "cornerCards", "thingOnCard"]

    /// Keeps the settings of the test runner as they were.
    private func keepingDefaults(_ body: () throws -> Void) rethrows {
        let before = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { UserDefaults.standard.set(value, forKey: key) } }
        try body()
    }

    func testSettingsOfOlderVersionsAreRead() {
        keepingDefaults {
            keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            let fresh = Preferences()
            XCTAssertEqual(fresh.sounds, .reminders)
            XCTAssertTrue(fresh.calls && fresh.showSeconds && fresh.shortcut && fresh.thingOnCard)
            XCTAssertFalse(fresh.corner)
            UserDefaults.standard.set("Reminders and break end", forKey: "sounds")
            for key in ["teams", "showSeconds", "panelShortcut", "thingOnCard"] { UserDefaults.standard.set(false, forKey: key) }
            UserDefaults.standard.set(true, forKey: "cornerCards")
            let saved = Preferences()
            XCTAssertEqual(saved.sounds, .both)
            XCTAssertFalse(saved.calls || saved.showSeconds || saved.shortcut || saved.thingOnCard)
            XCTAssertTrue(saved.corner)
        }
    }

    /// Presses every control of every page, in the real window.
    @MainActor func testEverySettingWorks() throws {
        try keepingDefaults {
            keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            let preferences = Preferences()
            var registered = 0
            preferences.updateShortcut = { registered += 1 }
            @MainActor func window(_ page: SettingsPage) -> SettingsWindow {
                let window = SettingsWindow(engine: engine, preferences: preferences, page: page)
                window.orderFrontRegardless()
                settle()
                return window
            }
            func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.25)) }
            @MainActor func press(_ label: String, _ window: NSWindow, line: UInt = #line) throws {
                let item = try XCTUnwrap(Screen.elements(in: window).first {
                    $0.label == label && ["AXButton", "AXCheckBox"].contains($0.role)
                }, "\(label) not found in \(Screen.elements(in: window).map { $0.label + " " + $0.role })", line: line)
                XCTAssertTrue(item.press(), label, line: line)
                settle()
            }

            let general = window(.general)
            XCTAssertEqual(general.frame.size, SettingsView.size)
            try press("Show seconds in the menu bar", general)
            XCTAssertFalse(preferences.showSeconds)
            XCTAssertNotNil(Screen.element("Open Stanza when you log in", in: general))
            try press("Reminders", general)
            XCTAssertNotNil(Screen.element("Sound: Off", in: general), "The sidebar opens the page")
            general.close()

            let reminders = window(.reminders)
            try press("Small card, In the corner", reminders)
            XCTAssertTrue(preferences.corner)
            try press("Whole screen, The break covers it", reminders)
            XCTAssertFalse(preferences.corner)
            try press("Show your one thing on reminders", reminders)
            XCTAssertFalse(preferences.thingOnCard)
            for (title, choice) in [("Both", SoundChoice.both), ("Off", .off), ("Reminders", .reminders), ("Off", .off)] {
                try press("Sound: " + title, reminders)
                XCTAssertEqual(preferences.sounds, choice)
            }
            reminders.close()

            let rhythm = window(.rhythm)
            try press("Alternate sitting and standing", rhythm)
            XCTAssertTrue(engine.rhythm.enabled)
            try press("Sitting sessions: 2", rhythm)
            try press("Standing sessions: 4", rhythm)
            XCTAssertEqual([engine.rhythm.sitSessions, engine.rhythm.standSessions], [2, 4])
            try press("Reset", rhythm)
            XCTAssertEqual([engine.rhythm.sitSessions, engine.rhythm.standSessions], [3, 1])
            let long = engine.rhythm.pomodoroLongBreak
            try press("Long breaks", rhythm)
            XCTAssertEqual(engine.rhythm.pomodoroLongBreak, !long)
            rhythm.close()

            let calls = window(.calls)
            try press("Pause for calls", calls)
            XCTAssertFalse(preferences.calls)
            calls.close()

            let keyboard = window(.keys)
            try press("Open the panel from every app", keyboard)
            XCTAssertFalse(preferences.shortcut)
            XCTAssertEqual(registered, 1)
            keyboard.cancelOperation(nil)
            XCTAssertFalse(keyboard.isVisible, "Escape closes the window")

            let saved = Preferences()
            XCTAssertFalse(saved.showSeconds || saved.calls || saved.shortcut || saved.thingOnCard)
            XCTAssertEqual(saved.sounds, .off)
        }
    }
}
