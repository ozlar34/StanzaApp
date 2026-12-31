import AppKit
import CoreAudio
import CoreMediaIO

/// Detects live calls in any app without an app list, calendar access, or media permissions.
/// Two-way audio (microphone and speaker in the same app) or an active camera signals a call;
/// dictation (mic only) and media playback (speaker only) are ignored.
struct CallMonitor {
    /// Wait before pausing so brief camera checks or sound chimes never freeze the timer.
    static let startDelay: TimeInterval = 9.5
    /// Release slowly so a short change of input device doesn't end a meeting.
    static let releaseDelay: TimeInterval = 14.5

    private(set) var inCall = false
    private var activeSince: Date?
    private var silentSince: Date?

    /// True while a call is active or warming up toward `startDelay`.
    var isTracking: Bool { inCall || activeSince != nil }

    mutating func reset() {
        inCall = false
        activeSince = nil
        silentSince = nil
    }

    mutating func update(signalActive: Bool, now: Date) -> Bool {
        if signalActive {
            silentSince = nil
            if !inCall {
                let since = activeSince ?? now
                activeSince = since
                if now.timeIntervalSince(since) >= Self.startDelay {
                    inCall = true
                }
            }
        } else {
            activeSince = nil
            if inCall {
                let since = silentSince ?? now
                silentSince = since
                if now.timeIntervalSince(since) >= Self.releaseDelay {
                    inCall = false
                }
            }
        }
        return inCall
    }

    struct AudioActivity: Equatable {
        let input: Bool
        let output: Bool
        let owner: String?
    }

    /// Groups helper processes that belong to the same `.app` bundle (for example browser
    /// or Electron audio helpers) so split input/output helpers in one app still count as a call.
    static func appOwner(bundleID: String?, executablePath: String?) -> String? {
        if let path = executablePath, let range = path.range(of: ".app/") {
            return String(path[..<range.upperBound].dropLast()).lowercased()
        }
        if let id = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty {
            return id.lowercased()
        }
        return nil
    }

    static func hasTwoWayAudio(in processes: [AudioActivity]) -> Bool {
        if processes.contains(where: { $0.input && $0.output }) { return true }
        let inputOwners = Set(processes.compactMap { $0.input ? $0.owner : nil })
        guard !inputOwners.isEmpty else { return false }
        return processes.contains { $0.output && $0.owner.map(inputOwners.contains) == true }
    }

    /// Queries Core Audio processes for two-way audio. Call only while a microphone is active
    /// so macOS's audio daemon stays idle during normal desk work.
    static func hasTwoWayAudio() -> Bool {
        guard #available(macOS 14.2, *) else { return false }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = audioAddress(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return false }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &objects) == noErr else { return false }

        var activities: [AudioActivity] = []
        activities.reserveCapacity(objects.count)
        for object in objects {
            let input = audioFlag(object, selector: kAudioProcessPropertyIsRunningInput)
            let output = audioFlag(object, selector: kAudioProcessPropertyIsRunningOutput)
            guard input || output else { continue }
            if input && output { return true }
            let owner = processOwner(for: object)
            activities.append(AudioActivity(input: input, output: output, owner: owner))
        }
        return hasTwoWayAudio(in: activities)
    }

    static func hasActiveCamera() -> Bool {
        for device in cameraDeviceIDs() {
            if isCameraRunning(device) { return true }
        }
        return false
    }

    // MARK: - Core Audio & CoreMediaIO helpers

    @available(macOS 14.2, *)
    private static func processOwner(for object: AudioObjectID) -> String? {
        var bundleID: String?
        var bundleAddr = audioAddress(kAudioProcessPropertyBundleID)
        var cfID: Unmanaged<CFString>?
        var bytes = UInt32(MemoryLayout.size(ofValue: cfID))
        if AudioObjectGetPropertyData(object, &bundleAddr, 0, nil, &bytes, &cfID) == noErr,
           let value = cfID?.takeRetainedValue() {
            bundleID = value as String
        }
        var executablePath: String?
        var pid: pid_t = 0
        var pidAddr = audioAddress(kAudioProcessPropertyPID)
        bytes = UInt32(MemoryLayout<pid_t>.size)
        if AudioObjectGetPropertyData(object, &pidAddr, 0, nil, &bytes, &pid) == noErr {
            executablePath = NSRunningApplication(processIdentifier: pid)?.executableURL?.path
        }
        return appOwner(bundleID: bundleID, executablePath: executablePath)
    }

    fileprivate static func audioAddress(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    fileprivate static func audioFlag(_ object: AudioObjectID, selector: AudioObjectPropertySelector) -> Bool {
        var addr = audioAddress(selector)
        var value: UInt32 = 0
        var bytes = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &addr, 0, nil, &bytes, &value) == noErr && value != 0
    }

