import AppKit
import CoreAudio

/// Read input activity flags only. No audio streams, window titles, or calendar access.
/// Release slowly so a short change of input device doesn't end a meeting.
struct TeamsMonitor {
    private var inCall = false
    private var silentSince: Date?

    /// Count from the first silent look, not from the last active one: with a look
    /// every five seconds, up to five of the fifteen would otherwise be the call itself.
    mutating func update(inputActive: Bool, now: Date) -> Bool {
        if inputActive {
            inCall = true
            silentSince = nil
        } else if inCall {
            let since = silentSince ?? now
            silentSince = since
            // Half a second of room for a timer that fires a little early.
            if now.timeIntervalSince(since) >= 14.5 { inCall = false }
        }
        return inCall
    }

    static func isTeams(_ id: String) -> Bool {
        let lower = id.lowercased()
        return ["com.microsoft.teams", "com.microsoft.teams2"].contains {
            lower == $0 || lower.hasPrefix($0 + ".")
        }
    }

    /// This asks about every running app, so keep the answer until an app starts or ends.
    static func isOpen() -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            isTeams($0.bundleIdentifier ?? "") || isInTeams($0.executableURL?.path)
        }
    }

    private static func isInTeams(_ path: String?) -> Bool {
        path?.contains("/Microsoft Teams.app/Contents/") ?? false
    }

    /// Asking Core Audio about every process is the most expensive thing Stanza
    /// does, so only call this while Teams is open.
    static func hasInput() -> Bool {
        guard #available(macOS 14.2, *) else { return false }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return false }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &objects) == noErr else { return false }
        for object in objects {
            var active = address(kAudioProcessPropertyIsRunningInput)
            var running: UInt32 = 0
            var bytes = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(object, &active, 0, nil, &bytes, &running) == noErr,
                  running != 0 else { continue }
            var bundle = address(kAudioProcessPropertyBundleID)
            var id: Unmanaged<CFString>?
            bytes = UInt32(MemoryLayout.size(ofValue: id))
            if AudioObjectGetPropertyData(object, &bundle, 0, nil, &bytes, &id) == noErr,
               let name = id?.takeRetainedValue(), isTeams(name as String) { return true }
            var pid: pid_t = 0
            var process = address(kAudioProcessPropertyPID)
            bytes = UInt32(MemoryLayout.size(ofValue: pid))
            if AudioObjectGetPropertyData(object, &process, 0, nil, &bytes, &pid) == noErr,
               isInTeams(NSRunningApplication(processIdentifier: pid)?.executableURL?.path) { return true }
        }
        return false
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }
}
