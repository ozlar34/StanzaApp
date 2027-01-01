import SwiftUI
import AppKit

/// The panel under the menu bar: one large clock, one line, two buttons.
struct MenuView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var preferences: Preferences
    @ObservedObject var hold: BreakHold
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let size = NSSize(width: 284, height: 372)
    /// The window is larger, for the shadow.
    static let windowSize = NSSize(width: size.width + 2 * Glass.shadowRoom, height: size.height + 2 * Glass.shadowRoom)
    @State private var renamed = ""
    @State private var menuAnchor = MenuAnchor.Holder()
    private let menu: TimerMenu
    private var theme: Theme { .of(scheme) }
    private var away: Bool { engine.activeMode == .away }
    private var paused: Bool { !engine.isRunning }
    private var cardVisible: Bool { CardModel.visibleKind(for: engine) != nil }

    init(engine: TimerEngine, preferences: Preferences, hold: BreakHold? = nil, menu: TimerMenu? = nil) {
        self.engine = engine
        self.preferences = preferences
        self.hold = hold ?? BreakHold(engine: engine)
        self.menu = menu ?? TimerMenu(engine: engine, preferences: preferences)
    }

    var body: some View {
        Group {
            switch preferences.page {
            case .welcome:
                welcome
            case .setup:
                ReminderSetup(preferences: preferences, cardVisible: cardVisible)
            case .timer, .choose, .change:
                Group {
                    if changing || asking { thingForm } else { timer }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) { options.padding(.top, -10).padding(.trailing, -10) }
            }
        }
        .padding(18)
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(theme.ink)
        .modifier(Glass())
        .padding(Glass.shadowRoom)
    }

    private var welcome: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            Badge(size: preferences.notice == nil ? 84 : 60)
            Spacer(minLength: 0)
            title("Move every 25 minutes")
            Text("Stanza reminds you to take a short break, and covers your screens while you are away.")
                .font(.system(size: 13.5)).foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let notice = preferences.notice { NoticeBar(notice: notice, preferences: preferences) }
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
            .font(.system(size: 20, weight: .semibold)).tracking(-0.3)
            .lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityAddTraits(.isHeader)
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
            caption
            Spacer(minLength: 4)
            RingClock(seconds: engine.currentSeconds, total: total, onBreak: away, theme: theme,
                      size: preferences.notice == nil ? (next ? 96 : 118) : 76, paused: paused)
            Spacer(minLength: 4)
            if next, preferences.notice == nil, let finished = thing.finished {
                label(finished).padding(.bottom, 8)
            }
            Text(changing ? "Change your one thing" : next ? "Nice. What’s next?" : "One thing for today")
                .font(.system(size: 17, weight: .semibold)).tracking(-0.2)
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
            if let notice = preferences.notice { NoticeBar(notice: notice, preferences: preferences).padding(.top, 8) }
            Button(changing || engine.state != .desk ? "Save" : next ? "Start" : "Start 25 min",
                   action: changing ? saveChange : startThing)
                .buttonStyle(CalmButton(theme: theme, kind: .main, wide: true))
                .disabled(empty)
                .padding(.top, 10).padding(.bottom, 4)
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
        .padding(.bottom, -6)
    }

    private var total: Int { away ? engine.intervalSeconds : TimerEngine.deskDuration }

    private var timer: some View {
        VStack(spacing: 0) {
            // Crossfade phase changes without animating each tick.
            ZStack { caption.id(engine.caption).transition(.opacity) }
                .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.16), value: engine.caption)
            Spacer(minLength: 4)
            RingClock(seconds: engine.currentSeconds, total: total, onBreak: away, theme: theme, size: ringSize, paused: paused)
            Spacer(minLength: 4)
            // Always one line high, so the clock stays in its place.
            ZStack { detail }.frame(minHeight: 24)
            Spacer(minLength: 4)
            if let notice = preferences.notice { NoticeBar(notice: notice, preferences: preferences).padding(.bottom, 8) }
            toolbar
        }
    }

    private var ringSize: CGFloat {
        if preferences.notice != nil { return engine.isBreakDue ? 110 : 136 }
        return !paused && engine.isBreakDue ? 158 : 183
    }

    /// One quiet line above the clock. It gets louder only when it asks for something.
    private var caption: some View {
        let loud = engine.isOvertime && !paused
        return HStack(spacing: 5) {
            if !paused && away && engine.isLongBreak && !engine.isOvertime { TomatoMark(size: 13) }
            if !paused && !away && !loud && engine.rhythmCaption != nil { engine.posture.icon.image(side: 13) }
            Text(clockCaption)
            if !paused && !away && !loud && engine.rhythm.nextBreakIsLong { TomatoMark(size: 13) }
        }
        .font(.system(size: loud ? 17 : 13, weight: loud ? .semibold : .medium))
        .foregroundStyle(loud ? theme.ink : theme.muted).lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .frame(height: 22)
        .padding(.horizontal, 24)
    }

    private var clockCaption: String {
        // The line under the clock already says which posture comes next.
        if !paused && away && engine.isOvertime && engine.pendingPosture != nil { return "Break complete" }
        if paused || engine.isOvertime { return engine.caption }
        if away { return TimerEngine.until(engine.isLongBreak ? "Long break" : "Break", engine.deadline) }
        if let rhythmLabel = engine.rhythmCaption {
            if let end = engine.deadline {
                return rhythmLabel + " · " + end.formatted(date: .omitted, time: .shortened)
            }
            return rhythmLabel
        }
        let label = engine.snoozed ? "Reminder" : (engine.rhythm.nextBreakIsLong ? "Long break" : "Break")
        return TimerEngine.until(label, engine.deadline, "at")
    }

    /// The line between the clock and the buttons.
    @ViewBuilder private var detail: some View {
        if away {
            VStack(spacing: 7) {
                if let pending = engine.pendingPosture, !paused {
                    NextPosture(target: pending, skipped: engine.skipNextSwitch, ink: theme.ink, onToggle: engine.toggleSkipNextSwitch)
                } else if engine.isOvertime && !paused {
                    Text("Finished " + TimerEngine.ago(engine.currentSeconds)).font(.system(size: 14)).foregroundStyle(theme.muted)
                }
                if let current = thing.current {
                    Text("Then: " + current).font(.system(size: 14)).foregroundStyle(theme.ink.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .lineLimit(engine.pendingPosture != nil ? 1 : 2).truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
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
            Text("Goes on when the call ends").font(.system(size: 14)).foregroundStyle(theme.muted)
        }
    }

    private var toolbar: some View {
        let quiet = CalmButton(theme: theme, wide: true)
        let main = CalmButton(theme: theme, kind: .main, wide: true)
        return VStack(spacing: 8) {
            if paused {
                resumeAction.buttonStyle(main)
            } else if engine.isBreakDue {
                HStack(spacing: 8) {
                    breakAction.buttonStyle(main)
                    if engine.reminderDismissed {
                        Button("Restart 25", action: engine.restartTimer).buttonStyle(quiet)
                            .help("Start a new 25-minute interval")
                    }
                }
                SnoozePills(theme: theme, height: 36) { engine.snooze(minutes: $0) }
            } else if away && engine.isOvertime {
                Button("Back to desk") { engine.backToDesk() }.buttonStyle(main).help("Back to desk (⌘1)")
            } else if away {
                HStack(spacing: 8) {
                    HoldButton(hold: hold, ink: theme.ink, width: nil, height: 36)
                    if engine.canUndoBreak {
                        Button("Undo", action: engine.undoBreak).buttonStyle(quiet)
                            .accessibilityLabel("Undo break").help("Go back to the countdown from before (⌘Z)")
                    }
                }
            } else {
                HStack(spacing: 8) {
                    breakAction.buttonStyle(quiet)
                    Button("Pause") { engine.pause() }.buttonStyle(quiet).help("Pause (⌘P)")
                }
            }
        }
    }

    private var options: some View {
        Button {
            menuAnchor.open(menu.options(formShown: asking || changing))
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.muted)
                .frame(width: 40, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(MenuAnchor(holder: menuAnchor))
        .accessibilityLabel("More actions and settings").help("More actions and settings")
    }

    private var resumeAction: some View {
        let meeting = engine.pauseReason == .meeting
        return Button(meeting ? "Resume now" : "Resume", action: engine.start)
            .help(meeting ? "Resume for this call only (⌘1)" : "Resume (⌘1)")
            .accessibilityHint(meeting ? "Overrides this call only. Future meetings still pause." : "Resumes the countdown")
    }

    private var breakAction: some View {
        Button("Start break", action: engine.takeBreak)
            .help("Start a 5-minute break (⌘1). You can then make it 2 or 15.")
    }
}

/// Tells where the ⋯ menu opens, also when VoiceOver presses the button.
private struct MenuAnchor: NSViewRepresentable {
    final class Holder {
        weak var view: NSView?
        func open(_ menu: NSMenu) {
            guard let view else { return }
            menu.popUp(positioning: nil, at: NSPoint(x: 4, y: view.isFlipped ? view.bounds.height : 0), in: view)
        }
    }
    let holder: Holder

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { holder.view = view }
}

/// A short message with a way to close it, in the panel and in the settings.
struct NoticeBar: View {
    let notice: Preferences.Notice
    @ObservedObject var preferences: Preferences
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = Theme.of(scheme)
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
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 24, height: 24).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Close notice").help("Close notice")
        }
        .font(.system(size: 12)).foregroundStyle(theme.ink)
        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.quiet))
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
            Text("You can change this later in Settings.")
                .font(.system(size: 13)).foregroundStyle(theme.muted).padding(.top, 3)
            Spacer(minLength: 0)
            StyleChoice(corner: $corner)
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
            .padding(.bottom, 4)
            Button("Back") { preferences.page = .welcome }
                .buttonStyle(CalmButton(theme: theme, kind: .plain))
        }
    }
}

