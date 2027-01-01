import AppKit
import SwiftUI
import XCTest
@testable import StandingDeskTimer

/// The break can only be skipped by holding for three seconds.
final class BreakHoldTests: XCTestCase {
    var date = Date(timeIntervalSinceReferenceDate: 700_000_000)
    var uptime: TimeInterval = 1000
    var pressed = true
    var engine: TimerEngine!
    var hold: BreakHold!
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUp() {
        engine = TimerEngine(stateFileURL: directory.appendingPathComponent("state.json"), settings: .patient)
        engine.now = { [unowned self] in self.date }
        engine.restoreState()
        engine.takeBreak()
        pressed = true
        hold = BreakHold(engine: engine)
        hold.clock = { [unowned self] in self.uptime }
        hold.pointerIsDown = { [unowned self] in self.pressed }
    }

    override func tearDown() {
        hold.cancel()
        try? FileManager.default.removeItem(at: directory)
    }

    /// Time as it passes while the app runs: a look every tenth of a second.
    private func wait(_ seconds: TimeInterval, _ each: () -> Void = {}) {
        for _ in 0..<Int((seconds * 10).rounded()) {
            uptime += 0.1
            date.addTimeInterval(0.1)
            each()
            hold.look()
        }
    }

    func testOneSecondDoesNothingAndThreeSecondsEndTheBreak() {
        for source in [BreakHold.Source.pointer, .escape] {
            hold.begin(source)
            wait(1)
            hold.end(source)
            XCTAssertFalse(hold.isHeld)
            wait(4)
            XCTAssertEqual(engine.state, .away)
            hold.begin(source)
            wait(2.8)
            XCTAssertEqual(engine.state, .away)
            XCTAssertTrue(hold.isHeld)
            wait(0.3)
            XCTAssertEqual(engine.state, .desk)
            XCTAssertEqual(engine.currentSeconds, 1500)
            XCTAssertFalse(hold.isHeld)
            engine.takeBreak()
        }
    }

    func testShortHoldsDoNotAddUp() {
        for _ in 0..<5 {
            hold.begin(.pointer)
            wait(1)
            hold.end(.pointer)
        }
        XCTAssertEqual(engine.state, .away)
    }

    func testLostMouseUpEndsTheHold() {
        hold.begin(.pointer)
        wait(1)
        pressed = false
        wait(3)
        XCTAssertFalse(hold.isHeld)
        XCTAssertEqual(engine.state, .away)
    }

    func testStreamDeckHoldNeedsItsMessages() {
        hold.begin(.streamDeck)
        wait(1)
        XCTAssertFalse(hold.isHeld, "Silence means that the key is up")
        XCTAssertEqual(engine.state, .away)
        hold.begin(.streamDeck)
        wait(3.1) { hold.begin(.streamDeck) }
        XCTAssertEqual(engine.state, .desk)
    }

    func testTimeInWhichTheAppWasStuckDoesNotCount() {
        hold.begin(.escape)
        wait(1)
        uptime += 20
        hold.look()
        XCTAssertEqual(engine.state, .away)
        wait(1.5)
        XCTAssertEqual(engine.state, .away)
        wait(0.6)
        XCTAssertEqual(engine.state, .desk)
    }

    func testAnotherSourceCannotStealOrEndAHold() {
        hold.begin(.pointer)
        wait(2)
        hold.begin(.escape)
        hold.end(.escape)
        XCTAssertEqual(hold.source, .pointer)
        wait(1.1)
        XCTAssertEqual(engine.state, .desk)
    }

