import Foundation
import UserNotifications
import AppKit

class NotificationManager: NSObject, NSSoundDelegate {
    static let shared = NotificationManager()

    private var activeSound: NSSound?

    private override init() {}

    func requestAuthorization() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error = error {
                print("[NotificationManager] Auth error: \(error)")
            } else {
                print("[NotificationManager] Notifications granted: \(granted)")
            }
        }
    }

    func sendAlert(title: String, body: String, category: String = "") {
        // Play system beep immediately (works without sound file in bundle)
        playAlarmSound()

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = category

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil  // Deliver immediately
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("[NotificationManager] Failed to deliver notification: \(error)")
            }
        }
    }

    /// Identifies the "time to stand" alert, so a click on it can confirm
    /// the switch (see AppDelegate's didReceive).
    static let standDueCategory = "stand-due"

    /// The phase the user is in just ran out. Nothing has switched yet.
    func notifyPhaseDue(phase: TimerState) {
        switch phase {
        case .sitting:
            sendAlert(
                title: "Time to stand up!",
                body: "Up for \(TimerEngine.standingDuration / 60) minutes: stand and walk a bit. Click here once you're up.",
                category: NotificationManager.standDueCategory
            )
        case .standing:
            sendAlert(
                title: "\(TimerEngine.standingDuration / 60) minutes up — nice.",
                body: "Sit down when you're ready, then switch in the menu or press the hotkey."
            )
        case .paused:
            break
        }
    }

    // MARK: - Sound

    private func playAlarmSound() {
        let appBundleURL = Bundle.main.bundleURL
        let resourceBundleURL = appBundleURL.appendingPathComponent("Contents/StandingDeskTimer_StandingDeskTimer.bundle")
        guard let resourceBundle = Bundle(url: resourceBundleURL) else {
            print("[NotificationManager] Resource bundle not found at \(resourceBundleURL.path); falling back to beep")
            NSSound.beep()
            return
        }
        guard let url = resourceBundle.url(forResource: "alarm", withExtension: "wav") else {
            print("[NotificationManager] alarm.wav missing in resource bundle; falling back to beep")
            NSSound.beep()
            return
        }
        if let sound = NSSound(contentsOf: url, byReference: false) {
            sound.delegate = self
            activeSound = sound
            sound.play()
        } else {
            print("[NotificationManager] NSSound failed to load \(url.path); falling back to beep")
            NSSound.beep()
        }
    }

    func sound(_ sound: NSSound, didFinishPlaying finishedPlaying: Bool) {
        guard finishedPlaying, sound === activeSound else { return }
        activeSound = nil
        sound.delegate = nil
        let replay = sound.copy() as? NSSound
        replay?.play()
    }
}
