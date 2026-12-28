import SwiftUI
import AppKit

struct MenuView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var preferences: Preferences
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Keep the full composition of the reminder at 80% of its size.
    static let size = NSSize(width: BreakAlertController.cardSize.width * 0.8,
                             height: (BreakAlertController.cardSize.height * 0.8).rounded())
    static let cornerRadius: CGFloat = 18
    @State private var renamed = ""
    private var theme: Theme { .of(scheme) }
    private var away: Bool { engine.activeMode == .away }
    private var paused: Bool { !engine.isRunning }

    private var canSnooze: Bool { engine.isBreakDue && !engine.reminderDismissed }
    private var pickingSnooze: Bool { preferences.page == .snooze && canSnooze }
    private var cardVisible: Bool { CardModel.visibleKind(for: engine) != nil }
    private var corner: Binding<Bool> {
        Binding(get: { preferences.corner },
                set: { preferences.chooseCorner($0, cardVisible: cardVisible) })
    }

    var body: some View {
        VStack(spacing: 0) {
            switch preferences.page {
            case .welcome:
                welcome
            case .setup:
                ReminderSetup(preferences: preferences, cardVisible: cardVisible)
            case .preview:
                CornerPreview(enabled: corner) { preferences.page = .timer }
            case .timer, .snooze, .choose, .change:
                meadow
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(theme.text).background(theme.background)
        .onChange(of: canSnooze) { available in
            if !available && preferences.page == .snooze { preferences.page = .timer }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: preferences.notice == nil ? 6 : 3) {
            Text("Welcome to Stanza")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(hex: 0xFBF0C9))
            Text("A little more movement")
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .tracking(-0.3)
                .accessibilityAddTraits(.isHeader)
            Text("Every 25 minutes, take a five-minute\nbreak or change position.")
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let notice = preferences.notice { noticeBar(notice) }
            HStack {
                Button { preferences.page = .setup } label: {
                    Text("Choose reminder").fontWeight(.semibold).frame(width: 141, height: 33)
                }
                .buttonStyle(PanelButton(theme: .dark, loud: true))
                .keyboardShortcut(.defaultAction)
                Button { preferences.page = .timer } label: {
                    Text("Use defaults").frame(width: 112, height: 33)
                }
                .buttonStyle(PanelButton(theme: .dark, loud: false))
                .help("Continue without changing settings")
                Spacer()
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.24), radius: 3, y: 1)
        .padding(.horizontal, 19).padding(.vertical, preferences.notice == nil ? 16 : 8)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(MeadowStill())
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
                Image(systemName: "xmark").frame(width: 26, height: 26).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Dismiss notice").help("Dismiss notice")
        }
        .font(.system(size: 12)).foregroundStyle(theme.text)
        .padding(.leading, 12).padding(.trailing, 3)
        .background(Capsule().fill(theme.quietFill))
    }

    private var thing: OneThing { engine.oneThing }
    private var changing: Bool { preferences.page == .change && thing.current != nil }
    /// The question fits beside the running desk clock. Other phases show it only on request.
    private var atDesk: Bool { engine.state == .desk && !engine.isOvertime }
    private var asking: Bool {
        thing.current == nil && (preferences.page == .choose || (atDesk && !thing.enough))
    }

    private func choose() { preferences.page = .choose }

    private func label(_ text: String, size: CGFloat = 14, edit: Bool = false) -> some View {
        ThingLabel(text: text, done: thing.current == nil, size: size,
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
        let compact = preferences.notice != nil
        let empty = OneThing.clean(changing ? renamed : preferences.draft) == nil
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                if !changing && !compact, let finished = thing.finished { label(finished) }
                Text(changing ? "Change your one thing"
                     : thing.finished != nil ? "Nice. What’s next?" : "One thing you want to get done today")
                    .font(.system(size: 19, weight: .semibold, design: .rounded)).tracking(-0.2)
                    .lineLimit(1).minimumScaleFactor(0.85)
                    .accessibilityAddTraits(.isHeader)
            }
            .shadow(color: Color(hex: 0x002F37).opacity(0.6), radius: 4, y: 1)
            .padding(.leading, 9).padding(.trailing, 36)
            .padding(.top, compact ? 0 : thing.finished != nil && !changing ? 1 : 7)
            Spacer(minLength: 0)
            if changing {
                ThingField(placeholder: "Your one thing", text: $renamed, onSubmit: saveChange)
                    .onAppear { renamed = thing.current ?? "" }
            } else {
                ThingField(placeholder: thing.finished != nil ? "The next one thing" : "Something you can finish today",
                           text: $preferences.draft, onSubmit: startThing)
                    .onAppear {
                        if preferences.draft.isEmpty { preferences.draft = thing.suggestion ?? "" }
                    }
            }
            Spacer(minLength: 0)
            if compact, let notice = preferences.notice {
                noticeBar(notice).padding(.bottom, 2)
            }
            HStack(spacing: 8) {
                Button(changing || engine.state != .desk ? "Save" : thing.finished != nil ? "Start" : "Start 25 min",
                       action: changing ? saveChange : startThing)
                    .buttonStyle(DeskButton(emphasis: .primary))
                    .frame(width: thing.finished != nil && !changing ? 84 : 120)
                    .disabled(empty).opacity(empty ? 0.55 : 1)
                if changing || !atDesk {
                    Button("Cancel") { preferences.page = .timer }
                        .buttonStyle(DeskButton()).frame(width: 90)
                    Spacer(minLength: 0)
                } else {
                    Button(action: engine.takeBreak) { PostureIcon.away.panelImage }
                        .buttonStyle(DeskButton()).frame(width: 40)
                        .accessibilityLabel("5 min break").help("Start a 5-minute break (⌘1)")
                    Button(action: engine.switchPosture) { engine.posture.opposite.icon.panelImage }
                        .buttonStyle(DeskButton()).frame(width: 40)
                        .accessibilityLabel(engine.postureAction).help(engine.postureAction)
                    pauseAction.labelStyle(.iconOnly).buttonStyle(DeskButton()).frame(width: 40)
                    Spacer(minLength: 0)
                    Button(thing.finished != nil ? "Enough for today" : "Not today") {
                        engine.setEnoughForToday(true)
                        preferences.page = .timer
                    }
                        .buttonStyle(DeskButton()).frame(width: thing.finished != nil ? 128 : 92)
                        .help("Only movement reminders for the rest of the day")
                }
            }
            .padding(.horizontal, 6).frame(height: compact ? 42 : 50)
        }
    }

    @ViewBuilder private var meadow: some View {
        if changing || asking {
            thingForm.modifier(MeadowPanel(complete: false)).overlay(alignment: .topTrailing) { options }
        } else {
            timer
        }
    }

    private var timer: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Crossfade phase changes without animating each tick.
            ZStack(alignment: .topLeading) {
                headline.id(engine.caption).transition(.opacity)
            }
            .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.16), value: engine.caption)
            .padding(.leading, 9).padding(.top, preferences.notice == nil ? 7 : 0)
            Spacer(minLength: 0)
            if let notice = preferences.notice { noticeBar(notice).padding(.bottom, 6) }
            if paused || (engine.state == .desk && !engine.isOvertime) {
                floatingToolbar
            } else {
                toolbar
                    .frame(height: 36)
                    .padding(7)
                    .background(GlassSurface())
            }
        }
        .modifier(MeadowPanel(complete: paused || (away && engine.isOvertime)))
        .overlay(alignment: .topTrailing) { options }
    }

    private var headline: some View {
        Group {
            if paused || !engine.isOvertime {
                countdown
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(engine.caption)
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .tracking(-0.35).lineLimit(1).minimumScaleFactor(0.8)
                        .accessibilityAddTraits(.isHeader)
                    if away, let current = thing.current {
                        Text("Next: " + current).font(.system(size: 14)).lineLimit(1).padding(.trailing, 60)
                    } else if !away, !pickingSnooze, let text = thing.shown {
                        label(text).padding(.trailing, 60)
                    } else {
                        Text(pickingSnooze ? "Remind me in" :
                             engine.reminderDismissed ? "No more prompts this interval." : elapsed)
                            .font(.system(size: 14))
                    }
                }
            }
        }
        .shadow(color: Color(hex: 0x002F37).opacity(0.6), radius: 4, y: 1)
        .accessibilityElement(children: .contain)
    }

    private var elapsed: String {
        (away ? "Finished " : "Due ") + TimerEngine.ago(engine.currentSeconds)
    }

    private var countdown: some View {
        let compact = preferences.notice != nil
        return HStack(spacing: 15) {
            CountdownRing(remaining: engine.remainingFraction, lineWidth: 4) {
                if paused {
                    Image(systemName: "pause.fill").font(.system(size: 22, weight: .medium))
                } else {
                    (away ? PostureIcon.away : engine.posture.icon).panelImage
                        .resizable().frame(width: 26, height: 26)
                }
            }
            .frame(width: 54, height: 54)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(away ? "Away" : engine.posture.title)
            if paused {
                pausedTitle
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    if !away, let current = thing.current {
                        label(current, size: 16, edit: true).padding(.trailing, 44)
                    } else {
                        Text(engine.caption)
                            .font(.system(size: 16, weight: .medium, design: .rounded))
                            .accessibilityAddTraits(.isHeader)
                    }
                    Text(engine.formattedTime)
                        .font(.system(size: compact ? 36 : away && thing.current != nil ? 38 : 44, weight: .medium, design: .rounded))
                        .monospacedDigit().tracking(-1.1)
                        .padding(.leading, -2)
                        .accessibilityLabel(TimerEngine.spokenTime(engine.currentSeconds))
                    if away, !compact, let current = thing.current {
                        Text("Next: " + current).font(.system(size: 13)).lineLimit(1).padding(.trailing, 44)
                    }
                }
            }
        }
        .padding(.top, compact ? 0 : (paused ? 13 : 6)).padding(.leading, 3)
    }

    private var pausedTitle: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(engine.pauseReason == .manual && !away ? "Paused" : engine.caption)
                .font(.system(size: engine.pauseReason == .manual ? 26 : 20, weight: .semibold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.75)
                .accessibilityAddTraits(.isHeader)
            if let current = thing.current, preferences.notice == nil { label(current) }
            if engine.isOvertime {
                Text(elapsed)
            } else {
                Text(engine.formattedTime + " remaining")
                    .monospacedDigit()
                    .accessibilityLabel(TimerEngine.spokenTime(engine.currentSeconds) + " remaining")
            }
        }
        .font(.system(size: 16))
        .frame(maxWidth: 192, alignment: .leading)
    }

    private var floatingToolbar: some View {
        HStack(spacing: 8) {
            Group {
                if paused { resumeAction } else { breakAction }
            }
            .buttonStyle(DeskButton(emphasis: .primary))
            .frame(width: 131)
            if !away {
                postureAction.buttonStyle(DeskButton()).frame(width: 105)
            }
            if !paused && thing.current == nil {
                Button(thing.finished != nil ? "+ Next" : "+ Add") { engine.setEnoughForToday(false) }
                    .buttonStyle(DeskButton()).frame(width: 68)
                    .help("Choose one thing to get done")
            }
            Spacer(minLength: 0)
            if !paused {
                pauseAction.labelStyle(.iconOnly).buttonStyle(DeskButton()).frame(width: 40)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 50)
    }

    @ViewBuilder private var toolbar: some View {
        if canSnooze && thing.current != nil && !pickingSnooze {
            HStack(spacing: 0) {
                breakAction.buttonStyle(GlassButton(.primary))
                Button("Keep going", action: engine.keepGoing).buttonStyle(GlassButton(.secondary))
                    .help("Another 25 minutes on the same thing (⌘3)")
                postureAction.buttonStyle(GlassButton(.secondary))
            }
        } else if canSnooze {
            ReminderActions(open: Binding(get: { pickingSnooze }, set: { preferences.page = $0 ? .snooze : .timer }),
                            menu: true, onSnooze: { engine.snooze(minutes: $0) }) {
                HStack(spacing: 0) {
                    breakAction.buttonStyle(GlassButton(.primary))
                    postureAction.buttonStyle(GlassButton(.secondary))
                }
            }
            .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.22), value: pickingSnooze)
        } else if engine.reminderDismissed {
            HStack(spacing: 0) {
                breakAction.buttonStyle(GlassButton(.primary))
                Button("Remind in 5 min") { engine.snooze() }
                    .buttonStyle(GlassButton(.secondary))
                    .help("Snooze for 5 minutes (⌘5)")
                Button(thing.current != nil ? "Keep going" : "Restart 25 min", action: engine.restartTimer)
                    .buttonStyle(GlassButton(.secondary))
            }
        } else {
            HStack(spacing: 0) {
                Button("Back to desk") { engine.backToDesk() }
                    .buttonStyle(GlassButton(.primary)).help("Back to desk (⌘1)")
                if engine.canUndoBreak {
                    Button("Undo break", action: engine.undoBreak)
                        .buttonStyle(GlassButton(.secondary))
                        .help("Restore the previous desk countdown (⌘Z)")
                }
                pauseAction.buttonStyle(GlassButton(.secondary)).padding(.leading, 4)
            }
        }
    }

    private var options: some View {
        Menu {
            ForEach(PanelCommand.available(for: engine)) { command in
                Button(command.title, action: command.perform)
                    .keyboardShortcut(KeyEquivalent(Character(command.key)))
            }
            if canSnooze && thing.current != nil {
                Menu("Snooze for…") {
                    ForEach(TimerEngine.snoozeMinutes, id: \.self) { minutes in
                        Button("\(minutes) minutes") { engine.snooze(minutes: minutes) }
                    }
                }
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
                    Text("Full meadow").tag(false)
                    Text("Compact corner card").tag(true)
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
        .environment(\.colorScheme, .dark)
        .frame(width: 26, height: 26)
        .background(Circle().fill(Color(hex: 0x122E2B).opacity(0.46)))
        .overlay(Circle().strokeBorder(.white.opacity(0.28)).allowsHitTesting(false))
        .overlay {
            HStack(spacing: 2) {
                ForEach(0..<3) { _ in
                    Circle().fill(.white).frame(width: 3, height: 3)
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
            HStack(spacing: 5) {
                PostureIcon.away.panelImage
                Text(engine.isBreakDue ? "Break" : "5 min break")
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
            HStack(spacing: 5) {
                engine.posture.opposite.icon.panelImage
                Text(engine.postureAction)
            }
        }
        .accessibilityValue(engine.posture.title)
        .accessibilityHint(engine.isBreakDue ? "Starts a new 25-minute interval" : "Keeps the current countdown")
        .help(engine.isBreakDue ? "Starts 25 minutes (⌘2)" : "Currently " + engine.posture.title)
    }
}

private struct MeadowPanel: ViewModifier {
    let complete: Bool
    func body(content: Content) -> some View {
        content
            .padding(12)
            .foregroundStyle(.white)
            .frame(width: MenuView.size.width, height: MenuView.size.height)
            .background(MeadowBackground(complete: complete))
            .clipped()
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
        VStack(alignment: .leading, spacing: 8) {
            Text("Choose your reminder")
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .accessibilityAddTraits(.isHeader)
            Text("You can change this anytime in the ⋯ menu.")
                .font(.system(size: 12.5)).foregroundStyle(theme.secondary)
            HStack(spacing: 10) {
                choice(compact: false)
                choice(compact: true)
            }
            HStack(spacing: 12) {
                Button("Back") { preferences.page = .welcome }.buttonStyle(.plain)
                Toggle("Launch at login", isOn: $login).toggleStyle(.checkbox)
                Spacer()
                Button {
                    preferences.chooseCorner(corner, cardVisible: cardVisible)
                    if login != preferences.login { preferences.toggleLogin() }
                    preferences.page = .timer
                } label: {
                    Text("Get started").fontWeight(.semibold).frame(width: 106, height: 32)
                }
                .buttonStyle(PanelButton(theme: theme, loud: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .font(.system(size: 13)).padding(.horizontal, 18)
    }

    private func choice(compact: Bool) -> some View {
        let selected = corner == compact
        let shape = RoundedRectangle(cornerRadius: 11)
        return Button { corner = compact } label: {
            HStack(spacing: 7) {
                ZStack(alignment: compact ? .topTrailing : .center) {
                    Color(hex: 0x708678)
                    if !compact { Color.black.opacity(0.28) }
                    MeadowStill()
                        .frame(width: compact ? 21 : 36, height: compact ? 13 : 20)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .padding(compact ? 3 : 0)
                }
                .frame(width: 48, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(compact ? "Corner card" : "Full meadow").font(.system(size: 12, weight: .semibold))
                    Text(compact ? "No dimming" : "Dims screens").font(.system(size: 11)).foregroundStyle(theme.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14)).foregroundStyle(selected ? theme.action : theme.secondary)
                    .accessibilityHidden(true)
            }
            .padding(9).frame(maxWidth: .infinity)
            .background(shape.fill(theme.quietFill.opacity(selected ? 1 : 0.35)))
            .overlay(shape.strokeBorder(selected ? theme.action : theme.border, lineWidth: selected ? 1.5 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A noninteractive sample of the actual compact card. No timer changes or dimming.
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
        HStack(spacing: 14) {
            BreakCardView(model: sample, onBreak: {}, onPosture: {}, onSnooze: { _ in }, onBack: {}, onClose: {})
                .scaleEffect(0.70).frame(width: 241, height: 135)
                .allowsHitTesting(false).accessibilityHidden(true)
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 10) {
                Text("Corner card").font(.system(size: 17, weight: .semibold, design: .rounded))
                Text("A still reminder without dimming your screens.").font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Use compact", isOn: $enabled).toggleStyle(.checkbox).font(.system(size: 12))
                Button(action: done) {
                    Text("Done").fontWeight(.medium).frame(width: 106, height: 29)
                }.buttonStyle(PanelButton(theme: .of(scheme), loud: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 18)
    }
}

/// Capsule button: accent-filled when loud, a quiet fill otherwise.
struct PanelButton: ButtonStyle {
    let theme: Theme
    let loud: Bool
    @Environment(\.colorSchemeContrast) var contrast
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(loud ? theme.actionText : theme.text)
            .background(Capsule().fill(loud ? theme.action : theme.quietFill))
            .overlay(Capsule().strokeBorder(theme.secondary.opacity(contrast == .increased ? 1 : hovered ? 0.35 : 0)))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule()).onHover { hovered = $0 }
    }
}
