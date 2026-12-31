import SwiftUI
import ServiceManagement

enum SoundChoice: String, CaseIterable {
    case off = "Off"
    case reminders = "Reminders only"
    case both = "Reminders and break end"
}

final class Preferences: ObservableObject {
    enum PanelPage { case timer, choose, change, preview, welcome, setup, rhythm }
    enum Notice: Equatable {
        case login, message(String)
    }
    @Published var sounds = SoundChoice(rawValue: UserDefaults.standard.string(forKey: "sounds") ?? "") ?? .reminders {
        didSet { UserDefaults.standard.set(sounds.rawValue, forKey: "sounds") }
    }
    /// Keeps the original "teams" defaults key so existing preferences carry over.
    @Published var calls = UserDefaults.standard.object(forKey: "teams") as? Bool ?? true {
        didSet { UserDefaults.standard.set(calls, forKey: "teams") }
    }
    @Published var showSeconds = UserDefaults.standard.object(forKey: "showSeconds") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showSeconds, forKey: "showSeconds") }
    }
    @Published var shortcut = UserDefaults.standard.object(forKey: "panelShortcut") as? Bool ?? true {
        didSet { UserDefaults.standard.set(shortcut, forKey: "panelShortcut") }
    }
    @Published var corner = UserDefaults.standard.bool(forKey: "cornerCards") {
        didSet { UserDefaults.standard.set(corner, forKey: "cornerCards") }
    }
    @Published var thingOnCard = UserDefaults.standard.object(forKey: "thingOnCard") as? Bool ?? true {
        didSet { UserDefaults.standard.set(thingOnCard, forKey: "thingOnCard") }
    }
    /// Kept here because the panel discards its view when it closes.
    @Published var draft = ""
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var notice: Notice?
    @Published var page: PanelPage = .timer
    var updateShortcut: (() -> Void)?

    func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() }
            else { try service.register() }
            notice = service.status == .requiresApproval ? .login : nil
        } catch { notice = .login }
        login = service.status == .enabled
    }

    func openLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func chooseCorner(_ enabled: Bool, cardVisible: Bool) {
        guard corner != enabled else { return }
        corner = enabled
        if cardVisible { notice = .message("Style changes when the next card opens.") }
    }
}
