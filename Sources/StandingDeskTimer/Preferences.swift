import SwiftUI
import ServiceManagement

enum SoundChoice: String, CaseIterable {
    case off = "Off"
    case reminders = "Reminders only"
    case both = "Reminders and break end"
}

final class Preferences: ObservableObject {
    @Published var sounds = SoundChoice(rawValue: UserDefaults.standard.string(forKey: "sounds") ?? "") ?? .reminders {
        didSet { UserDefaults.standard.set(sounds.rawValue, forKey: "sounds") }
    }
    @Published var teams = UserDefaults.standard.object(forKey: "teams") as? Bool ?? true {
        didSet { UserDefaults.standard.set(teams, forKey: "teams") }
    }
    @Published var shortcut = UserDefaults.standard.object(forKey: "panelShortcut") as? Bool ?? true {
        didSet { UserDefaults.standard.set(shortcut, forKey: "panelShortcut") }
    }
    @Published var corner = UserDefaults.standard.bool(forKey: "cornerCards") {
        didSet { UserDefaults.standard.set(corner, forKey: "cornerCards") }
    }
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var notice: String?
    @Published var welcome = false
    var updateShortcut: (() -> Void)?

    func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() }
            else { try service.register() }
            notice = service.status == .requiresApproval ? "Approve Stanza in System Settings → Login Items." : nil
        } catch { notice = "Check Stanza in System Settings → Login Items." }
        login = service.status == .enabled
    }
}
