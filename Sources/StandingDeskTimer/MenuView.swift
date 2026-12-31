import SwiftUI
import AppKit

struct MenuView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var preferences: Preferences
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let size = NSSize(width: 400, height: 196)
    static let cornerRadius: CGFloat = 18
    @State private var renamed = ""
    /// Red when the panel asks you to move, like the reminder itself.
    private var alert: Bool { preferences.page == .timer && canSnooze }
    private var theme: Theme { .of(scheme, alert: alert) }
    private var away: Bool { engine.activeMode == .away }
    private var paused: Bool { !engine.isRunning }

    private var canSnooze: Bool { engine.isBreakDue && !engine.reminderDismissed }
    private var cardVisible: Bool { CardModel.visibleKind(for: engine) != nil }
    private var corner: Binding<Bool> {
        Binding(get: { preferences.corner },
                set: { preferences.chooseCorner($0, cardVisible: cardVisible) })
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        Group {
            switch preferences.page {
            case .welcome:
                welcome
            case .setup:
                ReminderSetup(preferences: preferences, cardVisible: cardVisible)
            case .preview:
                CornerPreview(enabled: corner) { preferences.page = .timer }
            case .timer, .choose, .change:
                Group {
                    if changing || asking { thingForm } else { timer }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .topTrailing) { options.padding(.top, -14).padding(.trailing, -14) }
            }
        }
        .padding(22)
        .overlay(alignment: .topTrailing) {
            if showsDial {
                Dial(seconds: engine.currentSeconds, onBreak: away, theme: theme, paused: paused)
                    .padding(.top, 16).padding(.trailing, 36)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .foregroundStyle(theme.ink).background(theme.ground)
        .overlay(shape.strokeBorder(theme.line, lineWidth: 1).allowsHitTesting(false))
    }

    /// The forms and a notice need the whole width.
    private var showsDial: Bool {
        switch preferences.page {
        case .timer, .choose, .change: return !changing && !asking && preferences.notice == nil
        case .preview, .welcome, .setup: return false
        }
    }
    private var dialRoom: CGFloat { showsDial ? 140 : 28 }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Welcome to Stanza")
                .font(.system(size: 13.5)).foregroundStyle(theme.muted)
            title("A little more movement")
            Text("Every 25 minutes, take a five-minute break or change position.")
                .font(.system(size: 13.5)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let notice = preferences.notice { noticeBar(notice) }
            HStack(spacing: 6) {
                Button("Choose reminder") { preferences.page = .setup }
                    .buttonStyle(CalmButton(theme: theme, kind: .main))
                    .keyboardShortcut(.defaultAction)
                Button("Use defaults") { preferences.page = .timer }
                    .buttonStyle(CalmButton(theme: theme, kind: .plain))
                    .help("Continue without changing settings")
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 24, weight: .semibold)).tracking(-0.4)
            .lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityAddTraits(.isHeader)
    }

    private var login: Binding<Bool> {
        Binding(get: { preferences.login }, set: { _ in preferences.toggleLogin() })
    }

    private func noticeBar(_ notice: Preferences.Notice) -> some View {
        HStack(spacing: 8) {
            switch notice {
            case .message(let text):
                Text(text)
            case .login:
                Text("Login needs approval.")
                Button("Open Login Items", action: preferences.openLoginItems)
                    .buttonStyle(.plain).fontWeight(.semibold).underline()
            }
            Spacer(minLength: 0)
            Button { preferences.notice = nil } label: {
                Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Dismiss notice").help("Dismiss notice")
        }
        .font(.system(size: 12)).foregroundStyle(theme.ink)
        .padding(.leading, 10).padding(.trailing, 2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.track))
    }

    private var thing: OneThing { engine.oneThing }
    private var changing: Bool { preferences.page == .change && thing.current != nil }
    /// The question fits beside the running desk clock. Other phases show it only on request.
    private var atDesk: Bool { engine.state == .desk && !engine.isOvertime }
    private var asking: Bool {
        thing.current == nil && (preferences.page == .choose || (atDesk && !thing.enough))
    }

    private func choose() { preferences.page = .choose }

    private func label(_ text: String, edit: Bool = false) -> some View {
        ThingLabel(text: text, done: thing.current == nil, theme: theme,
                   onCheck: engine.checkThing, onUncheck: engine.uncheckThing,
                   onEdit: edit ? { change() } : nil)
    }

    private func change() { preferences.page = .change }

    private func saveChange() {
        engine.renameThing(renamed)
        preferences.page = .timer
    }

    private func startThing() {
        guard OneThing.clean(preferences.draft) != nil else { return }
        engine.startThing(preferences.draft)
        preferences.draft = ""
        preferences.page = .timer
    }

    /// Asks for the first thing of the day, asks for the next one, or changes the current one.
    private var thingForm: some View {
        let next = thing.finished != nil && !changing
        let empty = OneThing.clean(changing ? renamed : preferences.draft) == nil
        return VStack(alignment: .leading, spacing: 0) {
            if next, preferences.notice == nil, let finished = thing.finished {
                label(finished).padding(.trailing, 28).padding(.bottom, 6)
            }
            Text(changing ? "Change your one thing" : next ? "Nice. What’s next?" : "One thing you want to get done today")
                .font(.system(size: 17, weight: .semibold)).tracking(-0.2)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if changing {
                ThingField(placeholder: "Your one thing", text: $renamed, theme: theme, onSubmit: saveChange)
                    .onAppear { renamed = thing.current ?? "" }
            } else {
                ThingField(placeholder: next ? "The next one thing" : "Something you can finish today",
                           text: $preferences.draft, theme: theme, onSubmit: startThing)
                    .onAppear {
                        if preferences.draft.isEmpty { preferences.draft = thing.suggestion ?? "" }
                    }
            }
            Spacer(minLength: 0)
            if let notice = preferences.notice {
                noticeBar(notice)
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                Button(changing || engine.state != .desk ? "Save" : next ? "Start" : "Start 25 min",
                       action: changing ? saveChange : startThing)
                    .buttonStyle(CalmButton(theme: theme, kind: .main))
                    .disabled(empty)
                if changing || !atDesk {
                    Button("Cancel") { preferences.page = .timer }
                        .buttonStyle(CalmButton(theme: theme, kind: .plain))
                } else {
                    Button(action: engine.takeBreak) { PostureIcon.away.panelImage }
                        .buttonStyle(CalmButton(theme: theme, square: true))
                        .accessibilityLabel("5 min break").help("Start a 5-minute break (⌘1)")
                    Button(action: engine.switchPosture) { engine.posture.opposite.icon.panelImage }
                        .buttonStyle(CalmButton(theme: theme, square: true))
                        .accessibilityLabel(engine.postureAction).help(engine.postureAction)
                    pauseAction.labelStyle(.iconOnly).buttonStyle(CalmButton(theme: theme, square: true))
                    Button(next ? "Enough for today" : "Not today") {
                        engine.setEnoughForToday(true)
                        preferences.page = .timer
                    }
                    .buttonStyle(CalmButton(theme: theme, kind: .plain))
                    .help("Only movement reminders for the rest of the day")
                }
            }
        }
    }

    private var timer: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Crossfade phase changes without animating each tick.
            ZStack(alignment: .topLeading) {
                headline.id(engine.caption).transition(.opacity)
            }
            .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.16), value: engine.caption)
            Spacer(minLength: 0)
            detail
            Spacer(minLength: 0)
            if let notice = preferences.notice {
                noticeBar(notice)
                Spacer(minLength: 0)
            }
            toolbar
        }
    }

    @ViewBuilder private var headline: some View {
        if engine.isOvertime {
            VStack(alignment: .leading, spacing: 4) {
                title(engine.caption)
                Text(engine.reminderDismissed ? "No more prompts this interval."
                     : away && !paused ? next ?? elapsed : elapsed)
                    .font(.system(size: 13.5)).foregroundStyle(theme.muted).lineLimit(1)
            }
            .padding(.trailing, dialRoom)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(clockCaption)
                    .font(.system(size: 13.5)).foregroundStyle(theme.muted).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.trailing, dialRoom)
                ClockText(seconds: engine.currentSeconds, size: preferences.notice == nil ? 44 : 34, suffix: paused ? " remaining" : "")
                    .foregroundStyle(paused ? theme.muted : theme.ink)
            }
        }
    }

    private var clockCaption: String {
        if paused { return engine.caption }
        if away { return TimerEngine.until("On a break", engine.deadline) }
        return TimerEngine.until(engine.snoozed ? "Reminder" : "Break", engine.deadline, "at")
    }

    private var next: String? { thing.current.map { "Next: " + $0 } }

    private var elapsed: String {
        (away ? "Finished " : "Due ") + TimerEngine.ago(engine.currentSeconds)
    }

    /// The line between the clock and the buttons.
    @ViewBuilder private var detail: some View {
        if away {
            if !engine.isOvertime, let next {
                Text(next).font(.system(size: 14)).lineLimit(1).padding(.trailing, dialRoom)
            }
        } else if let text = thing.shown {
            label(text, edit: thing.current != nil && atDesk).padding(.trailing, dialRoom)
        } else if atDesk {
            Button { engine.setEnoughForToday(false) } label: {
                HStack(spacing: 9) {
                    Image(systemName: "plus").font(.system(size: 12, weight: .medium)).frame(width: 18, height: 18)
                    Text(thing.finished != nil ? "Choose the next thing" : "Choose one thing for today")
                        .font(.system(size: 14))
                }
                .foregroundStyle(theme.muted).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            if paused {
                resumeAction.buttonStyle(CalmButton(theme: theme, kind: .main))
                if !away { postureAction.buttonStyle(CalmButton(theme: theme)) }
            } else if canSnooze {
                ReminderActions(theme: theme, onSnooze: { engine.snooze(minutes: $0) }) {
                    breakAction.buttonStyle(CalmButton(theme: theme, kind: .main))
                    postureAction.buttonStyle(CalmButton(theme: theme))
                }
            } else if engine.reminderDismissed {
                breakAction.buttonStyle(CalmButton(theme: theme, kind: .main))
                Button("Remind in 5 min") { engine.snooze() }
                    .buttonStyle(CalmButton(theme: theme))
                    .help("Snooze for 5 minutes (⌘5)")
                Button("Restart 25 min", action: engine.restartTimer)
                    .buttonStyle(CalmButton(theme: theme, kind: .plain))
            } else if away {
                Button("Back to desk") { engine.backToDesk() }
                    .buttonStyle(CalmButton(theme: theme)).help("Back to desk (⌘1)")
                if engine.canUndoBreak {
                    Button("Undo break", action: engine.undoBreak)
                        .buttonStyle(CalmButton(theme: theme))
                        .help("Restore the previous desk countdown (⌘Z)")
                }
                pauseAction.labelStyle(.titleOnly).buttonStyle(CalmButton(theme: theme, kind: .plain))
            } else {
                breakAction.buttonStyle(CalmButton(theme: theme))
                postureAction.buttonStyle(CalmButton(theme: theme))
                pauseAction.labelStyle(.titleOnly).buttonStyle(CalmButton(theme: theme, kind: .plain))
            }
        }
    }

    private var options: some View {
        Menu {
            ForEach(PanelCommand.available(for: engine)) { command in
                Button(command.title, action: command.perform)
                    .keyboardShortcut(KeyEquivalent(Character(command.key)))
            }
            if !paused {
                Menu("Pause for…") {
                    ForEach([15, 30, 60], id: \.self) { minutes in
                        Button("\(minutes) minutes") { engine.pause(minutes: minutes) }
                    }
                }
            }
            Button(away ? "Restart break" : "Restart 25 min") { engine.restartTimer() }
            if thing.current == nil && !asking {
                Divider()
                Button(thing.finished != nil ? "Choose the next thing…" : "Choose one thing for today…", action: choose)
            }
            if thing.current != nil {
                Divider()
                Button("Mark as done", action: engine.checkThing)
                Button("Change your one thing…", action: change)
            } else if thing.finished != nil {
                Divider()
                Button("Mark as not done", action: engine.uncheckThing)
            }
            Divider()
            Toggle("Show your one thing on reminders", isOn: $preferences.thingOnCard)
            Menu("Reminder style") {
                Picker("Style", selection: corner) {
                    Text("Card in the middle").tag(false)
                    Text("Small card in the corner").tag(true)
                }.labelsHidden().pickerStyle(.inline)
                Button("Preview corner card…") { preferences.page = .preview }
            }
            if #available(macOS 14.2, *) {
                Toggle("Pause for Teams calls", isOn: $preferences.teams)
            }
            Menu("Sound") {
                Picker("Sound", selection: $preferences.sounds) {
                    ForEach(SoundChoice.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.inline)
            }
            Toggle("Launch at login", isOn: login)
            Toggle("Enable panel shortcut    ⌃⇧⌘S", isOn: Binding(get: { preferences.shortcut }, set: {
                preferences.shortcut = $0
                preferences.updateShortcut?()
            }))
            Divider()
            Button("Quit Stanza") { NSApplication.shared.terminate(nil) }
        } label: {
            // Keep the native menu's label insets out of the dot alignment.
            Text(verbatim: " ")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
        .frame(width: 26, height: 26)
        .overlay {
            HStack(spacing: 2) {
                ForEach(0..<3) { _ in
                    Circle().fill(theme.muted).frame(width: 3, height: 3)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .frame(width: 46, height: 46).contentShape(Rectangle())
        .accessibilityLabel("Timer options and settings").help("Timer options and settings")
    }

    private var resumeAction: some View {
        let meeting = engine.pauseReason == .meeting
        return Button(action: engine.start) {
            Label(meeting ? "Resume now" : "Resume", systemImage: "play.fill")
        }
        .help(meeting ? "Resume for this call only (⌘1)" : "Resume (⌘1)")
        .accessibilityHint(meeting ? "Overrides this call only. Future meetings still pause." : "Resumes the countdown")
    }

    private var breakAction: some View {
        Button(action: engine.takeBreak) {
            HStack(spacing: 6) {
                PostureIcon.away.panelImage
                Text("Break")
            }
        }
        .help("Start a 5-minute break (⌘1)")
    }

    private var pauseAction: some View {
        Button { engine.pause() } label: {
            Label("Pause", systemImage: "pause.fill")
        }
        .accessibilityLabel("Pause")
        .help("Pause (⌘P)")
    }

    private var postureAction: some View {
        Button(action: engine.switchPosture) {
            HStack(spacing: 6) {
                if !canSnooze { engine.posture.opposite.icon.panelImage }
                Text(engine.postureAction)
            }
        }
        .accessibilityValue(engine.posture.title)
        .accessibilityHint(engine.isBreakDue ? "Starts a new 25-minute interval" : "Keeps the current countdown")
        .help(engine.isBreakDue ? "Starts 25 minutes (⌘2)" : "Currently " + engine.posture.title)
    }
}

/// Keep setup choices local until Get started. Back and Escape discard the draft.
private struct ReminderSetup: View {
    @ObservedObject var preferences: Preferences
    let cardVisible: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var corner: Bool
    @State private var login: Bool
    private var theme: Theme { .of(scheme) }

    init(preferences: Preferences, cardVisible: Bool) {
        self.preferences = preferences
        self.cardVisible = cardVisible
        _corner = State(initialValue: preferences.corner)
        _login = State(initialValue: preferences.login)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Choose your reminder")
                .font(.system(size: 17, weight: .semibold)).tracking(-0.2)
                .accessibilityAddTraits(.isHeader)
            Text("You can change this anytime in the ⋯ menu.")
                .font(.system(size: 12.5)).foregroundStyle(theme.muted).padding(.top, 2)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                choice(compact: false)
                choice(compact: true)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Button("Get started") {
                    preferences.chooseCorner(corner, cardVisible: cardVisible)
                    if login != preferences.login { preferences.toggleLogin() }
                    preferences.page = .timer
                }
                .buttonStyle(CalmButton(theme: theme, kind: .main))
                .keyboardShortcut(.defaultAction)
                Button("Back") { preferences.page = .welcome }
                    .buttonStyle(CalmButton(theme: theme, kind: .plain))
                Spacer(minLength: 0)
                Toggle("Launch at login", isOn: $login).toggleStyle(.checkbox).font(.system(size: 13))
            }
        }
    }

    private func choice(compact: Bool) -> some View {
        let selected = corner == compact
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { corner = compact } label: {
            HStack(spacing: 9) {
                ZStack(alignment: compact ? .topTrailing : .center) {
                    RoundedRectangle(cornerRadius: 5).fill(theme.track)
                    RoundedRectangle(cornerRadius: 2.5).fill(theme.accent)
                        .frame(width: compact ? 14 : 22, height: compact ? 8 : 11)
                        .padding(compact ? 3 : 0)
                }
                .frame(width: 42, height: 28)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(compact ? "In the corner" : "In the middle").font(.system(size: 12.5, weight: .semibold))
                    Text(compact ? "Small card" : "Large card").font(.system(size: 11.5)).foregroundStyle(theme.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(9).frame(maxWidth: .infinity)
            .background(shape.fill(theme.quiet.opacity(selected ? 1 : 0)))
            .overlay(shape.strokeBorder(selected ? theme.main : theme.line, lineWidth: selected ? 1.5 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A noninteractive sample of the actual small card. It changes no timer.
private struct CornerPreview: View {
    @Binding var enabled: Bool
    let done: () -> Void
    @Environment(\.colorScheme) private var scheme
    private var sample: CardModel {
        let model = CardModel()
        model.compact = true
        return model
    }

    var body: some View {
        HStack(spacing: 20) {
            BreakCardView(model: sample, onBreak: {}, onPosture: {}, onSnooze: { _ in }, onBack: {}, onClose: {})
                .scaleEffect(0.62).frame(width: 213, height: 109)
                .allowsHitTesting(false).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text("Corner card").font(.system(size: 17, weight: .semibold)).tracking(-0.2)
                Toggle("Use it", isOn: $enabled).toggleStyle(.checkbox).font(.system(size: 13))
                Button("Done", action: done)
                    .buttonStyle(CalmButton(theme: .of(scheme), kind: .main)).keyboardShortcut(.defaultAction)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
