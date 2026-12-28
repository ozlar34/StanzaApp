import AppKit
import Combine
import SwiftUI

/// A nonactivating reminder or break timer, with a click-through dim behind it.
final class BreakAlertController {
    private let engine: TimerEngine
    private let preferences: Preferences
    private var panel: NSPanel?
    private var backdrops: [NSWindow] = []
    private let model = CardModel()
    private var watcher: AnyCancellable?
    private var isShown = false

    static let cardSize = NSSize(width: 520, height: 228)
    static let compactSize = NSSize(width: 344, height: 192)
    private static let shadowInset: CGFloat = 24
    private var size: NSSize {
        let card = model.compact ? Self.compactSize : Self.cardSize
        return NSSize(width: card.width + 2 * Self.shadowInset, height: card.height + 2 * Self.shadowInset)
    }
    private var dimLevel: CGFloat { model.kind == .onBreak ? 0.16 : 0.22 }

    init(engine: TimerEngine, preferences: Preferences) {
        self.preferences = preferences
        self.engine = engine
        // Follow every change, whoever made it: hotkey, Stream Deck, panel,
        // sleep or wake. @Published fires in willSet, so read on the next turn.
        watcher = engine.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
        sync()
    }

    private func sync() {
        guard let kind = CardModel.visibleKind(for: engine) else { return close() }
        if model.canUndoBreak != engine.canUndoBreak { model.canUndoBreak = engine.canUndoBreak }
        if model.posture != engine.posture { model.posture = engine.posture }
        let thing = preferences.thingOnCard ? engine.oneThing : OneThing()
        if model.thing != thing { model.thing = thing }
        let canKeepGoing = engine.oneThing.current != nil
        if model.canKeepGoing != canKeepGoing { model.canKeepGoing = canKeepGoing }
        if !isShown {
            model.compact = preferences.corner
            model.show(kind, seconds: engine.currentSeconds)
            present()
        } else if model.kind != kind {
            model.show(kind, seconds: engine.currentSeconds)
            fade(cardTo: 1, dimTo: dimLevel, duration: 0.40)
        } else if kind == .onBreak, model.seconds != engine.currentSeconds {
            model.seconds = engine.currentSeconds
        }
    }

    private func present() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.setContentSize(size)
        isShown = true

