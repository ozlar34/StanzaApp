import AppKit

/// The app's only sound: once when a break is due, once when a break is over.
enum Chime {
    static func play() {
        NSSound(named: "Glass")?.play()
    }
}
