import AppKit

/// The app's only sound: once before a break, and once when a break is over.
enum Chime {
    /// Sounds that every Mac has.
    static let names = ["Glass", "Blow", "Bottle", "Hero", "Ping", "Pop", "Purr", "Submarine", "Tink"]

    static func play(_ name: String) {
        NSSound(named: name)?.play()
    }
}
