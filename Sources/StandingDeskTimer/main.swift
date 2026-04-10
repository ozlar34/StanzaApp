import AppKit

// Entry point — required when using -parse-as-library is not available via SPM exec targets
// Use the traditional NSApplicationMain pattern via AppDelegate
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
