import XCTest
import SwiftUI
@testable import StandingDeskTimer

/// The real views: every button reacts where it is drawn, and every state can be drawn.
final class AppearanceTests: XCTestCase {
    private var now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!
    private let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func tearDown() { try? FileManager.default.removeItem(at: temporary) }

    private func timer(_ elapsed: Double = 0, rhythm: Bool = false, thing: String? = nil, enough: Bool = true) -> TimerEngine {
        let engine = TimerEngine(stateFileURL: temporary.appendingPathComponent(UUID().uuidString))
        engine.now = { [unowned self] in self.now }
        engine.restoreState()
        if rhythm { engine.updateRhythm(enabled: true, sit: 1, stand: 1, pomodoroLongBreak: true) }
        if let thing { engine.startThing(thing) } else if enough { engine.setEnoughForToday(true) }
        now.addTimeInterval(elapsed)
        engine.tick()
        return engine
    }

    private func onBreak(_ desk: Double, _ away: Double, rhythm: Bool = false, thing: String? = nil) -> TimerEngine {
        let engine = timer(desk, rhythm: rhythm, thing: thing)
        engine.takeBreak()
        now.addTimeInterval(away)
        engine.tick(idle: 1000)
        return engine
    }

    // MARK: - Clicks

    @MainActor private func show<V: View>(_ view: V) async throws -> CardPanel {
        let host = FirstClickHostingView(rootView: view)
        let panel = CardPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.orderFrontRegardless()
        try await Task.sleep(nanoseconds: 250_000_000)
        return panel
    }

    /// One click in the middle, and one close to each end of the drawn button.
    @MainActor private func click(_ label: String, in panel: NSWindow, line: UInt = #line, _ worked: () -> Bool) async throws {
        for part in [0.5, 0.06, 0.94] {
            try await Task.sleep(nanoseconds: 60_000_000) // The view follows a change of the test itself.
            let button = try XCTUnwrap(Screen.element(label, in: panel),
                                       "\(label) is missing in \(Screen.elements(in: panel).map(\.label))", line: line)
            try Screen.click(NSPoint(x: button.frame.minX + button.frame.width * part, y: button.frame.midY), in: panel)
            try await Task.sleep(nanoseconds: 120_000_000)
            XCTAssertTrue(worked(), "\(label) at \(part)", line: line)
        }
    }

    @MainActor func testEveryButtonOfTheCardsWorksWhereItIsDrawn() async throws {
        _ = NSApplication.shared
        for compact in [false, true] {
            let model = CardModel()
            model.compact = compact
            model.thing.choose("Draft", at: now)
            var log: [String] = []
            func logged(_ entry: String) -> () -> Bool { { defer { log = [] }; return log == [entry] } }
            let actions = CardActions(start: { log.append("start") }, snooze: { log.append("snooze \($0)") },
                                      length: { log.append("length \($0)") }, close: { log.append("close") },
                                      undo: { log.append("undo") }, check: { log.append("check") },
                                      toggleSkip: { log.append("skip") })
            let hold = BreakHold(allowed: { true }, done: {})
            var panel = try await show(CardView(model: model, hold: hold, actions: actions).padding(Glass.shadowRoom))
            XCTAssertEqual(panel.frame.width, (compact ? CardView.cornerWidth : CardView.width) + 2 * Glass.shadowRoom)
            try await click("Start break", in: panel, logged("start"))
            for minutes in [5, 10, 15] { try await click("Snooze for \(minutes) minutes", in: panel, logged("snooze \(minutes)")) }
            // The × is only there while the pointer is on the card.
            XCTAssertFalse(model.pointed)
            try Screen.enter(panel)
            try await Task.sleep(nanoseconds: 300_000_000)
            XCTAssertTrue(model.pointed)
            try await click("Close reminder", in: panel, logged("close"))
            try Screen.click(try XCTUnwrap(Screen.element("Mark as done", in: panel)).center, in: panel)
            try await Task.sleep(nanoseconds: 800_000_000)
            XCTAssertEqual(log, ["check"])
            log = []
            model.pointed = false
            try await Task.sleep(nanoseconds: 300_000_000)
            panel.orderOut(nil)

            model.kind = .onBreak
            model.seconds = 290
            model.total = 300
            model.pendingPosture = .standing
            model.canUndoBreak = true
            if !compact {
                let size = CGSize(width: 1440, height: 900)
                panel = try await show(BreakScreen(model: model, hold: hold, size: size, actions: actions))
                XCTAssertEqual(panel.frame.size, size)
            } else {
                panel = try await show(CardView(model: model, hold: hold, actions: actions).padding(Glass.shadowRoom))
            }
            try await click("Undo break", in: panel, logged("undo"))
            try await click("Stay sitting", in: panel, logged("skip"))
            for minutes in [2, 5, 15] { try await click("Break for \(minutes) minutes", in: panel, logged("length \(minutes)")) }
            hold.pointerIsDown = { true }
            let skip = try XCTUnwrap(Screen.element("Skip break", in: panel))
            for part in [0.5, 0.04, 0.96] {
                let point = NSPoint(x: skip.frame.minX + skip.frame.width * part, y: skip.center.y)
                try Screen.mouse(.leftMouseDown, point, in: panel)
                XCTAssertEqual(hold.source, .pointer, "at \(part)")
                try Screen.mouse(.leftMouseUp, point, in: panel)
                XCTAssertFalse(hold.isHeld)
            }
            XCTAssertEqual(log, [])
            panel.orderOut(nil)
        }
    }

