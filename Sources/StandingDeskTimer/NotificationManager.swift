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

    func sendAlert(title: String, body: String) {
        // Play system beep immediately (works without sound file in bundle)
        playAlarmSound()

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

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

    func notifyCycleChange(newState: TimerState) {
        switch newState {
        case .standing:
            sendAlert(
                title: "Time to stand up!",
                body: "Stand for 15 minutes. Stretch and move around."
            )
        case .sitting:
            sendAlert(
                title: "Time to sit down.",
                body: "Sit for 30 minutes. Stay focused."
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
