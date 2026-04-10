import Foundation
import UserNotifications
import AppKit

class NotificationManager {
    static let shared = NotificationManager()

    private init() {}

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
        if let url = Bundle.module.url(forResource: "alarm", withExtension: "wav") {
            NSSound(contentsOf: url, byReference: false)?.play()
        } else {
            NSSound.beep()
        }
    }
}