/// Two small pictures: what covers your screens and what does not.
struct StyleChoice: View {
    @Binding var corner: Bool
    var height: CGFloat = 70
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            choice(compact: false)
            choice(compact: true)
        }
    }

    private func choice(compact: Bool) -> some View {
        let theme = Theme.of(scheme)
        let selected = corner == compact
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { corner = compact } label: {
            VStack(spacing: 8) {
                picture(compact: compact).frame(height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                VStack(spacing: 1) {
                    Text(compact ? "Small card" : "Whole screen").font(.system(size: 13, weight: .semibold))
                    Text(compact ? "In the corner" : "The break covers it").font(.system(size: 11.5)).foregroundStyle(theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(9).frame(maxWidth: .infinity)
            .background(shape.fill(selected ? theme.quiet : .clear))
            .overlay(shape.strokeBorder(selected ? AnyShapeStyle(Theme.warm) : AnyShapeStyle(theme.line), lineWidth: selected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func picture(compact: Bool) -> some View {
        GeometryReader { box in
            let w = box.size.width, h = box.size.height
            if compact {
                LinearGradient(colors: [Color(hex: 0x9DB7D9), Color(hex: 0x6F86B5)], startPoint: .top, endPoint: .bottom)
                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.55)).frame(width: w * 0.5, height: h * 0.5)
                    .position(x: w * 0.36, y: h * 0.56)
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.warm).frame(width: 8, height: 8)
                    Capsule().fill(.white.opacity(0.9)).frame(width: 16, height: 3)
                }
                .padding(4).background(RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0x22222C)))
                .position(x: w - 24, y: 13)
            } else {
                Glow(shade: w * 0.5)
                VStack(spacing: 4) {
                    Capsule().fill(.white).frame(width: w * 0.42, height: 5)
                    Capsule().fill(.white.opacity(0.5)).frame(width: w * 0.3, height: 2.5)
                    Capsule().fill(Theme.glowText).frame(width: w * 0.14, height: 5).padding(.top, 4)
                }
                .position(x: w / 2, y: h * 0.5)
            }
        }
    }
}
