import AVFoundation
import SwiftUI

/// A top-aligned crop of the poster. Corner reminders never start a video player.
struct MeadowStill: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(hex: 0x173F3C)
                if let poster = MeadowBackground.poster {
                    Image(nsImage: poster).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                        .clipped()
                }
                LinearGradient(stops: [
                    .init(color: Color(hex: 0x092B34).opacity(0.92), location: 0),
                    .init(color: Color(hex: 0x092B34).opacity(0.74), location: 0.54),
                    .init(color: .clear, location: 0.88)
                ], startPoint: .leading, endPoint: .trailing)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The first frame doubles as the still for Reduce Motion and covers player startup.
struct MeadowBackground: View {
    static let poster = Bundle.module.url(forResource: "Meadow", withExtension: "png")
        .flatMap(NSImage.init(contentsOf:))
    static let movie = Bundle.module.url(forResource: "Meadow", withExtension: "mp4")

    let complete: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let poster = Self.poster {
                Image(nsImage: poster).resizable()
            }
            if !reduceMotion {
                MeadowLoop()
            }
            Color(hex: 0x292453)
                .opacity(complete ? 0.36 : 0)
                .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.5), value: complete)
            LinearGradient(colors: [Color(hex: 0x102827).opacity(0.46), .clear],
                           startPoint: .bottom, endPoint: UnitPoint(x: 0.5, y: 0.33))
            LinearGradient(stops: [
                .init(color: Color(hex: 0x102937).opacity(0.88), location: 0),
                .init(color: Color(hex: 0x082A39).opacity(0.43), location: 0.49),
                .init(color: .clear, location: 0.66)
            ], startPoint: .topLeading, endPoint: UnitPoint(x: 0.98, y: 1.14))
            // Protect the subtitle from the sun while keeping the right edge bright.
            LinearGradient(stops: [
                .init(color: Color(hex: 0x082531).opacity(0.10), location: 0),
                .init(color: Color(hex: 0x082531).opacity(0.53), location: 0.55),
                .init(color: .clear, location: 0.79)
            ], startPoint: .leading, endPoint: .trailing)
            .mask(LinearGradient(stops: [.init(color: .white, location: 0.40),
                                         .init(color: .clear, location: 0.69)],
                                 startPoint: .top, endPoint: .bottom))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Keep playback independent of SwiftUI timer updates and the card's text transitions.
private struct MeadowLoop: NSViewRepresentable {
    func makeNSView(context: Context) -> PlayerView { PlayerView(frame: .zero) }
    func updateNSView(_ view: PlayerView, context: Context) {}

    final class PlayerView: NSView {
        private let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?

        override init(frame: NSRect) {
            super.init(frame: frame)
            guard let url = MeadowBackground.movie else { return }
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            let video = AVPlayerLayer(player: player)
            video.videoGravity = .resizeAspectFill
            layer = video
            wantsLayer = true
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { player.pause() } else { player.play() }
        }
    }
}
