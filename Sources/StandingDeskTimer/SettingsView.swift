import AppKit
import SwiftUI

/// Everything you set once, in five groups.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General", reminders = "Reminders", rhythm = "Sit and stand", calls = "Calls", keys = "Keyboard"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .reminders: return "bell.fill"
        case .rhythm: return "figure.stand"
        case .calls: return "video.fill"
        case .keys: return "keyboard.fill"
        }
    }

    var colors: [Color] {
        switch self {
        case .general: return [Color(hex: 0xA3A3AE), Color(hex: 0x6C6C78)]
        case .reminders: return Theme.warmColors
        case .rhythm: return [Color(hex: 0x6FB6FF), Color(hex: 0x3A78EE)]
        case .calls: return [Color(hex: 0x66D08A), Color(hex: 0x2C9E58)]
        case .keys: return [Color(hex: 0xA88BF5), Color(hex: 0x6D4BD8)]
        }
    }
}

struct SettingsView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var preferences: Preferences
    @State var page: SettingsPage = .general
    @Environment(\.colorScheme) private var scheme
    static let size = NSSize(width: 680, height: 600)
    private var theme: Theme { .of(scheme) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().opacity(0.6)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(page.rawValue).font(.system(size: 22, weight: .bold)).tracking(-0.3)
                        .accessibilityAddTraits(.isHeader)
                    if let notice = preferences.notice { NoticeBar(notice: notice, preferences: preferences) }
                    content
                }
                .padding(.horizontal, 26).padding(.top, 26).padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.55))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(theme.ink)
        .background(.ultraThickMaterial)
        .tint(Color(hex: 0xF0603A))
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(SettingsPage.allCases) { item in
                let chosen = item == page
                Button { page = item } label: {
                    HStack(spacing: 9) {
                        Image(systemName: item.symbol).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(LinearGradient(colors: item.colors, startPoint: .top, endPoint: .bottom)))
                        Text(item.rawValue).font(.system(size: 13.5, weight: chosen ? .semibold : .regular))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(chosen ? theme.ink.opacity(0.10) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 12).padding(.top, 50).padding(.bottom, 14)
        .frame(width: 190)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .general: general
        case .reminders: reminders
        case .rhythm: rhythm
        case .calls: calls
        case .keys: keys
        }
    }

    // MARK: - Pages

    private var general: some View {
        Group {
            SettingsGroup {
                SettingsToggle("Open Stanza when you log in", isOn: Binding(get: { preferences.login }, set: { _ in preferences.toggleLogin() }))
                SettingsToggle("Show seconds in the menu bar", "Without seconds the clock is calmer: 19m, and the last minute in seconds.",
                               isOn: $preferences.showSeconds)
            }
        }
    }

    private var reminders: some View {
        Group {
            SettingsGroup {
                VStack(alignment: .leading, spacing: 10) {
                    SettingsText("Reminder style", "The next card uses it. Both ask you after 25 minutes.")
                    StyleChoice(corner: Binding(get: { preferences.corner }, set: {
                        preferences.chooseCorner($0, cardVisible: CardModel.visibleKind(for: engine) != nil)
                    }), height: 96)
                    sample
                }
                .padding(.vertical, 12)
            }
            SettingsGroup {
                SettingsRow("Sound", "Both: also when a break is over.") {
                    Segments(title: "Sound", choices: SoundChoice.allCases, selected: preferences.sounds,
                             name: \.short) { preferences.sounds = $0 }
                }
                SettingsToggle("Show your one thing on reminders", "Turn it off when others can see your screen.",
                               isOn: $preferences.thingOnCard)
            }
        }
    }

    /// The real card, so you see the size before the first reminder.
    private var sample: some View {
        let model = CardModel()
        model.compact = preferences.corner
        return CardView(model: model, hold: BreakHold(allowed: { false }, done: {}), actions: CardActions())
            .scaleEffect(0.78).frame(height: 112)
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [Color(hex: 0x8FA9D6), Color(hex: 0xC79AC0)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var rhythm: some View {
        Group {
            SettingsGroup {
                SettingsToggle("Alternate sitting and standing", "Stanza tells you in the break before each change.",
                               isOn: Binding(get: { engine.rhythm.enabled }, set: { engine.updateRhythm(enabled: $0) }))
                Group {
                    counts("Sitting sessions", .sitting, engine.rhythm.sitSessions) { engine.updateRhythm(sit: $0) }
                    counts("Standing sessions", .standing, engine.rhythm.standSessions) { engine.updateRhythm(stand: $0) }
                }
                .opacity(engine.rhythm.enabled ? 1 : 0.42).disabled(!engine.rhythm.enabled)
                if engine.rhythm.enabled && !engine.rhythm.isDefaultCounts {
                    SettingsRow("Back to 3 sitting and 1 standing") {
                        Button("Reset") { engine.resetRhythmToDefault() }
                            .buttonStyle(CalmButton(theme: theme, height: 28))
                    }
                }
            }
            SettingsGroup {
                HStack(spacing: 10) {
                    TomatoMark(size: 20, active: engine.rhythm.pomodoroLongBreak)
                    SettingsToggle("Long breaks", engine.rhythm.enabled ? "15 minutes after each full round." : "15 minutes after every 4 sessions.",
                                   isOn: Binding(get: { engine.rhythm.pomodoroLongBreak }, set: { engine.updateRhythm(pomodoroLongBreak: $0) }))
                }
            }
        }
    }

    private func counts(_ title: String, _ icon: PostureIcon, _ selected: Int, _ action: @escaping (Int) -> Void) -> some View {
        SettingsRow(title, icon: icon) {
            Segments(title: title, choices: Array(PostureRhythm.sessionRange), selected: selected,
                     name: { "\($0)" }, action: action)
        }
    }

    private var calls: some View {
        Group {
            SettingsGroup {
                SettingsToggle("Pause for calls", "The clock stops while the camera is on, or the microphone and the sound of one app. No card and no break then covers your screen.",
                               isOn: $preferences.calls)
            }
            Text("Stanza cannot notice a call when you only listen. Then choose Pause for… in the ⋯ menu.")
                .font(.system(size: 12.5)).foregroundStyle(theme.muted).padding(.horizontal, 4)
        }
    }

    private var keys: some View {
        Group {
            SettingsGroup {
                SettingsToggle("Open the panel from every app", "⌃⇧⌘S", isOn: Binding(get: { preferences.shortcut }, set: {
                    preferences.shortcut = $0
                    preferences.updateShortcut?()
                }))
            }
            Text("In the open panel").font(.system(size: 13, weight: .semibold)).padding(.top, 4).padding(.leading, 4)
            SettingsGroup {
                key("⌘1", "Start a break, or go on after a pause")
                key("⌘5", "Snooze for 5 minutes")
                key("⌘P", "Pause")
                key("⌘.", "Close the reminder")
                key("⌘,", "Settings")
            }
            Text("During a break").font(.system(size: 13, weight: .semibold)).padding(.top, 4).padding(.leading, 4)
            SettingsGroup {
                key("esc", "Hold for 3 seconds to skip")
                key("⌘Z", "Undo a break you just started too early")
            }
        }
    }

    private func key(_ key: String, _ words: String) -> some View {
        SettingsRow(words) {
            Text(key).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                .padding(.horizontal, 8).frame(minWidth: 34, minHeight: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.ink.opacity(0.09)))
        }
    }
}