    @MainActor func testEveryButtonOfThePanelWorksWhereItIsDrawn() async throws {
        _ = NSApplication.shared
        let preferences = Preferences()
        func open(_ engine: TimerEngine, _ hold: BreakHold? = nil) async throws -> CardPanel {
            try await show(MenuView(engine: engine, preferences: preferences, hold: hold))
        }
        // Each click gets the same start: the state is put back after it.
        func check(_ label: String, _ engine: TimerEngine, _ panel: NSWindow, line: UInt = #line,
                   reset: @escaping () -> Void, _ worked: @escaping () -> Bool) async throws {
            try await click(label, in: panel, line: line) { defer { reset() }; return worked() }
        }
        let desk = timer(300)
        var panel = try await open(desk)
        XCTAssertEqual(panel.frame.size, MenuView.windowSize)
        try await check("Pause", desk, panel, reset: desk.start) { desk.pauseReason == .manual }
        try await check("Start break", desk, panel, reset: desk.undoBreak) { desk.state == .away }
        try await check("Choose one thing for today", desk, panel, reset: { desk.setEnoughForToday(true) }) { !desk.oneThing.enough }
        XCTAssertNotNil(Screen.element("More actions and settings", in: panel))
        panel.orderOut(nil)

        let paused = timer(300)
        paused.pause()
        panel = try await open(paused)
        try await check("Resume", paused, panel, reset: { paused.pause() }) { paused.isRunning }
        panel.orderOut(nil)

        let call = timer(300)
        call.setMeeting(true)
        panel = try await open(call)
        try await check("Resume now", call, panel, reset: { call.setMeeting(false); call.setMeeting(true) }) { call.isRunning }
        panel.orderOut(nil)

        let due = timer(1600)
        due.dismiss()
        panel = try await open(due)
        func again() { due.restartTimer(); now.addTimeInterval(1600); due.tick(); due.dismiss() }
        for minutes in [5, 10, 15] {
            try await check("Snooze for \(minutes) minutes", due, panel, reset: again) { due.snoozed && due.intervalSeconds == minutes * 60 }
        }
        try await check("Start break", due, panel, reset: { due.backToDesk(); again() }) { due.state == .away }
        try await check("Restart 25", due, panel, reset: again) { due.currentSeconds == 1500 }
        panel.orderOut(nil)

        let early = timer(300, rhythm: true)
        early.takeBreak()
        let hold = BreakHold(engine: early)
        hold.pointerIsDown = { true }
        panel = try await open(early, hold)
        try await check("Undo break", early, panel, reset: early.takeBreak) { early.state == .desk }
        try await Task.sleep(nanoseconds: 100_000_000)
        let skip = try XCTUnwrap(Screen.element("Skip break", in: panel)).center
        try Screen.click(skip, in: panel)
        XCTAssertEqual(early.state, .away)
        try Screen.mouse(.leftMouseDown, skip, in: panel)
        XCTAssertEqual(hold.source, .pointer)
        hold.cancel()
        panel.orderOut(nil)

        let switching = onBreak(1500, 30, rhythm: true)
        panel = try await open(switching)
        try await check("Stay sitting", switching, panel, reset: switching.toggleSkipNextSwitch) { switching.skipNextSwitch }
        panel.orderOut(nil)

        let over = onBreak(0, 320)
        panel = try await open(over)
        try await check("Back to desk", over, panel, reset: { over.takeBreak(); self.now.addTimeInterval(320); over.tick(idle: 1000) }) {
            over.state == .desk
        }
        panel.orderOut(nil)

        // The forms.
        let asking = timer(300, enough: false)
        panel = try await open(asking)
        try await check("Not today", asking, panel, reset: { asking.setEnoughForToday(false) }) { asking.oneThing.enough }
        preferences.draft = "Draft"
        try await Task.sleep(nanoseconds: 200_000_000)
        try Screen.click(try XCTUnwrap(Screen.element("Start 25 min", in: panel)).center, in: panel)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(asking.oneThing.current, "Draft")
        try await check("Draft", asking, panel, reset: { preferences.page = .timer }) { preferences.page == .change }
        preferences.page = .change
        try await Task.sleep(nanoseconds: 200_000_000)
        try await check("Cancel", asking, panel, reset: { preferences.page = .change }) { preferences.page == .timer }
        try await check("Save", asking, panel, reset: { preferences.page = .change }) { preferences.page == .timer }
        asking.checkThing()
        preferences.page = .timer
        try await Task.sleep(nanoseconds: 200_000_000)
        try await check("Enough for today", asking, panel, reset: { asking.setEnoughForToday(false) }) { asking.oneThing.enough }
        panel.orderOut(nil)

        preferences.page = .welcome
        panel = try await open(desk)
        try await check("Use defaults", desk, panel, reset: { preferences.page = .welcome }) { preferences.page == .timer }
        try await check("Choose reminder", desk, panel, reset: { preferences.page = .welcome }) { preferences.page == .setup }
        preferences.page = .setup
        try await Task.sleep(nanoseconds: 200_000_000)
        try await check("Back", desk, panel, reset: { preferences.page = .setup }) { preferences.page == .welcome }
        try await check("Get started", desk, panel, reset: { preferences.page = .setup }) { preferences.page == .timer }
        preferences.page = .timer
        preferences.notice = .message("Test")
        try await Task.sleep(nanoseconds: 200_000_000)
        try await check("Close notice", desk, panel, reset: { preferences.notice = .message("Test") }) { preferences.notice == nil }
        panel.orderOut(nil)
    }