    func testCallPauseOrFinishedBreakEndTheHold() {
        hold.begin(.escape)
        wait(1)
        engine.setMeeting(true)
        wait(0.1)
        XCTAssertFalse(hold.isHeld)
        engine.setMeeting(false)
        hold.begin(.escape)
        wait(1)
        engine.pause()
        wait(3)
        XCTAssertFalse(hold.isHeld)
        XCTAssertEqual(engine.pauseReason, .manual)
        engine.start()
        XCTAssertEqual(engine.state, .away)
        // A finished break needs no hold. The next input starts desk time.
        date.addTimeInterval(400)
        hold.begin(.escape)
        XCTAssertFalse(hold.isHeld)
        engine.tick(idle: 0)
        XCTAssertEqual(engine.state, .desk)
        hold.begin(.escape)
        XCTAssertFalse(hold.isHeld)
    }

    func testFinishedBreakStartsDeskTimeWithTheNextInput() {
        date.addTimeInterval(301)
        engine.tick(idle: 301)
        XCTAssertEqual(engine.state, .away)
        XCTAssertEqual(engine.caption, "Break complete")
        date.addTimeInterval(60)
        engine.tick(idle: 361)
        XCTAssertEqual(engine.state, .away)
        date.addTimeInterval(1)
        engine.tick(idle: 0.2)
        XCTAssertEqual(engine.state, .desk)
        XCTAssertEqual(engine.currentSeconds, 1500)
    }

