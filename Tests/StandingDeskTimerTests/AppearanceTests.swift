import AVFoundation
import XCTest
import SwiftUI
@testable import StandingDeskTimer

final class AppearanceTests: XCTestCase {
    @MainActor func testMeadowResources() async throws {
        let poster = try XCTUnwrap(MeadowBackground.poster)
        let url = try XCTUnwrap(MeadowBackground.movie)
        let video = AVURLAsset(url: url)
        let tracks = try await video.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(poster.size.width / poster.size.height, size.width / size.height, accuracy: 0.001)
        XCTAssertEqual(size.width, BreakAlertController.cardSize.width * 2)
        XCTAssertEqual(size.height, BreakAlertController.cardSize.height * 2)
        let audio = try await video.loadTracks(withMediaType: .audio)
        XCTAssertTrue(audio.isEmpty)
    }

    @MainActor func testMenuMeadowPlayback() async throws {
        _ = NSApplication.shared
        let host = ArrowCursorHostingView(rootView: MenuView(engine: TimerEngine(), preferences: Preferences()))
        let panel = MenuPanel(contentRect: NSRect(origin: .zero, size: MenuView.size),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        host.layoutSubtreeIfNeeded()
        func findPlayer(in view: NSView) -> AVPlayer? {
            if let layer = view.layer as? AVPlayerLayer { return layer.player }
            for child in view.subviews {
                if let player = findPlayer(in: child) { return player }
            }
            return nil
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            XCTAssertNil(findPlayer(in: host))
            return
        }
        let player = try XCTUnwrap(findPlayer(in: host))
        for _ in 0..<60 {
            if player.currentTime().seconds > 0 { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertGreaterThan(player.currentTime().seconds, 0)
        panel.contentView = nil
        XCTAssertEqual(player.rate, 0)
    }

    func testSnoozeChoicesResetWhenCardReturns() {
        let model = CardModel()
        model.show(.reminder, seconds: 0)
        XCTAssertFalse(model.pickingSnooze)
        model.pickingSnooze = true
        model.show(.reminder, seconds: -30)
        XCTAssertFalse(model.pickingSnooze)
    }

    /// Set STANZA_PREVIEWS to an existing directory to export the real SwiftUI views.
    @MainActor func testAppearance() throws {
        _ = NSApplication.shared
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let preferences = Preferences()
        var now = Date()
        func timer(_ elapsed: Double) -> TimerEngine {
            let engine = TimerEngine(stateFileURL: temporary.appendingPathComponent(UUID().uuidString))
            engine.now = { now }
            engine.restoreState()
            now.addTimeInterval(elapsed)
            engine.tick()
            return engine
        }
        let working = timer(378)
        let due = timer(1514)
        let standing = timer(0)
        standing.setPosture(.standing)
        now.addTimeInterval(1550)
        standing.tick()
        let call = timer(176)
        call.setMeeting(true)
        let overdueCall = timer(1514)
        overdueCall.setMeeting(true)
        let timed = timer(450)
        timed.pause(minutes: 15)
        let manual = timer(378)
        manual.pause()
        let pausedBreak = timer(0)
        pausedBreak.takeBreak()
        now.addTimeInterval(92)
        pausedBreak.pause()
        let finished = timer(0)
        finished.takeBreak()
        now.addTimeInterval(371)
        finished.tick(idle: 100)
        let walk = timer(0)
        walk.takeBreak()
        now.addTimeInterval(92)
        walk.tick()
        let intro = Preferences()
        intro.page = .welcome
        let setup = Preferences()
        setup.page = .setup
        let welcomeNotice = Preferences()
        welcomeNotice.page = .welcome
        welcomeNotice.notice = .message("⌃⇧⌘S unavailable. Shortcut disabled.")
        let dismissed = timer(1570)
        dismissed.dismiss()
        let early = timer(1200)
        early.takeBreak()
        let choosing = Preferences()
        choosing.page = .snooze
        let preview = Preferences()
        preview.page = .preview
        let login = Preferences()
        login.notice = .login
        func chosen(_ engine: TimerEngine, _ text: String = "Video script intro") -> TimerEngine {
            engine.updateThing { $0.choose(text, at: now) }
            return engine
        }
        let asking = timer(378)
        let thing = chosen(timer(378))
        let longThing = chosen(timer(378), "Video script intro for the Verluna Academy series")
        let thingDue = chosen(timer(1514))
        let thingClosed = chosen(timer(1514))
        thingClosed.dismiss()
        let thingPaused = chosen(timer(378))
        thingPaused.pause()
        let thingWalk = chosen(timer(0))
        thingWalk.takeBreak()
        now.addTimeInterval(92)
        thingWalk.tick()
        let thingBack = chosen(timer(0))
        thingBack.takeBreak()
        now.addTimeInterval(371)
        thingBack.tick(idle: 100)
        let checked = chosen(timer(378))
        checked.checkThing()
        let checkedDue = chosen(timer(1514))
        checkedDue.checkThing()
        for engine in [working, due, standing, walk, early, finished, dismissed] {
            engine.setEnoughForToday(true)
        }
        let changing = Preferences()
        changing.page = .change
        let choosingThing = Preferences()
        choosingThing.page = .choose
        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .light ? "light" : "dark"
            let panel = HStack(spacing: 16) {
                ForEach([working, due, call], id: \.selfID) { engine in
                    MenuView(engine: engine, preferences: preferences).clipShape(RoundedRectangle(cornerRadius: MenuView.cornerRadius, style: .continuous))
                }
            }.padding(16).background(Color.gray.opacity(0.16)).environment(\.colorScheme, scheme)
            try render(panel, "panel-" + suffix)
            let things = VStack(spacing: 16) {
                HStack(spacing: 16) {
                    MenuView(engine: asking, preferences: Preferences())
                    MenuView(engine: thing, preferences: preferences)
                    MenuView(engine: checked, preferences: Preferences())
                }
                HStack(spacing: 16) {
                    MenuView(engine: thingDue, preferences: preferences)
                    MenuView(engine: thingClosed, preferences: preferences)
                    MenuView(engine: checkedDue, preferences: preferences)
                }
                HStack(spacing: 16) {
                    MenuView(engine: thingWalk, preferences: preferences)
                    MenuView(engine: thingBack, preferences: preferences)
                    MenuView(engine: thingPaused, preferences: preferences)
                }
                HStack(spacing: 16) {
                    MenuView(engine: longThing, preferences: preferences)
                    MenuView(engine: longThing, preferences: changing)
                    MenuView(engine: asking, preferences: login)
                }
                HStack(spacing: 16) {
                    MenuView(engine: walk, preferences: choosingThing)
                    MenuView(engine: due, preferences: choosingThing)
                    MenuView(engine: manual, preferences: choosingThing)
                }
            }.environment(\.colorScheme, scheme)
            try render(things, "thing-" + suffix)
            let thingCards = VStack(spacing: 14) {
                HStack(spacing: 14) { card(thingDue); card(checkedDue) }
                HStack(spacing: 14) { card(thingWalk); card(thingBack) }
                HStack(spacing: 14) {
                    card(thingDue, compact: true)
                    card(thingWalk, compact: true)
                    card(thingBack, compact: true)
                }
            }.environment(\.colorScheme, scheme)
            try render(thingCards, "thing-card-" + suffix)
            let onboarding = HStack(spacing: 16) {
                MenuView(engine: working, preferences: intro)
                MenuView(engine: working, preferences: setup)
                MenuView(engine: working, preferences: welcomeNotice)
            }.environment(\.colorScheme, scheme)
            try render(onboarding, "onboarding-" + suffix)
            let extra = HStack(spacing: 16) {
                MenuView(engine: working, preferences: intro)
                MenuView(engine: standing, preferences: preferences)
                MenuView(engine: walk, preferences: preferences)
            }.environment(\.colorScheme, scheme)
            try render(extra, "extra-" + suffix)
            let recovery = HStack(spacing: 16) {
                MenuView(engine: due, preferences: choosing)
                MenuView(engine: dismissed, preferences: preferences)
                MenuView(engine: early, preferences: preferences)
            }.environment(\.colorScheme, scheme)
            try render(recovery, "recovery-" + suffix)
            let settings = HStack(spacing: 16) {
                MenuView(engine: working, preferences: preview)
                MenuView(engine: working, preferences: login)
            }.environment(\.colorScheme, scheme)
            try render(settings, "settings-" + suffix)
            let pauses = HStack(spacing: 16) {
                MenuView(engine: manual, preferences: preferences)
                MenuView(engine: pausedBreak, preferences: preferences)
                MenuView(engine: call, preferences: login)
            }.environment(\.colorScheme, scheme)
            try render(pauses, "pauses-" + suffix)
            let undo = HStack(spacing: 16) {
                card(early)
                card(early, compact: true)
            }.environment(\.colorScheme, scheme)
            try render(undo, "undo-" + suffix)
            let overtime = HStack(spacing: 16) {
                ForEach([timed, overdueCall, finished], id: \.selfID) { engine in
                    MenuView(engine: engine, preferences: preferences)
                }
            }.environment(\.colorScheme, scheme)
            try render(overtime, "overtime-" + suffix)
            let cards = VStack(spacing: 14) {
                HStack(spacing: 14) { card(due); card(standing, pickingSnooze: true) }
                HStack(spacing: 14) { card(walk); card(walk, seconds: -71) }
            }.padding(16).background(Color.gray.opacity(0.16)).environment(\.colorScheme, scheme)
            try render(cards, "card-" + suffix)
            let reminders = HStack(spacing: 14) {
                card(standing)
                card(due, pickingSnooze: true)
            }.environment(\.colorScheme, scheme)
            try render(reminders, "reminders-" + suffix)
            let compact = VStack(spacing: 12) {
                HStack(spacing: 12) {
                    card(due, compact: true)
                    card(standing, compact: true)
                    card(due, compact: true, pickingSnooze: true)
                }
                HStack(spacing: 12) {
                    card(walk, compact: true)
                    card(early, compact: true)
                    card(walk, seconds: -71, compact: true)
                }
            }.environment(\.colorScheme, scheme)
            try render(compact, "compact-" + suffix)
        }
    }

    private func card(_ engine: TimerEngine, seconds: Int? = nil, compact: Bool = false,
                      pickingSnooze: Bool = false) -> some View {
        let model = CardModel()
        model.compact = compact
        model.posture = engine.posture
        model.canUndoBreak = engine.canUndoBreak
        model.thing = engine.oneThing
        model.canKeepGoing = engine.oneThing.current != nil
        model.show(engine.isBreakDue ? .reminder : .onBreak, seconds: seconds ?? engine.currentSeconds)
        model.pickingSnooze = pickingSnooze
        return BreakCardView(model: model, onBreak: {}, onPosture: {}, onSnooze: { _ in }, onBack: {}, onClose: {})
    }

    @MainActor private func render<V: View>(_ view: V, _ name: String) throws {
        let host = NSHostingView(rootView: view)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        defer { window.contentView = nil }
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        XCTAssertGreaterThan(rep.pixelsWide, 0)
        if let path = ProcessInfo.processInfo.environment["STANZA_PREVIEWS"] {
            let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
        }
    }
}

private extension TimerEngine {
    var selfID: ObjectIdentifier { ObjectIdentifier(self) }
}
