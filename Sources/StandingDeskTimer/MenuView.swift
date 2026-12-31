import SwiftUI
import AppKit

struct MenuView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var preferences: Preferences
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let size = NSSize(width: 284, height: 380)
    static let cornerRadius: CGFloat = 20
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
            case .rhythm:
                RhythmSetup(engine: engine) { preferences.page = .timer }
            case .timer, .choose, .change:
                Group {
                    if changing || asking { thingForm } else { timer }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) { options.padding(.top, -17).padding(.trailing, -15) }
            }
        }
        .padding(18)
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(theme.ink).background(theme.ground)
        .overlay(shape.strokeBorder(theme.line, lineWidth: 1).allowsHitTesting(false))
    }

    private var welcome: some View {
        VStack(spacing: 6) {
            Text("Welcome to Stanza")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(theme.muted)
            Spacer(minLength: 0)
            Dial(seconds: 1100, onBreak: false, theme: theme, size: preferences.notice == nil ? 140 : 100, ring: false)
            Spacer(minLength: 0)
            title("Move every 25 minutes")
            Text("Take a short break, and alternate sitting and standing across sessions.")
                .font(.system(size: 13.5)).foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let notice = preferences.notice { noticeBar(notice) }
            Button("Choose reminder") { preferences.page = .setup }
                .buttonStyle(CalmButton(theme: theme, kind: .main, wide: true))
                .keyboardShortcut(.defaultAction)
            Button("Use defaults") { preferences.page = .timer }
                .buttonStyle(CalmButton(theme: theme, kind: .plain))
                .help("Continue without changing settings")
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 21, weight: .semibold)).tracking(-0.4)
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
                Text(text).fixedSize(horizontal: false, vertical: true)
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
        return VStack(spacing: 0) {
            Text(clockCaption).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.muted).lineLimit(1)
                .padding(.horizontal, 24)
            Spacer(minLength: 4)
            RingClock(seconds: engine.currentSeconds, total: total, onBreak: away, theme: theme,
                      size: preferences.notice == nil ? 116 : 90, paused: paused)
            Spacer(minLength: 4)
            if next, preferences.notice == nil, let finished = thing.finished {
                label(finished).padding(.bottom, 7)
            }
            Text(changing ? "Change your one thing" : next ? "Nice. What’s next?" : "One thing for today")
                .font(.system(size: 18, weight: .semibold)).tracking(-0.3)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 9)
            if changing {
                ThingField(placeholder: "Your one thing", text: $renamed, theme: theme, onSubmit: saveChange)
                    .onAppear { renamed = thing.current ?? "" }
            } else {
                ThingField(placeholder: next ? "The next one thing" : "Something you can finish",
                           text: $preferences.draft, theme: theme, onSubmit: startThing)
                    .onAppear {
                        if preferences.draft.isEmpty { preferences.draft = thing.suggestion ?? "" }
                    }
            }
            if let notice = preferences.notice { noticeBar(notice).padding(.top, 8) }
            Button(changing || engine.state != .desk ? "Save" : next ? "Start" : "Start 25 min",
                   action: changing ? saveChange : startThing)
                .buttonStyle(CalmButton(theme: theme, kind: .main, wide: true))
                .disabled(empty)
                .padding(.top, 10).padding(.bottom, 6)
            if changing || !atDesk {
                Button("Cancel") { preferences.page = .timer }
                    .buttonStyle(CalmButton(theme: theme, kind: .plain))
            } else {
                Button(next ? "Enough for today" : "Not today") {
                    engine.setEnoughForToday(true)
                    preferences.page = .timer
                }
                .buttonStyle(CalmButton(theme: theme, kind: .plain))
                .help("Only movement reminders for the rest of the day")
            }
        }
    }

    private var total: Int { away ? engine.intervalSeconds : TimerEngine.deskDuration }

    private var timer: some View {
        VStack(spacing: 0) {
            // Crossfade phase changes without animating each tick.
            ZStack {
                headline.id(engine.caption).transition(.opacity)
            }
            .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.16), value: engine.caption)
            Spacer(minLength: 4)
            RingClock(seconds: engine.currentSeconds, total: total, onBreak: away, theme: theme,
                      size: ringSize, paused: paused)
            Spacer(minLength: 4)
            detail
            Spacer(minLength: 4)
            if let notice = preferences.notice { noticeBar(notice).padding(.bottom, 8) }
            toolbar
        }
    }

    /// More buttons, smaller ring.
    private var ringSize: CGFloat {
        if preferences.notice != nil { return 116 }
        if !paused && away && engine.canTogglePostureSwitch && !engine.isOvertime {
            return next != nil ? 116 : 128
        }
        if !paused && away && engine.canTogglePostureSwitch && engine.isOvertime { return 154 }
        return !paused && (away || engine.isBreakDue) ? 146 : 176
    }

    @ViewBuilder private var headline: some View {
        if engine.isOvertime && !paused {
            VStack(spacing: 3) {
                title(engine.caption)
                    .foregroundStyle(away && engine.nextPostureChange != nil ? theme.accent : theme.ink)
                if away {
                    Text(elapsed).font(.system(size: 13)).foregroundStyle(theme.muted).lineLimit(1)
                }
            }
            .padding(.horizontal, 20)
        } else {
            HStack(spacing: 5) {
                if !paused && away && engine.isLongBreak {
                    TomatoMark(size: 13, theme: theme)
                } else if !paused && !away && engine.rhythmCaption != nil {
                    engine.posture.icon.smallImage
                } else if !paused && !away && engine.rhythm.nextBreakIsLong {
                    TomatoMark(size: 13, theme: theme)
                }
                Text(clockCaption)
                if !paused && !away && engine.rhythmCaption != nil && engine.rhythm.nextBreakIsLong {
                    TomatoMark(size: 12, theme: theme)
                }
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(theme.muted).lineLimit(1)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 24)
        }
    }

    private var clockCaption: String {
        if paused { return engine.caption }
        if engine.isOvertime { return engine.caption }
        if away { return TimerEngine.until(engine.isLongBreak ? "Long break" : "On a break", engine.deadline) }
        if let rhythmLabel = engine.rhythmCaption {
            if let end = engine.deadline {
                return rhythmLabel + " · " + end.formatted(date: .omitted, time: .shortened)
            }
            return rhythmLabel
        }
        let label = engine.snoozed ? "Reminder" : (engine.rhythm.nextBreakIsLong ? "Long break" : "Break")
        return TimerEngine.until(label, engine.deadline, "at")
    }

    private var next: String? { thing.current.map { "Next: " + $0 } }

    private var elapsed: String { "Finished " + TimerEngine.ago(engine.currentSeconds) }

    /// The line between the clock and the buttons.
    @ViewBuilder private var detail: some View {
        if away {
            if engine.isOvertime, let pending = engine.pendingPosture {
                let current = pending.opposite
                Button(engine.skipNextSwitch
                       ? (pending == .standing ? "Stand up next instead" : "Sit down next instead")
                       : "Stay \(current.title.lowercased()) instead",
                       action: engine.toggleSkipNextSwitch)
                    .buttonStyle(CalmButton(theme: theme, kind: .plain))
            } else {
                VStack(spacing: 6) {
                    if let pending = engine.pendingPosture {
                        PostureSwitchBanner(target: pending, skipped: engine.skipNextSwitch,
                                            theme: theme, onToggle: engine.toggleSkipNextSwitch)
                    }
                    if let next {
                        Text(next)
                            .font(.system(size: 13.5))
                            .multilineTextAlignment(.center)
                            .lineLimit(engine.pendingPosture != nil ? 1 : 2).truncationMode(.tail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        } else if let text = thing.shown {
            label(text, edit: thing.current != nil && atDesk)
        } else if atDesk {
            Button { engine.setEnoughForToday(false) } label: {
                HStack(spacing: 7) {
                    Image(systemName: "plus").font(.system(size: 12, weight: .medium))
                    Text(thing.finished != nil ? "Choose the next thing" : "Choose one thing for today")
                        .font(.system(size: 14))
                }
                .foregroundStyle(theme.muted).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else if engine.pauseReason == .meeting {
            Text("Goes on when the call ends.").font(.system(size: 13.5)).foregroundStyle(theme.muted)
        }
    }

    private var toolbar: some View {
        let quiet = CalmButton(theme: theme, wide: true)
        let main = CalmButton(theme: theme, kind: .main, wide: true)
        let plain = CalmButton(theme: theme, kind: .plain)
        return VStack(spacing: 8) {
            if paused {
                HStack(spacing: 8) {
                    resumeAction.buttonStyle(main)
                    if !away && !engine.rhythm.enabled { postureAction.buttonStyle(quiet) }
                }
            } else if engine.isBreakDue {
                if engine.reminderDismissed {
                    HStack(spacing: 8) {
                        breakAction.buttonStyle(main)
                        Button("Restart 25", action: engine.restartTimer).buttonStyle(quiet)
                            .help("Start a new 25-minute interval")
                    }
                } else {
                    breakAction.buttonStyle(main)
                }
                MinuteRow(title: "Snooze for", minutes: TimerEngine.snoozeMinutes, theme: theme) { engine.snooze(minutes: $0) }
            } else if away {
                HStack(spacing: 8) {
                    Button("Back to desk") { engine.backToDesk() }
                        .buttonStyle(engine.isOvertime ? main : quiet).help("Back to desk (⌘1)")
                    if engine.canUndoBreak {
                        Button("Undo", action: engine.undoBreak)
                            .buttonStyle(quiet)
                            .accessibilityLabel("Undo break").help("Restore the previous desk countdown (⌘Z)")
                    }
                }
                if !engine.isOvertime {
                    MinuteRow(title: "Break for", minutes: TimerEngine.breakMinutes, selected: engine.intervalSeconds / 60,
                              theme: theme, allowed: { engine.currentSeconds + $0 * 60 - engine.intervalSeconds > 0 }) { engine.setBreak(minutes: $0) }
                }
            } else if engine.rhythm.enabled {
                HStack(spacing: 8) {
                    breakAction.buttonStyle(quiet)
                    pauseAction.buttonStyle(quiet)
                }
            } else {
                HStack(spacing: 8) {
                    breakAction.buttonStyle(quiet)
                    postureAction.buttonStyle(quiet)
                }
                pauseAction.labelStyle(.titleOnly).buttonStyle(plain)
            }
        }
    }

    private var options: some View {
        Menu {
            ForEach(PanelCommand.available(for: engine)) { command in
                if asking || changing {
                    Button(command.title, action: command.perform)
                } else {
                    Button(command.title, action: command.perform)
                        .keyboardShortcut(KeyEquivalent(Character(command.key)))
                }
            }
            if (atDesk && asking) || (engine.rhythm.enabled && !away && !engine.isBreakDue) {
                Button(engine.postureAction, action: engine.switchPosture)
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
                Button("Clear your one thing", action: engine.clearThing)
            } else if thing.finished != nil {
                Divider()
                Button("Mark as not done", action: engine.uncheckThing)
            }
            Divider()
            Button(rhythmMenuTitle) { preferences.page = .rhythm }
            Toggle("Show your one thing on reminders", isOn: $preferences.thingOnCard)
            Menu("Reminder style") {
                Picker("Style", selection: corner) {
                    Text("Card in the middle").tag(false)
                    Text("Small card in the corner").tag(true)
                }.labelsHidden().pickerStyle(.inline)
                Button("Preview corner card…") { preferences.page = .preview }
            }
            Toggle("Show seconds in menu bar", isOn: $preferences.showSeconds)
            Toggle("Pause for calls", isOn: $preferences.calls)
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
        .help("Start a 5-minute break (⌘1). You can then make it 2 or 15.")
    }

    private var pauseAction: some View {
        Button { engine.pause() } label: {
            Label("Pause", systemImage: "pause.fill")
        }
        .accessibilityLabel("Pause")
        .help("Pause (⌘P)")
    }

    private var rhythmMenuTitle: String {
        if engine.rhythm.enabled {
            return "Sit / stand rhythm (\(engine.rhythm.summary))…"
        }
        return engine.rhythm.pomodoroLongBreak ? "Sit / stand rhythm (15′ long breaks)…" : "Sit / stand rhythm…"
    }

    private var postureAction: some View {
        Button(action: engine.switchPosture) {
            HStack(spacing: 6) {
                engine.posture.opposite.icon.panelImage
                Text(engine.postureAction)
            }
        }
        .accessibilityValue(engine.posture.title)
        .accessibilityHint("Keeps the current countdown")
        .help("Currently " + engine.posture.title)
    }
}

/// Variant C style session count pickers + Pomodoro long break toggle with tomato mark.
private struct RhythmSetup: View {
    @ObservedObject var engine: TimerEngine
    let done: () -> Void
    @Environment(\.colorScheme) private var scheme
    private var theme: Theme { .of(scheme) }

    private var enabled: Binding<Bool> {
        Binding(get: { engine.rhythm.enabled },
                set: { engine.updateRhythm(enabled: $0) })
    }

    private var pomodoro: Binding<Bool> {
        Binding(get: { engine.rhythm.pomodoroLongBreak },
                set: { engine.updateRhythm(pomodoroLongBreak: $0) })
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text("Sit / stand rhythm")
                    .font(.system(size: 18, weight: .semibold)).tracking(-0.3)
                    .accessibilityAddTraits(.isHeader)
                Text("Switch posture after your break.")
                    .font(.system(size: 12.5)).foregroundStyle(theme.muted)
            }
            Spacer(minLength: 8)
            HStack {
                Text("Use a rhythm").font(.system(size: 13, weight: .medium))
                Spacer()
                Toggle("", isOn: enabled).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(theme.main)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.quiet))
            Spacer(minLength: 8)
            VStack(spacing: 10) {
                sessionPicker(title: "Sitting sessions", icon: .sitting,
                              selected: engine.rhythm.sitSessions) { engine.updateRhythm(sit: $0) }
                sessionPicker(title: "Standing sessions", icon: .standing,
                              selected: engine.rhythm.standSessions) { engine.updateRhythm(stand: $0) }
            }
            .opacity(engine.rhythm.enabled ? 1 : 0.42)
            .disabled(!engine.rhythm.enabled)
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                TomatoMark(size: 16, active: engine.rhythm.pomodoroLongBreak, theme: theme)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Pomodoro long break")
                        .font(.system(size: 12.5, weight: .medium))
                    Text(engine.rhythm.enabled ? "15′ after each full cycle" : "15′ every 4 sessions")
                        .font(.system(size: 11)).foregroundStyle(theme.muted)
                }
                Spacer(minLength: 4)
                Toggle("", isOn: pomodoro).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(theme.main)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.quiet))
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if engine.rhythm.enabled && !engine.rhythm.isDefaultCounts {
                    Button("Default (3 + 1)") { engine.resetRhythmToDefault() }
                        .buttonStyle(CalmButton(theme: theme, kind: .quiet, wide: true))
                }
                Button("Done", action: done)
                    .buttonStyle(CalmButton(theme: theme, kind: .main, wide: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sessionPicker(title: String, icon: PostureIcon, selected: Int,
                               action: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                icon.smallImage
                Text(title)
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(theme.muted)
            HStack(spacing: 6) {
                ForEach(Array(PostureRhythm.sessionRange), id: \.self) { count in
                    let chosen = count == selected
                    Button { action(count) } label: {
                        Text("\(count)").monospacedDigit()
                    }
                    .buttonStyle(CalmButton(theme: theme, kind: chosen ? .quiet : .outline, wide: true))
                    .accessibilityLabel("\(title): \(count)")
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
        }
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
        VStack(spacing: 0) {
            Text("Choose your reminder")
                .font(.system(size: 18, weight: .semibold)).tracking(-0.3)
                .accessibilityAddTraits(.isHeader)
            Text("You can change this later in the ⋯ menu.")
                .font(.system(size: 12.5)).foregroundStyle(theme.muted).padding(.top, 3)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                choice(compact: false)
                choice(compact: true)
            }
            Spacer(minLength: 0)
            Toggle("Launch at login", isOn: $login).toggleStyle(.checkbox).font(.system(size: 13))
            Spacer(minLength: 0)
            Button("Get started") {
                preferences.chooseCorner(corner, cardVisible: cardVisible)
                if login != preferences.login { preferences.toggleLogin() }
                preferences.page = .timer
            }
            .buttonStyle(CalmButton(theme: theme, kind: .main, wide: true))
            .keyboardShortcut(.defaultAction)
            .padding(.bottom, 6)
            Button("Back") { preferences.page = .welcome }
                .buttonStyle(CalmButton(theme: theme, kind: .plain))
        }
    }

    private func choice(compact: Bool) -> some View {
        let selected = corner == compact
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { corner = compact } label: {
            VStack(spacing: 9) {
                ZStack(alignment: compact ? .topTrailing : .center) {
                    RoundedRectangle(cornerRadius: 7).fill(theme.track)
                    if !compact {
                        RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.34))
                    }
                    RoundedRectangle(cornerRadius: 3).fill(theme.slice)
                        .frame(width: compact ? 15 : 26, height: compact ? 20 : 35)
                        .padding(compact ? 5 : 0)
                }
                .frame(width: 96, height: 62)
                .accessibilityHidden(true)
                VStack(spacing: 1) {
                    Text(compact ? "In the corner" : "In the middle").font(.system(size: 12.5, weight: .semibold))
                    Text(compact ? "No dimming" : "Dims screens").font(.system(size: 11.5)).foregroundStyle(theme.muted)
                }
            }
            .padding(10).frame(maxWidth: .infinity)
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
        VStack(spacing: 11) {
            Text("Corner card").font(.system(size: 18, weight: .semibold)).tracking(-0.3)
            BreakCardView(model: sample, onBreak: {}, onSnooze: { _ in }, onBack: {}, onClose: {})
                .scaleEffect(0.7).frame(width: 166, height: 222)
                .allowsHitTesting(false).accessibilityHidden(true)
            Toggle("Use it", isOn: $enabled).toggleStyle(.checkbox).font(.system(size: 13))
            Button("Done", action: done)
                .buttonStyle(CalmButton(theme: .of(scheme), kind: .main, wide: true)).keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
