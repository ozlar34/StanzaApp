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
        let walk = timer(0)
        walk.takeBreak()
        now.addTimeInterval(92)
        walk.tick()
        let intro = Preferences()
        intro.welcome = true
        for scheme in [ColorScheme.light, .dark] {
            let suffix = scheme == .light ? "light" : "dark"
            let panel = HStack(spacing: 16) {
                ForEach([working, due, call], id: \.selfID) { engine in
                    MenuView(engine: engine, preferences: preferences).clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }.padding(16).background(Color.gray.opacity(0.16)).environment(\.colorScheme, scheme)
            try render(panel, "panel-" + suffix)
            let extra = HStack(spacing: 16) {
                MenuView(engine: working, preferences: intro)
                MenuView(engine: standing, preferences: preferences)
                MenuView(engine: walk, preferences: preferences)
            }.environment(\.colorScheme, scheme)
            try render(extra, "extra-" + suffix)
            let cards = VStack(spacing: 14) {
                HStack(spacing: 14) { card(due); card(standing, pickingSnooze: true) }
                HStack(spacing: 14) { card(walk); card(walk, seconds: -71) }
            }.padding(16).background(Color.gray.opacity(0.16)).environment(\.colorScheme, scheme)
            try render(cards, "card-" + suffix)
            let compact = HStack {
                card(due, compact: true, pickingSnooze: true)
                card(walk, seconds: -71, compact: true)
            }.environment(\.colorScheme, scheme)
            try render(compact, "compact-" + suffix)
        }
    }

    private func card(_ engine: TimerEngine, seconds: Int? = nil, compact: Bool = false,
                      pickingSnooze: Bool = false) -> some View {
        let model = CardModel()
        model.compact = compact
        model.posture = engine.posture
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
