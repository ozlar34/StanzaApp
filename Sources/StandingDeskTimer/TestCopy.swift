import Foundation

/// A second copy of Stanza for tests. Start it with STANZA_TEST_DIR set to a
/// folder and it keeps its own state file, settings and messages there. It then
/// never reads or writes the files of the installed app.
enum TestCopy {
    private static let environment = ProcessInfo.processInfo.environment

    static let folder: URL? = environment["STANZA_TEST_DIR"].flatMap {
        $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true)
    }
    static var isActive: Bool { folder != nil }
    static let defaultsSuite = "com.oguzooral.StandingDeskTimer.test"
    static let defaults: UserDefaults = isActive ? UserDefaults(suiteName: defaultsSuite) ?? .standard : .standard
    /// Added to the names of messages between programs.
    static var suffix: String { isActive ? ".test" : "" }
    /// Draws the look for older systems on a new one.
    static let plainLook = environment["STANZA_PLAIN_LOOK"] != nil
}