    /// The real windows: mouse, Escape and every other key on the break screen.
    @MainActor func testBreakWindowsOnlyEndWithAHold() async throws {
        _ = NSApplication.shared
        engine.backToDesk()
        let preferences = Preferences()
        let corner = preferences.corner
        defer { preferences.corner = corner }
        preferences.corner = false
        let controller = BreakAlertController(engine: engine, preferences: preferences, hold: hold)
        XCTAssertTrue(controller.screens.isEmpty)
        engine.takeBreak()
        try await Task.sleep(nanoseconds: 900_000_000)
        XCTAssertEqual(Set(controller.screens.map { "\($0.frame)" }), Set(NSScreen.screens.map { "\($0.frame)" }))
        XCTAssertNil(controller.card)
        let window = try XCTUnwrap(controller.screens.first)
        XCTAssertGreaterThan(window.level.rawValue, NSWindow.Level.mainMenu.rawValue, "It covers the menu bar")

        func key(_ type: NSEvent.EventType, _ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = [], repeating: Bool = false) throws {
            window.sendEvent(try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: repeating, keyCode: code)))
        }
        for (characters, code, flags) in [("1", 18, .command), (".", 47, .command), ("w", 13, .command), ("\r", 36, []), (" ", 49, [])]
            as [(String, UInt16, NSEvent.ModifierFlags)] {
            try key(.keyDown, characters, code, flags)
            try key(.keyUp, characters, code, flags)
        }
        XCTAssertEqual(engine.state, .away)

        try key(.keyDown, "\u{1b}", 53)
        wait(1) { try? key(.keyDown, "\u{1b}", 53, repeating: true) }
        XCTAssertTrue(hold.isHeld)
        try key(.keyUp, "\u{1b}", 53)
        XCTAssertFalse(hold.isHeld)
        try key(.keyDown, "\u{1b}", 53)
        window.resignKey()
        XCTAssertFalse(hold.isHeld, "Another window took the keyboard, so the key-up would get lost")

        // The keys above worked at once. The mouse waits for the buttons to come in.
        try await Task.sleep(nanoseconds: UInt64(max(0, window.deafUntil.timeIntervalSinceNow) * 1e9))
        let skip = try XCTUnwrap(Screen.element("Skip break", in: window))
        try Screen.click(skip.center, in: window)
        XCTAssertFalse(hold.isHeld)
        XCTAssertEqual(engine.state, .away)
        try Screen.mouse(.leftMouseDown, skip.center, in: window)
        XCTAssertEqual(hold.source, .pointer)
        // A screen that is unplugged takes the button with it.
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(engine.state, .away)
        wait(3.1)
        XCTAssertEqual(engine.state, .desk)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(controller.screens.isEmpty)
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertFalse(window.isVisible)
    }

    /// Only the screen you used last has words. With one screen this still checks the order and the free choice.
    @MainActor func testOtherScreensShowWhatYouChose() async throws {
        _ = NSApplication.shared
        let preferences = Preferences()
        let (corner, others) = (preferences.corner, preferences.otherScreens)
        defer { preferences.corner = corner; preferences.otherScreens = others }
        preferences.corner = false
        engine.backToDesk()
        let controller = BreakAlertController(engine: engine, preferences: preferences, hold: hold)
        let active = try XCTUnwrap(NSScreen.screens.last)
        controller.activeScreen = { active }
        for look in OtherScreens.allCases {
            preferences.otherScreens = look
            engine.takeBreak()
            try await Task.sleep(nanoseconds: 300_000_000)
            XCTAssertEqual(controller.screens.first?.frame, active.frame)
            XCTAssertEqual(controller.screens.count, look == .free ? 1 : NSScreen.screens.count)
            for (i, screen) in controller.screens.enumerated() {
                XCTAssertEqual(Screen.element("Skip break", in: screen) != nil, i == 0 || look == .same, "\(look), screen \(i)")
            }
            engine.backToDesk()
            try await Task.sleep(nanoseconds: 100_000_000)
            XCTAssertTrue(controller.screens.isEmpty)
        }
    }

    /// The break screen takes a moment to fade. It keeps its picture, also when the card for the new position comes at once.
    @MainActor func testFadingBreakKeepsItsPicture() async throws {
        _ = NSApplication.shared
        let preferences = Preferences()
        let corner = preferences.corner
        defer { preferences.corner = corner }
        preferences.corner = false
        engine.backToDesk()
        engine.updateRhythm(enabled: true)
        let controller = BreakAlertController(engine: engine, preferences: preferences, hold: hold)
        date.addTimeInterval(Double(engine.deskSeconds) - 30)
        engine.tick()
        engine.takeBreak()
        try await Task.sleep(nanoseconds: 300_000_000)
        let (total, next) = (controller.screen.total, controller.screen.pendingPosture)
        XCTAssertNotNil(next)
        engine.backToDesk()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(controller.model.kind, .posture)
        XCTAssertNotEqual(controller.model.total, total)
        XCTAssertEqual(controller.screen.kind, .onBreak)
        XCTAssertEqual(controller.screen.total, total)
        XCTAssertEqual(controller.screen.pendingPosture, next)
        engine.closePostureCard()
    }

    @MainActor func testCallAndCornerStyleLeaveTheScreensFree() async throws {
        _ = NSApplication.shared
        let preferences = Preferences()
        let corner = preferences.corner
        defer { preferences.corner = corner }
        preferences.corner = false
        let controller = BreakAlertController(engine: engine, preferences: preferences, hold: hold)
        XCTAssertFalse(controller.screens.isEmpty)
        engine.setMeeting(true)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(controller.screens.isEmpty)
        engine.setMeeting(false)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(controller.screens.isEmpty)
        engine.backToDesk()
        try await Task.sleep(nanoseconds: 100_000_000)
        preferences.corner = true
        engine.takeBreak()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(controller.screens.isEmpty)
        XCTAssertNotNil(controller.card)
        engine.backToDesk()
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertNil(controller.card)
    }

    /// The whole way in the real windows: card, break by itself, snooze on the break screen, new position.
    @MainActor func testCardThenBreakThenSnoozeThenPosition() async throws {
        _ = NSApplication.shared
        engine = TimerEngine(stateFileURL: directory.appendingPathComponent("usual.json"))
        engine.now = { [unowned self] in self.date }
        engine.restoreState()
        engine.updateRhythm(enabled: true)
        hold = BreakHold(engine: engine)
        hold.clock = { [unowned self] in self.uptime }
        hold.pointerIsDown = { [unowned self] in self.pressed }
        let preferences = Preferences()
        let corner = preferences.corner
        defer { preferences.corner = corner }
        preferences.corner = false
        let controller = BreakAlertController(engine: engine, preferences: preferences, hold: hold)
        func pass(_ seconds: Double, idle: Double = 0) async throws {
            date.addTimeInterval(seconds)
            engine.tick(idle: idle)
            try await Task.sleep(nanoseconds: 450_000_000)
        }
        try await pass(2940)
        let card = try XCTUnwrap(controller.card)
        XCTAssertNotNil(Screen.element("Break coming up", in: card))
        let ten = try XCTUnwrap(Screen.element("Snooze for 10 minutes", in: card)).center
        try Screen.click(ten, in: card)
        XCTAssertFalse(engine.snoozed, "A click is not enough")
        try await pass(60)
        XCTAssertNil(controller.card)
        XCTAssertEqual(controller.screens.count, NSScreen.screens.count)
        let screen = try XCTUnwrap(controller.screens.first)
        XCTAssertNotNil(Screen.element("Take a short walk", in: screen))
        XCTAssertNil(Screen.element("Undo break", in: screen))
        let five = try XCTUnwrap(Screen.element("Snooze for 5 minutes", in: screen)).center
        // The mouse waits for the buttons to come in.
        try await Task.sleep(nanoseconds: UInt64(max(0, screen.deafUntil.timeIntervalSinceNow) * 1e9))
        try Screen.mouse(.leftMouseDown, five, in: screen)
        wait(2.1)
        XCTAssertEqual(engine.state, .desk)
        XCTAssertTrue(engine.snoozed)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(controller.screens.isEmpty)
        try await pass(240)
        try await pass(60)
        try await pass(301, idle: 301)
        XCTAssertNotNil(Screen.element("Stand up next", in: try XCTUnwrap(controller.screens.first)))
        try await pass(1)
        XCTAssertTrue(controller.screens.isEmpty)
        let position = try XCTUnwrap(controller.card)
        XCTAssertNotNil(Screen.element("Now stand up", in: position))
        try Screen.click(try XCTUnwrap(Screen.element("Done", in: position)).center, in: position)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertNil(controller.card)
        XCTAssertEqual(engine.posture, .standing)
    }

    func testSnoozeNeedsTwoSecondsAndItsOwnButton() {
        engine.backToDesk()
        hold.begin(.pointer, .snooze(10))
        XCTAssertFalse(hold.isHeld, "Nothing to snooze yet")
        date.addTimeInterval(1500)
        engine.tick()
        hold.begin(.pointer, .skip)
        XCTAssertFalse(hold.isHeld, "No break to skip")
        hold.begin(.pointer, .snooze(10))
        XCTAssertTrue(hold.holds(.snooze(10)))
        XCTAssertFalse(hold.holds(.snooze(5)))
        XCTAssertTrue(engine.isBeingSnoozed())
        wait(1.8)
        XCTAssertTrue(engine.isBreakDue)
        wait(0.3)
        XCTAssertEqual(engine.currentSeconds, 600)
        XCTAssertFalse(engine.isBeingSnoozed())
    }

    func testHoldTimesFollowTheSettings() {
        var settings = engine.settings
        settings.skipHold = 5
        engine.apply(settings)
        hold.begin(.pointer)
        wait(4.8)
        XCTAssertEqual(engine.state, .away)
        wait(0.3)
        XCTAssertEqual(engine.state, .desk)
    }

    func testHangGuardActsOnlyWhenTheMainThreadStops() {
        let hang = expectation(description: "hang")
        let guardian = HangGuard { hang.fulfill() }
        guardian.start()
        // The main thread is busy for good: nothing answers the guard.
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(description: "answers")], timeout: 3), .timedOut)
        Thread.sleep(forTimeInterval: 11)
        wait(for: [hang], timeout: 1)

        let calm = expectation(description: "no hang")
        calm.isInverted = true
        let other = HangGuard { calm.fulfill() }
        other.start()
        wait(for: [calm], timeout: 11)
        other.stop()
    }
}