// MARK: - Rows

private struct SettingsGroup<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = Theme.of(scheme)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, 14).padding(.vertical, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(theme.dark ? Color.white.opacity(0.06) : Color.white.opacity(0.75)))
            .overlay(shape.strokeBorder(theme.ink.opacity(0.07)))
    }
}

private struct SettingsText: View {
    let title: String
    let line: String?
    @Environment(\.colorScheme) private var scheme

    init(_ title: String, _ line: String? = nil) {
        self.title = title
        self.line = line
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 13.5))
            if let line {
                Text(line).font(.system(size: 12)).foregroundStyle(Theme.of(scheme).muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    var line: String?
    var icon: PostureIcon?
    @ViewBuilder let control: Control

    init(_ title: String, _ line: String? = nil, icon: PostureIcon? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.line = line
        self.icon = icon
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 9) {
            if let icon { icon.image(side: 17).opacity(0.75) }
            SettingsText(title, line)
            Spacer(minLength: 12)
            control
        }
        .padding(.vertical, 8).frame(minHeight: 42)
    }
}

private struct SettingsToggle: View {
    let title: String
    let line: String?
    @Binding var isOn: Bool

    init(_ title: String, _ line: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.line = line
        _isOn = isOn
    }

    var body: some View {
        SettingsRow(title, line) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

/// A few choices beside each other. One is always chosen.
private struct Segments<Choice: Hashable>: View {
    let title: String
    let choices: [Choice]
    let selected: Choice
    let name: (Choice) -> String
    let action: (Choice) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = Theme.of(scheme).ink
        HStack(spacing: 0) {
            ForEach(choices, id: \.self) { choice in
                Button { action(choice) } label: {
                    Text(name(choice)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        .lineLimit(1).fixedSize()
                        .opacity(choice == selected ? 1 : 0.7)
                        .padding(.horizontal, 12).frame(minWidth: 38, minHeight: 26)
                        .background(Capsule().fill(ink.opacity(choice == selected ? 0.16 : 0)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title): \(name(choice))")
                .accessibilityAddTraits(choice == selected ? .isSelected : [])
            }
        }
        .padding(3).background(Capsule().fill(ink.opacity(0.06)))
    }
}

// MARK: - Window

/// One window. Stanza has no menu of its own, so the usual keys to close it live here.
final class SettingsWindow: NSWindow {
    init(engine: TimerEngine, preferences: Preferences, page: SettingsPage = .general) {
        super.init(contentRect: NSRect(origin: .zero, size: SettingsView.size),
                   styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        title = "Stanza Settings"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace]
        let host = NSHostingView(rootView: SettingsView(engine: engine, preferences: preferences, page: page))
        host.sizingOptions = [] // The view runs under the title bar, and must not grow by its height.
        contentView = host
        setContentSize(SettingsView.size)
        center()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { performClose(nil) }
}
