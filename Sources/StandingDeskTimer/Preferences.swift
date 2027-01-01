import SwiftUI
import ServiceManagement

enum SoundChoice: String, CaseIterable {
    case off = "Off"
    case reminders = "Reminders only"
    case both = "Reminders and break end"

    /// The raw values are saved, so they stay as they are.
    var short: String {
        switch self {
        case .off: return "Off"
        case .reminders: return "Reminders"
        case .both: return "Both"
        }
    }
}

final class Preferences: ObservableObject {
    enum PanelPage { case timer, choose, change, welcome, setup }
    enum Notice: Equatable {
        case login, message(String)
    }
    @Published var sounds = SoundChoice(rawValue: TestCopy.defaults.string(forKey: "sounds") ?? "") ?? .reminders {
        didSet { TestCopy.defaults.set(sounds.rawValue, forKey: "sounds") }
    }
    /// Keeps the original "teams" defaults key so existing preferences carry over.
    @Published var calls = TestCopy.defaults.object(forKey: "teams") as? Bool ?? true {
        didSet { TestCopy.defaults.set(calls, forKey: "teams") }
    }
    @Published var showSeconds = TestCopy.defaults.object(forKey: "showSeconds") as? Bool ?? true {
        didSet { TestCopy.defaults.set(showSeconds, forKey: "showSeconds") }
    }
    @Published var shortcut = TestCopy.defaults.object(forKey: "panelShortcut") as? Bool ?? true {
        didSet { TestCopy.defaults.set(shortcut, forKey: "panelShortcut") }
    }
    @Published var corner = TestCopy.defaults.bool(forKey: "cornerCards") {
        didSet { TestCopy.defaults.set(corner, forKey: "cornerCards") }
    }
    @Published var thingOnCard = TestCopy.defaults.object(forKey: "thingOnCard") as? Bool ?? true {
        didSet { TestCopy.defaults.set(thingOnCard, forKey: "thingOnCard") }
    }
    /// Kept here because the panel discards its view when it closes.
    @Published var draft = ""
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var notice: Notice?
    @Published var page: PanelPage = .timer
    var updateShortcut: (() -> Void)?
    var openSettings: (() -> Void)?

    func toggleLogin() {
        // Login items belong to the installed app.
        if TestCopy.isActive { login.toggle(); return }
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