        // The screen under the mouse is the one you are looking at.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let point = model.compact
                ? NSPoint(x: visible.maxX - size.width + Self.shadowInset - 16,
                          y: visible.maxY - size.height + Self.shadowInset - 16)
                : NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
            panel.setFrameOrigin(point)
        }
        panel.ignoresMouseEvents = true
        let frames = model.compact ? [] : NSScreen.screens.map(\.frame)
        if backdrops.map(\.frame) != frames {
            backdrops.forEach { $0.orderOut(nil) }
            backdrops = model.compact ? [] : NSScreen.screens.map(Self.makeBackdrop)
            for backdrop in backdrops {
                backdrop.orderFrontRegardless()
            }
        }
        panel.contentView?.layoutSubtreeIfNeeded()
        // Ordering the panel without making it key leaves typing in the current app.
        panel.orderFrontRegardless()
        fade(cardTo: 1, dimTo: dimLevel, duration: 0.62)
        // Don't intercept clicks intended for the application underneath on arrival.
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.08 : 0.26)) { [weak self] in
            guard let self, self.isShown, self.panel === panel else { return }
            panel.ignoresMouseEvents = false
        }
    }

    private func close() {
        guard isShown, let panel else { return }
        isShown = false
        panel.ignoresMouseEvents = true
        fade(cardTo: 0, dimTo: 0, duration: 0.36) { [weak self] in
            guard let self, !self.isShown, self.panel === panel else { return }
            panel.orderOut(nil)
            panel.contentView = nil
            self.panel = nil
            self.backdrops.forEach { $0.orderOut(nil) }
            self.backdrops.removeAll()
        }
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // Commit once. Each screen's compositor can then sample the same curve at
    // its own refresh rate, even when the main run loop is busy.
    private func fade(cardTo cardAlpha: CGFloat, dimTo dimAlpha: CGFloat, duration: TimeInterval,
                      completion: (() -> Void)? = nil) {
        let duration = reduceMotion ? 0.16 : duration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock(completion)
        func animate(_ window: NSWindow, to target: CGFloat, over seconds: TimeInterval) {
            guard let view = window.contentView, let layer = view.layer else { return }
            // Reverse in flight from the image on screen, not the last target.
            let start = layer.presentation()?.opacity ?? layer.opacity
            view.alphaValue = target
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = start
            fade.toValue = target
            fade.duration = seconds
            // The default cadence can be lower than an external display's refresh rate.
            if let fps = window.screen?.maximumFramesPerSecond, fps > 60 {
                fade.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: Float(fps), preferred: Float(fps))
            }
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(fade, forKey: "opacity")
        }
        // Let the card come into focus just ahead of the surrounding dim.
        if let panel { animate(panel, to: cardAlpha, over: min(duration, 0.48)) }
        for backdrop in backdrops { animate(backdrop, to: dimAlpha, over: duration) }
        CATransaction.commit()
    }

    /// Black, click-through, never key: typing still reaches the app below.
    private static func makeBackdrop(for screen: NSScreen) -> NSWindow {
        let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.setFrame(screen.frame, display: false)
        w.animationBehavior = .none
        w.backgroundColor = .clear
        let shade = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        shade.wantsLayer = true
        shade.layer?.backgroundColor = NSColor.black.cgColor
        shade.alphaValue = 0
        w.contentView = shade
        w.isOpaque = false
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        // Over app windows, under the card (.statusBar) and the menu bar.
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        w.sharingType = .none
        return w
    }

    private func makePanel() -> NSPanel {
        let panel = CardPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.animationBehavior = .none
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        // The system shadow leaves a dark outline as the content fades out.
        // Include the shadow in the animated surface instead.
        panel.hasShadow = false
        // Shows over full-screen apps and on every Space.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let host = FirstClickHostingView(rootView: BreakCardView(
            model: model,
            onBreak: { [weak self] in
                guard let self, self.engine.isBreakDue else { return }
                self.engine.takeBreak()
            },
            onPosture: { [weak self] in
                guard let self, self.engine.isBreakDue else { return }
                self.engine.switchPosture()
            },
            onSnooze: { [weak self] minutes in self?.engine.snooze(minutes: minutes) },
            onBack: { [weak self] in self?.engine.backToDesk() },
            onClose: { [weak self] in self?.engine.dismiss() },
            onUndo: { [weak self] in self?.engine.undoBreak() },
            onKeepGoing: { [weak self] in self?.engine.keepGoing() },
            onCheck: { [weak self] in self?.engine.checkThing() },
            onUncheck: { [weak self] in self?.engine.uncheckThing() }
        )
        .shadow(color: .black.opacity(0.24), radius: 10, y: 5)
        .padding(Self.shadowInset))
        host.frame = NSRect(origin: .zero, size: size)
        host.wantsLayer = true
        // Composite the moving scene and its poster together during window fades.
        host.layer?.allowsGroupOpacity = true
        host.alphaValue = 0
        panel.contentView = host
        return panel
    }
}

/// What the card shows. A copy of the engine's values, so the card keeps its
/// last picture while it fades out.
final class CardModel: ObservableObject {
    enum Kind { case reminder, onBreak }
    @Published private(set) var kind: Kind = .reminder
    @Published var compact = false
    @Published var posture: Posture = .sitting
    @Published var seconds = 0
    @Published var pickingSnooze = false
    @Published var canUndoBreak = false
    @Published var thing = OneThing()
    @Published var canKeepGoing = false

    static func visibleKind(for engine: TimerEngine) -> Kind? {
        switch engine.state {
        case .away: return engine.breakHidden ? nil : .onBreak
        case .desk: return engine.reminderVisible ? .reminder : nil
        case .paused: return nil
        }
    }

