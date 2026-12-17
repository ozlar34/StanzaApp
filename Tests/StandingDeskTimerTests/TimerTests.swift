import XCTest
import AppKit
@testable import StandingDeskTimer

final class TimerTests: XCTestCase {
    var date = Date(timeIntervalSinceReferenceDate: 700000000)
    var engine: TimerEngine!
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUp() {
        reload()
    }
    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }
    private func reload() {
        engine = TimerEngine(stateFileURL: directory.appendingPathComponent("state.json"))
        engine.now = { [unowned self] in self.date }
        engine.restoreState()
    }
    private func advance(_ seconds: Double, idle: Double = 0, held: Bool = false) {
        date.addTimeInterval(seconds)
        engine.tick(idle: idle, displayHeld: held)
    }

    func testPostureCorrectionAndAcceptance() {
        advance(400)
        engine.setPosture(.standing)
        XCTAssertEqual(engine.currentSeconds, 1100)
        advance(1102)
        XCTAssertTrue(engine.isBreakDue)
        engine.setPosture(.sitting)
        XCTAssertEqual(engine.currentSeconds, 1500)
        XCTAssertFalse(engine.reminderVisible)
        advance(1500)
        engine.setPosture(.standing)
        XCTAssertEqual(engine.currentSeconds, 1500)
        XCTAssertEqual(engine.posture, .standing)
    }

    func testSnoozeFromNow() {
        advance(1580)
        engine.snooze()
        XCTAssertEqual(engine.caption, "Reminder in")
        advance(299)
        XCTAssertFalse(engine.reminderVisible)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testSnoozeForChosenMinutes() {
        advance(1500)
        engine.snooze(minutes: 15)
        XCTAssertEqual(engine.currentSeconds, 900)
        advance(899)
        XCTAssertFalse(engine.reminderVisible)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testReminderStaysVisibleUntilDismissed() {
        var chimes = 0
        engine.onPhaseDue = { chimes += 1 }
        advance(1500)
        XCTAssertTrue(engine.reminderVisible)
        advance(21)
        XCTAssertTrue(engine.reminderVisible)
        advance(600, idle: 600)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertTrue(engine.isBreakDue)
        engine.dismiss()
        XCTAssertFalse(engine.reminderVisible)
        advance(600)
        XCTAssertFalse(engine.reminderVisible)
        XCTAssertEqual(chimes, 1)
    }

    func testDismissalSurvivesRelaunch() {
        advance(1501)
        engine.dismiss()
        reload()
        advance(650)
        XCTAssertFalse(engine.reminderVisible)
        XCTAssertTrue(engine.isBreakDue)
    }

    func testMeetingFreezesAndDoesNotCreditMovement() {
        advance(1495)
        engine.setMeeting(true)
        advance(1800, idle: 1700)
        XCTAssertEqual(engine.currentSeconds, 5)
        XCTAssertEqual(engine.pauseReason, .meeting)
        engine.setMeeting(false)
        advance(6)
        XCTAssertFalse(engine.reminderVisible)
        advance(54)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testMeetingInterruptsVisibleCard() {
        var chimes = 0
        engine.onPhaseDue = { chimes += 1 }
        advance(1501)
        engine.setMeeting(true)
        XCTAssertFalse(engine.reminderVisible)
        engine.setMeeting(false)
        advance(60)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(chimes, 1)
    }

    func testManualPauseSurvivesCallsLockAndRelaunch() {
        advance(345)
        engine.pause()
        engine.setMeeting(true)
        engine.systemPause()
        advance(900)
        engine.systemResume()
        engine.setMeeting(false)
        reload()
        XCTAssertEqual(engine.pauseReason, .manual)
        engine.start()
        XCTAssertEqual(engine.currentSeconds, 1155)
    }

    func testTimedPauseRestoresAndYieldsToMeeting() {
        advance(50)
        engine.pause(minutes: 30)
        advance(500)
        reload()
        XCTAssertEqual(engine.pauseReason, .timed)
        engine.setMeeting(true)
        advance(1300)
        XCTAssertEqual(engine.pauseReason, .meeting)
        engine.setMeeting(false)
        XCTAssertTrue(engine.isRunning)
        XCTAssertEqual(engine.currentSeconds, 1450)
    }

    func testOverrideUntilCallEnds() {
        engine.setMeeting(true)
        engine.start()
        advance(1)
        engine.setMeeting(true)
        XCTAssertTrue(engine.isRunning)
        engine.setMeeting(false)
        engine.setMeeting(true)
        XCTAssertEqual(engine.pauseReason, .meeting)
    }

    func testIdleThenLockCountsOnce() {
        advance(950)
        advance(230, idle: 230)
        engine.systemPause(idleSeconds: 230)
        advance(75)
        engine.systemResume()
        XCTAssertEqual(engine.currentSeconds, 1500)
    }

    func testShortLockAndLongLunch() {
        advance(1000)
        engine.systemPause()
        advance(299)
        engine.systemResume()
        XCTAssertEqual(engine.currentSeconds, 500)
        engine.systemPause()
        advance(2400)
        engine.systemResume()
        XCTAssertEqual(engine.currentSeconds, 1500)
    }

    func testDeferWhileIdleThenReturn() {
        advance(1400)
        advance(101, idle: 101)
        XCTAssertFalse(engine.reminderVisible)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testNaturalBreakAndVideo() {
        advance(400, idle: 400, held: true)
        XCTAssertEqual(engine.state, .desk)
        advance(299, idle: 699)
        XCTAssertEqual(engine.state, .desk)
        advance(1, idle: 700)
        XCTAssertEqual(engine.state, .away)
        XCTAssertTrue(engine.breakHidden)
        advance(1200, idle: 1900)
        advance(1)
        XCTAssertEqual(engine.currentSeconds, 1500)
    }

    func testBreakSpansLockAndWaitsForInput() {
        engine.takeBreak()
        advance(40)
        engine.systemPause()
        advance(500)
        XCTAssertEqual(engine.state, .away)
        engine.systemResume()
        advance(1, idle: 501)
        XCTAssertEqual(engine.currentSeconds, -241)
        advance(1)
        XCTAssertEqual(engine.state, .desk)
    }

    func testShortWalkAndHiddenBreak() {
        engine.takeBreak()
        engine.dismiss()
        advance(20)
        reload()
        XCTAssertTrue(engine.breakHidden)
        XCTAssertEqual(engine.currentSeconds, 280)
        engine.backToDesk()
        XCTAssertEqual(engine.currentSeconds, 1500)
    }

    func testLegacyState() throws {
        let data = #"{"state":"standing","currentSeconds":96,"isRunning":true,"savedAt":700000000}"#
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(data.utf8).write(to: directory.appendingPathComponent("state.json"))
        advance(12)
        reload()
        XCTAssertEqual(engine.state, .away)
        XCTAssertEqual(engine.currentSeconds, 84)
    }

    func testDelayedCallbacksAndFormatting() {
        advance(100.2)
        XCTAssertEqual(engine.currentSeconds, 1400)
        advance(1401)
        XCTAssertEqual(engine.formattedTime, "00:01")
        XCTAssertEqual(TimerEngine.clock(-7323), "2:02:03")
        XCTAssertEqual(TimerEngine.ago(-59), "just now")
        XCTAssertEqual(TimerEngine.ago(-61), "1 min ago")
        XCTAssertEqual(TimerEngine.ago(-3900), "1 h 5 min ago")
    }

    func testTeamsSignalAndHold() {
        XCTAssertTrue(TeamsMonitor.isTeams("com.microsoft.teams2"))
        XCTAssertTrue(TeamsMonitor.isTeams("com.microsoft.teams.helper"))
        XCTAssertFalse(TeamsMonitor.isTeams("com.microsoft.teamsOther"))
        var monitor = TeamsMonitor()
        XCTAssertFalse(monitor.update(inputActive: false, now: date))
        XCTAssertTrue(monitor.update(inputActive: true, now: date))
        XCTAssertTrue(monitor.update(inputActive: false, now: date.addingTimeInterval(10)))
        XCTAssertFalse(monitor.update(inputActive: false, now: date.addingTimeInterval(15)))
    }

    func testUpgradeOfOverdueTimerIsQuiet() throws {
        let data = #"{"state":"sitting","currentSeconds":-1980,"isRunning":true,"savedAt":700000000}"#
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(data.utf8).write(to: directory.appendingPathComponent("state.json"))
        reload()
        engine.onPhaseDue = { XCTFail("No sound on upgrade") }
        advance(1)
        XCTAssertFalse(engine.reminderVisible)
        advance(599)
        XCTAssertTrue(engine.reminderVisible)
        advance(630)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testPendingReminderReturnsAfterRelaunch() {
        advance(1500)
        XCTAssertTrue(engine.reminderVisible)
        reload()
        engine.onPhaseDue = { XCTFail("No second chime for the same reminder") }
        advance(2)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testRestartWhilePausedAndResume() {
        advance(123)
        engine.pause()
        engine.restartTimer()
        XCTAssertEqual(engine.pauseReason, .manual)
        engine.start()
        advance(2)
        XCTAssertEqual(engine.currentSeconds, 1498)
    }

    func testEarlyBreakUndoRestoresDeadlineAndPosture() {
        advance(1200)
        engine.setPosture(.standing)
        let deadline = engine.deadline
        engine.takeBreak()
        advance(1)
        XCTAssertTrue(engine.canUndoBreak)
        engine.undoBreak()
        XCTAssertEqual(engine.state, .desk)
        XCTAssertEqual(engine.posture, .standing)
        XCTAssertEqual(engine.deadline, deadline)
        XCTAssertEqual(engine.currentSeconds, 299)
        XCTAssertFalse(engine.canUndoBreak)
        reload()
        XCTAssertEqual(engine.currentSeconds, 299)
    }

    func testUndoFromSnoozePreservesOriginalDueTime() {
        advance(1501)
        engine.snooze(minutes: 10)
        advance(598)
        engine.takeBreak()
        advance(4)
        engine.undoBreak()
        XCTAssertEqual(engine.intervalSeconds, 600)
        XCTAssertTrue(engine.snoozed)
        XCTAssertEqual(engine.currentSeconds, -2)
        var chimes = 0
        engine.onPhaseDue = { chimes += 1 }
        advance(1)
        advance(1)
        XCTAssertTrue(engine.reminderVisible)
        XCTAssertEqual(chimes, 1)
    }

    func testUndoExpiresAndDoesNotInterruptOtherPhases() {
        engine.takeBreak()
        advance(TimerEngine.undoSeconds)
        engine.undoBreak()
        XCTAssertEqual(engine.state, .away)
        engine.backToDesk()
        engine.takeBreak()
        engine.restartTimer()
        XCTAssertFalse(engine.canUndoBreak)
        engine.backToDesk()
        engine.takeBreak()
        engine.setMeeting(true)
        engine.undoBreak()
        XCTAssertEqual(engine.pauseReason, .meeting)
        engine.setMeeting(false)
        XCTAssertFalse(engine.canUndoBreak)
        engine.backToDesk()
        advance(1500)
        engine.takeBreak()
        XCTAssertFalse(engine.canUndoBreak)
        engine.backToDesk()
        advance(310, idle: 310)
        XCTAssertFalse(engine.canUndoBreak)
    }

    func testShowHiddenTimerKeepsDeadlineAndRespectsMeetings() {
        engine.takeBreak()
        let deadline = engine.deadline
        engine.dismiss()
        advance(22)
        engine.showBreakTimer()
        XCTAssertFalse(engine.breakHidden)
        XCTAssertEqual(engine.deadline, deadline)
        reload()
        XCTAssertFalse(engine.breakHidden)
        engine.dismiss()
        engine.setMeeting(true)
        engine.showBreakTimer()
        XCTAssertTrue(engine.breakHidden)
        engine.setMeeting(false)
        engine.showBreakTimer()
        XCTAssertFalse(engine.breakHidden)
        XCTAssertEqual(engine.currentSeconds, 278)
    }

    func testDismissedReminderCanBeSnoozedOrRestarted() {
        advance(1501)
        engine.dismiss()
        reload()
        XCTAssertTrue(engine.reminderDismissed)
        XCTAssertEqual(engine.caption, "Reminder dismissed")
        engine.snooze()
        XCTAssertFalse(engine.reminderDismissed)
        advance(300)
        XCTAssertTrue(engine.reminderVisible)
        engine.dismiss()
        engine.restartTimer()
        XCTAssertFalse(engine.reminderDismissed)
        XCTAssertEqual(engine.currentSeconds, 1500)
        advance(1500)
        XCTAssertTrue(engine.reminderVisible)
    }

    func testOvertimeSignAndSpokenState() {
        advance(1380)
        XCTAssertEqual(engine.menuBarTime, "02:00")
        advance(240)
        XCTAssertEqual(engine.menuBarTime, "+02:00")
        XCTAssertTrue(engine.statusDescription.contains("overdue"))
        advance(3479)
        XCTAssertEqual(engine.menuBarTime, "+59:59")
        advance(1)
        XCTAssertEqual(engine.menuBarTime, "+1:00:00")
        engine.takeBreak()
        advance(360, idle: 80)
        XCTAssertEqual(engine.menuBarTime, "+01:00")
        XCTAssertTrue(engine.statusDescription.contains("elapsed"))
    }

    func testPanelCommandsFollowState() throws {
        func run(_ key: String) throws {
            let commands = PanelCommand.available(for: engine)
            XCTAssertEqual(Set(commands.map(\.key)).count, commands.count)
            try XCTUnwrap(commands.first { $0.key == key }).perform()
        }
        try run("1")
        try run(".")
        XCTAssertTrue(engine.breakHidden)
        try run(".")
        XCTAssertFalse(engine.breakHidden)
        try run("z")
        XCTAssertEqual(engine.state, .desk)
        try run("p")
        XCTAssertEqual(engine.pauseReason, .manual)
        try run("1")
        advance(1500)
        try run(".")
        XCTAssertTrue(engine.reminderDismissed)
        try run("5")
        XCTAssertEqual(engine.currentSeconds, 300)
        advance(300)
        try run("2")
        XCTAssertEqual(engine.posture, .standing)
        XCTAssertEqual(engine.postureAction, "Sit down")
        advance(1500)
        XCTAssertEqual(engine.postureAction, "Sit instead")
    }

    @MainActor func testPanelKeysCancelBeforeClosingAndIgnoreRepeatedCommands() throws {
        let preferences = Preferences()
        var closed = false
        func press(_ key: String, flags: NSEvent.ModifierFlags = .command, repeating: Bool = false) throws -> Bool {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: 0, context: nil, characters: key, charactersIgnoringModifiers: key,
                isARepeat: repeating, keyCode: key == "\u{1B}" ? 53 : 0))
            return PanelCommand.handle(event, engine: engine, preferences: preferences) { closed = true }
        }
        advance(1501)
        preferences.page = .snooze
        XCTAssertTrue(try press("\u{1B}", flags: []))
        XCTAssertEqual(preferences.page, .timer)
        XCTAssertFalse(closed)
        XCTAssertTrue(try press("\u{1B}", flags: [], repeating: true))
        XCTAssertFalse(closed)
        preferences.page = .preview
        XCTAssertFalse(try press("1"))
        XCTAssertTrue(try press("\u{1B}", flags: []))
        XCTAssertFalse(try press("5", flags: []))
        XCTAssertFalse(try press("5", flags: [.command, .shift]))
        preferences.page = .snooze
        XCTAssertTrue(try press("5"))
        XCTAssertEqual(preferences.page, .timer)
        XCTAssertEqual(engine.currentSeconds, 300)
        XCTAssertTrue(try press("1"))
        XCTAssertTrue(try press("1", repeating: true))
        XCTAssertEqual(engine.state, .away)
        XCTAssertTrue(try press("\u{1B}", flags: []))
        XCTAssertTrue(closed)
    }

    func testStateErrorRecovery() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("invalid".utf8).write(to: directory.appendingPathComponent("state.json"))
        var reported = false
        engine.onSaveFailure = { reported = true }
        XCTAssertFalse(engine.restoreState())
        XCTAssertTrue(reported)
        advance(1)
        XCTAssertEqual(engine.currentSeconds, 1499)
    }
}
