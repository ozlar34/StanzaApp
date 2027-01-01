import SwiftUI
import ServiceManagement

enum SoundChoice: String, CaseIterable {
    // The raw values are saved, so they stay as they are.
    case off = "Off"
    case reminders = "Reminders only"
    case both = "Reminders and break end"

    var name: String {
        switch self {
        case .off: return "Never"
        case .reminders: return "Before a break"
        case .both: return "Before and after"
        }
    }
}

final class Preferences: ObservableObject {
    enum PanelPage { case timer, welcome, setup }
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
    @Published var times = Preferences.savedTimes {
        didSet { if let data = try? JSONEncoder().encode(times) { TestCopy.defaults.set(data, forKey: "times") } }
    }
    @Published var otherScreens = OtherScreens(rawValue: TestCopy.defaults.string(forKey: "otherScreens") ?? "") ?? .gradient {
        didSet { TestCopy.defaults.set(otherScreens.rawValue, forKey: "otherScreens") }
    }
    @Published var chime = TestCopy.defaults.string(forKey: "chime").flatMap { Chime.names.contains($0) ? $0 : nil } ?? Chime.names[0] {
        didSet { TestCopy.defaults.set(chime, forKey: "chime") }
    }
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var notice: Notice?
    @Published var page: PanelPage = .timer
    var updateShortcut: (() -> Void)?
    var openSettings: (() -> Void)?

    private static var savedTimes: TimerSettings {
        TestCopy.defaults.data(forKey: "times").flatMap { try? JSONDecoder().decode(TimerSettings.self, from: $0) } ?? TimerSettings()
    }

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
        if cardVisible { notice = .message("The new style starts with the next card.") }
    }
}
