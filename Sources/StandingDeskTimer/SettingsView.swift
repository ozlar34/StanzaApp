import AppKit
import SwiftUI

/// Everything you set once.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General", times = "Work and breaks", reminders = "Before a break", screen = "Break screen"
    case rhythm = "Sit and stand", calls = "Calls", keys = "Keyboard"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .times: return "timer"
        case .reminders: return "bell.fill"
        case .screen: return "display"
        case .rhythm: return "figure.stand"
        case .calls: return "video.fill"
        case .keys: return "keyboard.fill"
        }
    }

    var colors: [Color] {
        switch self {
        case .general: return [Color(hex: 0xA3A3AE), Color(hex: 0x6C6C78)]
        case .times: return [Color(hex: 0xF7B84B), Color(hex: 0xE08A1E)]
        case .reminders: return Theme.warmColors
        case .screen: return [Color(hex: 0x5B63D8), Color(hex: 0x2A2390)]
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
    static let size = NSSize(width: 700, height: 620)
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
        .frame(width: 200)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .general: general
        case .times: times
        case .reminders: reminders
        case .screen: screen
        case .rhythm: rhythm
        case .calls: calls
        case .keys: keys
        }
    }

    // MARK: - Pages

    private func seconds(_ value: Int) -> String { value < 60 ? "\(value) s" : "\(value / 60) min" }

    private func note(_ words: String) -> some View {
        Text(words).font(.system(size: 12.5)).foregroundStyle(theme.muted).padding(.horizontal, 4)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var general: some View {
        SettingsGroup {
            SettingsToggle("Open Stanza when you log in", isOn: Binding(get: { preferences.login }, set: { _ in preferences.toggleLogin() }))
            SettingsToggle("Show seconds in the menu bar", "Off shows whole minutes until the last one.", isOn: $preferences.showSeconds)
        }
    }

    private var times: some View {
        Group {
            SettingsGroup {
                SettingsChoice("Work", "Minutes at your desk before each break.", TimerSettings.workChoices,
                               preferences.times.work) { preferences.times.work = $0 }
                SettingsChoice("Break", "Length in minutes.", TimerSettings.breakChoices,
                               preferences.times.shortBreak) { preferences.times.shortBreak = $0 }
            }
            SettingsGroup {
                HStack(spacing: 10) {
                    TomatoMark(size: 20, active: engine.rhythm.pomodoroLongBreak)
                    SettingsToggle("Long breaks", "Some breaks are longer, for lunch or a real rest.",
                                   isOn: Binding(get: { engine.rhythm.pomodoroLongBreak }, set: { engine.updateRhythm(pomodoroLongBreak: $0) }))
                }
                if engine.rhythm.pomodoroLongBreak {
                    SettingsChoice("Which break is long", nil, PostureRhythm.longBreakChoices, engine.rhythm.longBreakAfter,
                                   { "Every " + ($0 == 2 ? "2nd" : $0 == 3 ? "3rd" : "\($0)th") }) { engine.updateRhythm(longBreakAfter: $0) }
                    SettingsChoice("Long break", "Length in minutes.", TimerSettings.longBreakChoices,
                                   preferences.times.longBreak) { preferences.times.longBreak = $0 }
                }
            }
            SettingsGroup {
                SettingsToggle("Start breaks by themselves", "Off means that the card stays until you start the break.",
                               isOn: $preferences.times.autoBreak)
                SettingsChoice("Time away counts as a break after", "Minutes without mouse or keyboard, or with the screen locked.",
                               TimerSettings.awayChoices, preferences.times.away) { preferences.times.away = $0 }
            }
            resetTimes
        }
    }

    /// Your own suggestions stay: they have their own way back.
    @ViewBuilder private var resetTimes: some View {
        let usual: TimerSettings = {
            var usual = TimerSettings()
            usual.cues = preferences.times.cues
            return usual
        }()
        if preferences.times != usual {
            SettingsGroup {
                SettingsRow("Back to the usual times", "50 minutes of work and a break of 5. Also resets the card and the holds.") {
                    Button("Reset") { preferences.times = usual }.buttonStyle(CalmButton(theme: theme, height: 28))
                }
            }
        }
    }

    private var reminders: some View {
        Group {
            sample
            SettingsGroup {
                SettingsChoice("Show the card", "How long before the break.", TimerSettings.warningChoices,
                               preferences.times.warning, seconds) { preferences.times.warning = $0 }
                SettingsChoice("Snooze for", "Three choices, in minutes.", TimerSettings.snoozeChoices, preferences.times.snoozes,
                               { $0.map(String.init).joined(separator: " · ") }) { preferences.times.snoozes = $0 }
                SettingsChoice("Hold to snooze", "A quick click does nothing, so you decide on purpose.", TimerSettings.snoozeHoldChoices,
                               preferences.times.snoozeHold, seconds) { preferences.times.snoozeHold = $0 }
            }
            SettingsGroup {
                SettingsChoice("Play a sound", nil, SoundChoice.allCases, preferences.sounds, \.name) { preferences.sounds = $0 }
                if preferences.sounds != .off {
                    SettingsRow("Which sound") {
                        Picker("Which sound", selection: Binding(get: { preferences.chime }, set: {
                            preferences.chime = $0
                            Chime.play($0)
                        })) {
                            ForEach(Chime.names, id: \.self) { Text($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
            }
        }
    }

    /// The real card, so you see it before the first break.
    private var sample: some View {
        let model = CardModel()
        model.compact = preferences.corner
        model.seconds = preferences.times.warning
        model.lead = preferences.times.warning
        model.snoozes = preferences.times.snoozes
        model.nextBreakMinutes = preferences.times.shortBreak
        return CardView(model: model, hold: BreakHold(allowed: { _ in false }, done: { _ in }), actions: CardActions())
            .scaleEffect(0.86).frame(height: preferences.corner ? 158 : 126)
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [Color(hex: 0x8FA9D6), Color(hex: 0xC79AC0)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var screen: some View {
        Group {
            SettingsGroup {
                VStack(alignment: .leading, spacing: 10) {
                    SettingsText("How a break looks")
                    StyleChoice(corner: Binding(get: { preferences.corner }, set: {
                        preferences.chooseCorner($0, cardVisible: CardModel.visibleKind(for: engine) != nil)
                    }), height: 84)
                }
                .padding(.vertical, 12)
                SettingsChoice("Your other screens", "The break is on the screen you used last.", OtherScreens.allCases,
                               preferences.otherScreens, \.name) { preferences.otherScreens = $0 }
                    .opacity(preferences.corner ? 0.42 : 1).disabled(preferences.corner)
                SettingsChoice("Hold to skip a break", nil, TimerSettings.skipHoldChoices,
                               preferences.times.skipHold, seconds) { preferences.times.skipHold = $0 }
            }
            Text("Suggestions").font(.system(size: 13, weight: .semibold)).padding(.top, 4).padding(.leading, 4)
            SettingsGroup {
                ForEach(preferences.times.cues.indices, id: \.self) { cueRow($0) }
                HStack(spacing: 8) {
                    Button("Add") { preferences.times.cues.append(BreakCue(title: "", line: "")) }
                        .buttonStyle(CalmButton(theme: theme, height: 28)).disabled(preferences.times.cues.count >= 12)
                    Spacer()
                    if preferences.times.cues != BreakCue.all {
                        Button("Use the original ones") { preferences.times.cues = BreakCue.all }
                            .buttonStyle(CalmButton(theme: theme, kind: .plain))
                    }
                }
                .padding(.vertical, 8)
            }
            note("Each break shows one of them, in this order.")
        }
    }

    private func cueRow(_ index: Int) -> some View {
        // A row can be drawn once more after its cue is gone.
        func field(_ path: WritableKeyPath<BreakCue, String>) -> Binding<String> {
            Binding(get: { preferences.times.cues.indices.contains(index) ? preferences.times.cues[index][keyPath: path] : "" },
                    set: { if preferences.times.cues.indices.contains(index) { preferences.times.cues[index][keyPath: path] = String($0.prefix(80)) } })
        }
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                TextField("What to do", text: field(\.title)).font(.system(size: 13.5))
                TextField("One more line", text: field(\.line)).font(.system(size: 12)).foregroundStyle(theme.muted)
            }
            .textFieldStyle(.plain)
            Button { if preferences.times.cues.indices.contains(index) { preferences.times.cues.remove(at: index) } } label: {
                Image(systemName: "minus.circle").font(.system(size: 14)).foregroundStyle(theme.muted).frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(preferences.times.cues.count < 2)
            .accessibilityLabel("Remove suggestion \(index + 1)").help("Remove this suggestion")
        }
        .padding(.vertical, 7)
    }

    private var rhythm: some View {
        SettingsGroup {
            SettingsToggle("Alternate sitting and standing", "Each break tells you when it is time to change.",
                           isOn: Binding(get: { engine.rhythm.enabled }, set: { engine.updateRhythm(enabled: $0) }))
            Group {
                counts("Sitting sessions in a row", .sitting, engine.rhythm.sitSessions) { engine.updateRhythm(sit: $0) }
                counts("Standing sessions in a row", .standing, engine.rhythm.standSessions) { engine.updateRhythm(stand: $0) }
                SettingsToggle("Remind me after the break", "A small card says: now stand up, or now sit down.",
                               isOn: $preferences.times.postureCard)
            }
            .opacity(engine.rhythm.enabled ? 1 : 0.42).disabled(!engine.rhythm.enabled)
            if engine.rhythm.enabled && !engine.rhythm.isDefaultCounts {
                SettingsRow("Back to a change at every break") {
                    Button("Reset") { engine.resetRhythmToDefault() }
                        .buttonStyle(CalmButton(theme: theme, height: 28))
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
                SettingsToggle("Pause during calls", "The timer stops while you are in a call, and no card or break appears on your screen.",
                               isOn: $preferences.calls)
            }
            SettingsGroup {
                VStack(alignment: .leading, spacing: 8) {
                    SettingsText("Pause now", "For a presentation, or a call in which you only listen. Stanza cannot notice those.")
                    HStack(spacing: 6) {
                        ForEach([15, 30, 60], id: \.self) { minutes in
                            Button("\(minutes) min") { engine.pause(minutes: minutes) }
                                .buttonStyle(CalmButton(theme: theme, height: 28))
                                .accessibilityLabel("Pause for \(minutes) minutes")
                        }
                    }
                }
                .padding(.vertical, 10)
                if !engine.isRunning {
                    SettingsRow(engine.caption) {
                        Button("Resume", action: engine.start).buttonStyle(CalmButton(theme: theme, height: 28))
                    }
                }
            }
        }
    }

    private var keys: some View {
        Group {
            SettingsGroup {
                SettingsToggle("Open Stanza from any app", "⌃⇧⌘S", isOn: Binding(get: { preferences.shortcut }, set: {
                    preferences.shortcut = $0
                    preferences.updateShortcut?()
                }))
            }
            Text("When Stanza is open").font(.system(size: 13, weight: .semibold)).padding(.top, 4).padding(.leading, 4)
            SettingsGroup {
                key("⌘1", "Start a break, or resume after a pause")
                key("⌘5", "Hold to snooze for \(preferences.times.snoozes[0]) minutes")
                key("⌘P", "Pause")
                key("⌘.", "Hide the card")
                key("⌘,", "Settings")
            }
            Text("During a break").font(.system(size: 13, weight: .semibold)).padding(.top, 4).padding(.leading, 4)
            SettingsGroup {
                key("esc", "Hold for \(preferences.times.skipHold) seconds to skip")
                key("⌘Z", "Undo a break you started by mistake")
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

/// A title, and its choices beside it. Many or long ones go below.
private struct SettingsChoice<Choice: Hashable>: View {
    let title: String
    let line: String?
    let choices: [Choice]
    let selected: Choice
    let name: (Choice) -> String
    let action: (Choice) -> Void

    init(_ title: String, _ line: String?, _ choices: [Choice], _ selected: Choice,
         _ name: @escaping (Choice) -> String = { "\($0)" }, action: @escaping (Choice) -> Void) {
        self.title = title
        self.line = line
        self.choices = choices
        self.selected = selected
        self.name = name
        self.action = action
    }

    private var segments: some View { Segments(title: title, choices: choices, selected: selected, name: name, action: action) }

    var body: some View {
        if choices.map(name).joined().count > 10 {
            VStack(alignment: .leading, spacing: 8) {
                SettingsText(title, line)
                segments
            }
            .padding(.vertical, 10)
        } else {
            SettingsRow(title, line) { segments }
        }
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