    fileprivate static func inputAudioDeviceIDs() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var addr = audioAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &devices) == noErr else { return [] }
        return devices.filter { device in
            var streams = audioAddress(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
            var streamSize: UInt32 = 0
            return AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &streamSize) == noErr && streamSize > 0
        }
    }

    fileprivate static func cmioAddress(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: selector,
                                  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    fileprivate static func cameraDeviceIDs() -> [CMIOObjectID] {
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var addr = cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &addr, 0, nil, size, &used, &devices) == noErr else { return [] }
        return Array(devices.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }

    fileprivate static func isCameraRunning(_ device: CMIOObjectID) -> Bool {
        var addr = cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        guard CMIOObjectHasProperty(device, &addr) else { return false }
        var running: UInt32 = 0
        var used: UInt32 = 0
        return CMIOObjectGetPropertyData(device, &addr, 0, nil,
                                         UInt32(MemoryLayout<UInt32>.size), &used, &running) == noErr && running != 0
    }
}

/// Listens to macOS microphone and camera hardware state so Stanza wakes for audio/video
/// inspection only when a device is actually active.
final class CallHardwareWatcher {
    var onChange: (() -> Void)?
    private(set) var micDeviceActive = false
    private(set) var cameraActive = false

    private var started = false
    private var audioDevices: [AudioObjectID] = []
    private var cameraDevices: [CMIOObjectID] = []
    private var audioDevicesListener: AudioObjectPropertyListenerBlock?
    private var audioRunningListener: AudioObjectPropertyListenerBlock?
    private var cameraDevicesListener: CMIOObjectPropertyListenerBlock?
    private var cameraRunningListener: CMIOObjectPropertyListenerBlock?

    deinit { stop() }

    func start() {
        guard !started else { return }
        started = true

        let audioListBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refreshAudioListeners(notify: true)
        }
        let audioRunBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.updateMicState(notify: true)
        }
        audioDevicesListener = audioListBlock
        audioRunningListener = audioRunBlock

        var audioListAddr = CallMonitor.audioAddress(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject),
                                            &audioListAddr, .main, audioListBlock)
        refreshAudioListeners(notify: false)

        let cameraListBlock: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.refreshCameraListeners(notify: true)
        }
        let cameraRunBlock: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.updateCameraState(notify: true)
        }
        cameraDevicesListener = cameraListBlock
        cameraRunningListener = cameraRunBlock

        var cameraListAddr = CallMonitor.cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject),
                                           &cameraListAddr, .main, cameraListBlock)
        refreshCameraListeners(notify: false)
    }

    func stop() {
        guard started else { return }
        started = false
        removeAudioDeviceListeners()
        if let block = audioDevicesListener {
            var addr = CallMonitor.audioAddress(kAudioHardwarePropertyDevices)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject),
                                                   &addr, .main, block)
        }
        removeCameraDeviceListeners()
        if let block = cameraDevicesListener {
            var addr = CallMonitor.cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
            CMIOObjectRemovePropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject),
                                                  &addr, .main, block)
        }
        audioDevicesListener = nil
        audioRunningListener = nil
        cameraDevicesListener = nil
        cameraRunningListener = nil
        micDeviceActive = false
        cameraActive = false
    }

    private func refreshAudioListeners(notify: Bool) {
        removeAudioDeviceListeners()
        guard started, let block = audioRunningListener else { return }
        audioDevices = CallMonitor.inputAudioDeviceIDs()
        var addr = CallMonitor.audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere)
        for device in audioDevices {
            AudioObjectAddPropertyListenerBlock(device, &addr, .main, block)
        }
        updateMicState(notify: notify)
    }

    private func removeAudioDeviceListeners() {
        guard let block = audioRunningListener else { audioDevices.removeAll(); return }
        var addr = CallMonitor.audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere)
        for device in audioDevices {
            AudioObjectRemovePropertyListenerBlock(device, &addr, .main, block)
        }
        audioDevices.removeAll()
    }

    private func updateMicState(notify: Bool) {
        let active = audioDevices.contains {
            CallMonitor.audioFlag($0, selector: kAudioDevicePropertyDeviceIsRunningSomewhere)
        }
        let changed = active != micDeviceActive
        micDeviceActive = active
        if notify && changed { onChange?() }
    }

    private func refreshCameraListeners(notify: Bool) {
        removeCameraDeviceListeners()
        guard started, let block = cameraRunningListener else { return }
        cameraDevices = CallMonitor.cameraDeviceIDs()
        var addr = CallMonitor.cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        for device in cameraDevices where CMIOObjectHasProperty(device, &addr) {
            CMIOObjectAddPropertyListenerBlock(device, &addr, .main, block)
        }
        updateCameraState(notify: notify)
    }

    private func removeCameraDeviceListeners() {
        guard let block = cameraRunningListener else { cameraDevices.removeAll(); return }
        var addr = CallMonitor.cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        for device in cameraDevices {
            CMIOObjectRemovePropertyListenerBlock(device, &addr, .main, block)
        }
        cameraDevices.removeAll()
    }

    private func updateCameraState(notify: Bool) {
        let active = cameraDevices.contains { CallMonitor.isCameraRunning($0) }
        let changed = active != cameraActive
        cameraActive = active
        if notify && changed { onChange?() }
    }
}
