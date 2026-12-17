import XCTest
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