    func show(_ kind: Kind, seconds: Int) {
        pickingSnooze = false
        self.kind = kind
        self.seconds = seconds
    }
}

final class CardPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The card never becomes key, so its buttons must react to the first click
/// instead of spending it on focusing the window.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct BreakCardView: View {
    @ObservedObject var model: CardModel
    let onBreak: () -> Void
    let onPosture: () -> Void
    let onSnooze: (_ minutes: Int) -> Void
    let onBack: () -> Void
    let onClose: () -> Void
    var onUndo: () -> Void = {}
    var onKeepGoing: () -> Void = {}
    var onCheck: () -> Void = {}
    var onUncheck: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    private var theme: Theme { model.compact ? .of(scheme) : .dark }
    private var size: NSSize { model.compact ? BreakAlertController.compactSize : BreakAlertController.cardSize }
    private var onABreak: Bool { model.kind == .onBreak }
    private var complete: Bool { onABreak && model.seconds <= 0 }

    private var thing: String? { model.thing.shown }
    private var next: String? { model.thing.current.map { "Next: " + $0 } }

    private var headline: String {
        if onABreak { return complete ? "Break complete" : "On a break" }
        if thing != nil { return "Time to move" }
        return model.posture == .sitting ? "Stretch your legs" : "Rest your legs"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !model.compact {
                MeadowBackground(complete: false)
            }
            ZStack(alignment: .topLeading) {
                Group {
                    if model.compact {
                        compactContent
                    } else if complete {
                        message
                            .padding(.leading, 28).padding(.bottom, 24)
                            .frame(width: size.width, height: size.height, alignment: .leading)
                    } else if onABreak {
                        breakContent
                    } else {
                        reminderContent
                    }
                }
                .id(headline)
                .transition(swap)
            }
            .animation(.default, value: headline)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .foregroundStyle(theme.text)
        .background(theme.background)
        .overlay(alignment: .topTrailing) { closeButton }
        .clipShape(Self.shape)
        .overlay(Self.shape.strokeBorder(theme.border, lineWidth: 1).allowsHitTesting(false))
    }

    // Let outgoing text clear before its replacement becomes legible.
    private var swap: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: reduceMotion ? 0.08 : 0.17)
                        .delay(reduceMotion ? 0.04 : 0.09)),
                    removal: .opacity.animation(.easeIn(duration: reduceMotion ? 0.05 : 0.11)))
    }

    private var breakButton: some View {
        Button(action: onBreak) {
            HStack(spacing: 6) {
                if !model.compact { PostureIcon.away.panelImage }
                Text("5 min break")
            }
        }
    }

    private var postureButton: some View {
        Button(action: onPosture) {
            HStack(spacing: 6) {
                if !model.compact {
                    model.posture.opposite.icon.panelImage
                }
                Text(model.posture.alternative)
            }
        }
        .help("Starts a new 25-minute interval")
        .accessibilityHint("Starts a new 25-minute interval")
    }

    private var keepGoingButton: some View {
        Button("Keep going", action: onKeepGoing)
            .help("Another 25 minutes on the same thing")
            .accessibilityHint("Starts a new 25-minute interval")
    }

    private var message: some View {
        let compact = model.compact
        let prompt = model.posture == .sitting ? "Take a short walk or stand up." : "Take a short break or sit down."
        return VStack(alignment: .leading, spacing: compact ? 5 : (complete ? 7 : 6)) {
            Group {
                if complete {
                    Label(headline, systemImage: "checkmark.circle.fill")
                        .accessibilityAddTraits(.isHeader)
                } else {
                    HStack(spacing: compact ? 5 : 6) {
                        model.posture.icon.panelImage.accessibilityHidden(true)
                        Text(model.posture.title)
                    }
                }
            }
            .font(.system(size: compact ? 13 : 15, weight: .semibold))
            .foregroundStyle(Color(hex: 0xFBF0C9))
            Text(complete ? "Take your time" : headline)
                .font(.system(size: compact ? 24 : 35, weight: .semibold, design: .rounded))
                .tracking(compact ? -0.3 : -0.45)
                .accessibilityAddTraits(complete ? [] : .isHeader)
            if complete {
                Text(next ?? "Your timer starts when you\ntype or move the mouse.")
                    .font(.system(size: compact ? 13 : 16)).lineSpacing(compact ? 2 : 3)
                    .lineLimit(2)
                    .padding(.trailing, 28)
            } else if let thing, !model.pickingSnooze {
                ThingLabel(text: thing, done: model.thing.current == nil, size: compact ? 13 : 15,
                           onCheck: onCheck, onUncheck: onUncheck)
                    .padding(.trailing, compact ? 40 : 90)
            } else {
                Text(model.pickingSnooze ? "Remind me in" : prompt)
                    .font(.system(size: compact ? 13 : 15))
                    .id(model.pickingSnooze)
                    .transition(swap)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: Color(hex: 0x002F37).opacity(0.6), radius: 4, y: 1)
    }

    private var reminderContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            message
                .padding(.leading, 6).padding(.top, 5)
            Spacer()
            if model.canKeepGoing {
                HStack(spacing: 9) {
                    breakButton.buttonStyle(DeskButton(emphasis: .primary)).frame(width: 156)
                    keepGoingButton.buttonStyle(DeskButton()).frame(width: 124)
                    postureButton.buttonStyle(DeskButton()).frame(width: 147)
                    Spacer(minLength: 0)
                }
            } else {
                ReminderActions(open: $model.pickingSnooze, onSnooze: onSnooze) {
                    HStack(spacing: 9) {
                        breakButton.buttonStyle(DeskButton(emphasis: .primary)).frame(width: 156)
                        postureButton.buttonStyle(DeskButton()).frame(width: 147)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(20).padding(.bottom, 1)
        .frame(width: size.width, height: size.height)
        .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.22), value: model.pickingSnooze)
    }

    private var breakCountdown: some View {
        let compact = model.compact
        let diameter: CGFloat = compact ? 50 : 68
        let iconSize: CGFloat = compact ? 24 : 34
        let fraction = Double(model.seconds) / Double(TimerEngine.awayDuration)
        return HStack(spacing: compact ? 14 : 18) {
            CountdownRing(remaining: min(1, max(0, fraction)), lineWidth: compact ? 4 : 5) {
                PostureIcon.away.panelImage.resizable().frame(width: iconSize, height: iconSize)
            }
            .frame(width: diameter, height: diameter)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("Break remaining")
                    .font(.system(size: compact ? 15 : 19, weight: .medium, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Text(TimerEngine.clock(model.seconds))
                    .font(.system(size: compact ? 38 : 52, weight: .medium, design: .rounded))
                    .monospacedDigit().tracking(compact ? 0 : -1.1)
                    .padding(.leading, compact ? 0 : -2)
                    .accessibilityLabel(TimerEngine.spokenTime(model.seconds))
                if let next {
                    Text(next).font(.system(size: compact ? 13 : 15)).lineLimit(1)
                        .padding(.trailing, compact ? 36 : 60)
                }
            }
        }
        .foregroundStyle(.white)
        .shadow(color: Color(hex: 0x002F37).opacity(0.6), radius: 4, y: 1)
    }

    private var breakContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            breakCountdown
                .padding(.top, 15).padding(.leading, 9)
            Spacer()
            HStack(spacing: 9) {
                Button("Back to desk", action: onBack)
                    .buttonStyle(DeskButton(emphasis: .primary)).frame(width: 156)
                if model.canUndoBreak {
                    Button("Undo break", action: onUndo)
                        .buttonStyle(DeskButton()).frame(width: 147)
                        .help("Restore the previous desk countdown")
                }
                Spacer(minLength: 0)
                Button("Hide timer", action: onClose)
                    .buttonStyle(DeskButton()).frame(width: 116)
            }
        }
        .foregroundStyle(.white)
        .padding(20).padding(.bottom, 1)
        .frame(width: size.width, height: size.height)
    }

    private var compactContent: some View {
        VStack(spacing: 0) {
            Group {
                if onABreak && !complete {
                    breakCountdown.padding(.leading, 3)
                } else {
                    message
                }
            }
            .padding(.leading, 18)
            .frame(width: size.width, height: complete ? size.height : size.height - 68, alignment: .leading)
            .background(MeadowStill())
            if !complete {
                compactActions
                    .padding(.horizontal, 12)
                    .frame(height: 68)
            }
        }
        .animation(.easeInOut(duration: reduceMotion ? 0.1 : 0.18), value: model.pickingSnooze)
    }

    private var compactActions: some View {
        HStack(spacing: 6) {
            if onABreak {
                Button("Back to desk", action: onBack)
                    .buttonStyle(CardButton(theme: theme, emphasis: .primary)).frame(width: 112)
                if model.canUndoBreak {
                    Button("Undo break", action: onUndo)
                        .help("Restore the previous desk countdown")
                }
                Spacer(minLength: 0)
                Button("Hide timer", action: onClose).frame(width: 95)
            } else if model.canKeepGoing {
                breakButton.buttonStyle(CardButton(theme: theme, emphasis: .primary)).frame(width: 103)
                keepGoingButton
                postureButton
            } else {
                if model.pickingSnooze {
                    ForEach(TimerEngine.snoozeMinutes, id: \.self) { minutes in
                        Button("\(minutes) min") { onSnooze(minutes) }
                            .accessibilityLabel("Snooze for \(minutes) minutes")
                    }
                } else {
                    breakButton.buttonStyle(CardButton(theme: theme, emphasis: .primary)).frame(width: 103)
                    postureButton
                }
                // Cancel stays under the pointer if the user clicks twice.
                Button(model.pickingSnooze ? "Cancel" : "Snooze") { model.pickingSnooze.toggle() }
                    .buttonStyle(CardButton(theme: theme, emphasis: model.pickingSnooze ? .subtle : .secondary))
                    .frame(width: 84)
                    .padding(.leading, model.pickingSnooze ? 8 : 0)
                    .accessibilityLabel(model.pickingSnooze ? "Cancel snooze" : "Show snooze choices")
            }
        }
        .buttonStyle(CardButton(theme: theme, emphasis: .secondary))
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color(hex: 0x122E2B).opacity(model.compact ? 0.58 : 0.46)))
                .overlay(Circle().strokeBorder(.white.opacity(model.compact ? 0 : 0.28)))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(4)
        .accessibilityLabel(onABreak ? "Hide break timer" : "Dismiss reminder")
        .help(onABreak ? "Hide timer. The break continues in the menu bar." : "Dismiss for this interval. The timer stays overdue.")
        .accessibilityHint(onABreak ? "The break continues in the menu bar." : "No more prompts this interval. The timer stays overdue.")
    }
}

private struct CardButton: ButtonStyle {
    let theme: Theme
    let emphasis: ButtonEmphasis
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = Capsule()
        let loud = emphasis == .primary
        let fill = loud ? theme.action : theme.quietFill
        configuration.label
            .font(.system(size: 13, weight: loud ? .semibold : .medium))
            .lineLimit(1).minimumScaleFactor(0.91)
            .foregroundColor(loud ? theme.actionText : theme.text)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(shape.fill(fill.opacity(emphasis == .subtle ? 0.35 : 1)))
            .overlay(shape.fill((loud ? theme.actionText : theme.text).opacity(hovered ? 0.10 : 0)))
            .overlay(shape.strokeBorder(contrast == .increased ? theme.secondary : .clear))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.84 : 1)
            .animation(.easeOut(duration: 0.14), value: hovered)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}