    // MARK: - Words

    private func light(_ rgb: SIMD3<Double>) -> Double {
        func channel(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(rgb.x) + 0.7152 * channel(rgb.y) + 0.0722 * channel(rgb.z)
    }

    private func contrast(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        let (x, y) = (light(a), light(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// The colour that is left when `color` lies on `ground`.
    private func laid(_ color: Color, on ground: SIMD3<Double>) throws -> SIMD3<Double> {
        let c = try XCTUnwrap(NSColor(color).usingColorSpace(.sRGB))
        let top = SIMD3(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
        return top * Double(c.alphaComponent) + ground * (1 - Double(c.alphaComponent))
    }

    func testWordsAreReadable() throws {
        for scheme in [ColorScheme.light, .dark] {
            let theme = Theme.of(scheme)
            let ground = try laid(theme.ground, on: .zero)
            for words in [theme.ink, theme.muted] {
                XCTAssertGreaterThanOrEqual(contrast(try laid(words, on: ground), ground), 4.5)
            }
            let button = try laid(theme.quiet, on: ground)
            XCTAssertGreaterThanOrEqual(contrast(try laid(theme.ink, on: button), button), 4.5)
            // The ring: in light the pale end is softer, and Increase Contrast deepens it. The digits say the same.
            for onBreak in [false, true] {
                let usual = try theme.ringColors(onBreak: onBreak, strong: false).map { contrast(try laid($0, on: ground), ground) }
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(usual.max()), 3)
                for color in theme.ringColors(onBreak: onBreak, strong: true) {
                    XCTAssertGreaterThanOrEqual(contrast(try laid(color, on: ground), ground), 3, "Increase Contrast, ring")
                }
            }
        }
        for color in Theme.strongColors {
            XCTAssertGreaterThanOrEqual(contrast(SIMD3(1, 1, 1), try laid(color, on: .zero)), 4.5, "Increase Contrast")
        }
        // The break screen, in the middle where the words are.
        let still = try XCTUnwrap(Glow.still)
        let picture = NSBitmapImageRep(cgImage: still)
        for x in stride(from: still.width / 5, to: still.width * 4 / 5, by: 8) {
            for y in stride(from: still.height / 4, to: still.height * 3 / 4, by: 8) {
                let c = try XCTUnwrap(picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                let ground = SIMD3(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
                for words in [Color.white, Color(hex: 0xCCD6FF), Color(hex: 0xFF9E8F)] {
                    XCTAssertGreaterThanOrEqual(contrast(try laid(words, on: ground), ground), 3, "Large words at \(x), \(y)")
                }
            }
        }
    }

    func testReminderLine() {
        func line(_ over: Int, interval: Int = 1500, snoozed: Bool = false, long: Bool = false, brief: Bool = false) -> String {
            TimerEngine.reminderLine(over: over, interval: interval, snoozed: snoozed, longBreak: long, brief: brief)
        }
        XCTAssertEqual(line(0), "25 minutes at your desk. A short walk helps.")
        XCTAssertEqual(line(119), "26 minutes at your desk. A short walk helps.")
        XCTAssertEqual(line(119, brief: true), "26 minutes at your desk.")
        XCTAssertEqual(line(2100), "1 h at your desk. A short walk helps.")
        XCTAssertEqual(line(4000), "1 h 31 min at your desk. A short walk helps.")
        XCTAssertEqual(line(10, interval: 300, snoozed: true), "Your snooze is over. A short walk helps.")
        XCTAssertEqual(line(130, interval: 300, snoozed: true), "2 min past your snooze. A short walk helps.")
        XCTAssertEqual(line(0, long: true), "25 minutes at your desk. Take a long break.")
    }

    // MARK: - Menu bar

    func testMenuBarRingFollowsTheClock() {
        XCTAssertEqual(MenuBarIcon(engine: timer(0)), MenuBarIcon(.desk, fraction: 1))
        XCTAssertEqual(MenuBarIcon(engine: timer(750)), MenuBarIcon(.desk, fraction: 0.5))
        XCTAssertEqual(MenuBarIcon(engine: timer(1510)).kind, .due)
        XCTAssertEqual(MenuBarIcon(engine: onBreak(0, 150)), MenuBarIcon(.away, fraction: 0.5))
        XCTAssertEqual(MenuBarIcon(engine: onBreak(0, 320)).kind, .done)
        let paused = timer(750)
        paused.pause()
        XCTAssertEqual(MenuBarIcon(engine: paused), MenuBarIcon(.paused, fraction: 0.5))
        let call = timer(750)
        call.setMeeting(true)
        XCTAssertEqual(MenuBarIcon(engine: call).kind, .call)
        // One drawing for 25 seconds, not one each second.
        XCTAssertEqual(MenuBarIcon(engine: timer(751)), MenuBarIcon(engine: timer(774)))
        // Seven signs that differ in shape, all templates of one size.
        let images = [MenuBarIcon(.desk, fraction: 0.5), .init(.due), .init(.away, fraction: 0.5), .init(.done), .init(.paused, fraction: 0.5), .init(.call)].map { $0.image() }
        XCTAssertEqual(Set(images.map { $0.tiffRepresentation }).count, images.count)
        for image in images {
            XCTAssertTrue(image.isTemplate)
            XCTAssertEqual(image.size, NSSize(width: 19, height: 18))
            XCTAssertNotNil(image.accessibilityDescription)
        }
    }

    // MARK: - Pictures

    /// Draws every state once. Set STANZA_PREVIEWS to a folder to keep the pictures.
    /// A view that is drawn outside the screen has no blur, so the glass looks flat there.
    @MainActor func testAppearance() throws {
        _ = NSApplication.shared
        let desk = Preferences(), choose = Preferences(), change = Preferences(), welcome = Preferences(), setup = Preferences(), notice = Preferences()
        choose.page = .choose
        change.page = .change
        welcome.page = .welcome
        setup.page = .setup
        notice.notice = .login
        let text = "Finish the slides"
        let paused = timer(378), until = timer(378), call = timer(378), closed = timer(1690), checked = timer(378, thing: text), snoozed = timer(1500)
        paused.pause()
        until.pause(minutes: 15)
        call.setMeeting(true)
        closed.dismiss()
        checked.checkThing()
        snoozed.snooze(minutes: 10)
        let early = timer(900)
        early.takeBreak()
        let rows: [[(TimerEngine, Preferences)]] = [
            [(timer(378, thing: text), desk), (timer(1690, thing: text), desk), (closed, desk), (snoozed, desk), (timer(378, rhythm: true), desk)],
            [(onBreak(1500, 92, rhythm: true, thing: text), desk), (onBreak(0, 92), desk), (onBreak(1500, 371, rhythm: true), desk), (onBreak(0, 371), desk), (early, desk)],
            [(paused, desk), (until, desk), (call, desk), (timer(378), notice), (timer(1690), notice)],
            [(timer(378, enough: false), desk), (checked, desk), (timer(378, thing: text), change), (onBreak(0, 92), choose), (timer(378), welcome)],
            [(timer(378), setup)]
        ]
        for scheme in [ColorScheme.light, .dark] {
            let name = scheme == .light ? "light" : "dark"
            let panels = VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(rows[row].indices, id: \.self) { MenuView(engine: rows[row][$0].0, preferences: rows[row][$0].1) }
                    }
                }
            }
            try render(panels.background(Color.gray.opacity(0.3)).environment(\.colorScheme, scheme), "panels-" + name)
            let settings = HStack(spacing: 16) {
                ForEach(SettingsPage.allCases) {
                    SettingsView(engine: self.timer(rhythm: true), preferences: desk, page: $0)
                        .frame(width: SettingsView.size.width, height: SettingsView.size.height)
                }
            }
            try render(settings.environment(\.colorScheme, scheme), "settings-" + name)
        }
        let model = CardModel()
        model.kind = .onBreak
        model.total = 300
        model.wallClock = "14:20"
        for (name, seconds) in [("walk", 288), ("far", 200), ("over", 0)] {
            model.seconds = seconds
            model.cue = .at(elapsed: 300 - seconds)
            for (shape, size) in [("wide", CGSize(width: 1720, height: 720)), ("tall", CGSize(width: 540, height: 960))] {
                try render(BreakScreen(model: model, hold: BreakHold(allowed: { true }, done: {}), size: size, actions: CardActions()),
                           "break-\(name)-\(shape)")
            }
        }
    }

    @MainActor private func render<V: View>(_ view: V, _ name: String) throws {
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        defer { window.contentView = nil }
        // Always twice the size, also on a Mac without a Retina screen.
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(host.bounds.width) * 2, pixelsHigh: Int(host.bounds.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        XCTAssertGreaterThan(rep.pixelsWide, 0)
        if let path = ProcessInfo.processInfo.environment["STANZA_PREVIEWS"] {
            let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
        }
    }
}
