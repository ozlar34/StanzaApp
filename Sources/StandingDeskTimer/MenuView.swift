import SwiftUI
import AppKit

/// The menu bar panel. Top to bottom: state, timer, one caption, two buttons,
/// then today's clean sits. Three words (sit, move, clean), two colours
/// (indigo = sit and clean, amber = move).
struct MenuView: View {
    @ObservedObject var engine: TimerEngine

    @State private var isEditingTime: Bool = false
    @State private var editBuffer: String = ""
    @State private var pulseOpacity: Double = 1.0
    @FocusState private var timeFieldFocused: Bool

    static let sitColor = Color(red: 0.40, green: 0.55, blue: 1.0)
    static let moveColor = Color(red: 1.0, green: 0.60, blue: 0.20)
    /// Amber and indigo, lightened for text on the dark panel.
    static let moveInk = Color(red: 1.0, green: 0.68, blue: 0.36)
    static let sitInk = Color(red: 0.56, green: 0.66, blue: 1.0)
    private static let moveButtonInk = Color(red: 0.12, green: 0.06, blue: 0.01)

    var body: some View {
        ZStack {
            if isEditingTime {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { cancelEdit() }
            }
        VStack(spacing: 0) {
            header
            timer
                .padding(.top, 16)
            caption
                .padding(.top, 4)
            controls
                .padding(.top, 24)
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)
                .padding(.vertical, 16)
            VStack(alignment: .leading, spacing: 8) {
                StanzaScore(sits: engine.todaySits, size: 18)
                StanzaStrip(sits: engine.todaySits, current: engine.sittingStreakSeconds)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .frame(width: 240)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear {
            if engine.state == .paused {
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    pulseOpacity = 0.6
                }
            }
        }
        .onChange(of: engine.state, perform: { newState in
            if newState == .paused {
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    pulseOpacity = 0.6
                }
            } else {
                withAnimation(.easeInOut(duration: 0.3)) {
                    pulseOpacity = 1.0
                }
            }
        })
        .onChange(of: engine.isEditingCustomTime, perform: { newValue in
            if newValue == false && isEditingTime { cancelEdit() }
        })
        } // end ZStack
    }

    // MARK: - Parts

    /// State on the left, the ⋯ menu (restart, reset today, quit) on the right.
    private var header: some View {
        HStack {
            HStack(spacing: 8) {
                Circle()
                    .fill(stateDot)
                    .frame(width: 8, height: 8)
                Text(stateTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(stateInk)
            }
            .animation(.easeInOut(duration: 0.4), value: stateTitle)
            Spacer()
            Menu {
                Button("Restart this timer") { engine.resetCurrent() }
                Button("Reset today…") { confirmResetToday() }
                Divider()
                Button("Quit Stanza") { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Restart, reset today, quit")
        }
        .frame(height: 24)
    }

    @ViewBuilder private var timer: some View {
        if isEditingTime {
            TextField("", text: $editBuffer)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: 36, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.primary)
                .frame(width: 130)
                .focused($timeFieldFocused)
                .onSubmit { commitEdit() }
                .onExitCommand { cancelEdit() }
                .onChange(of: timeFieldFocused, perform: { focused in
                    if !focused && isEditingTime { cancelEdit() }
                })
        } else {
            Text(timeText)
                .font(.system(size: 36, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundColor(timeInk)
                .lineLimit(1)
                .opacity(engine.state == .paused ? pulseOpacity : 1.0)
                .contentShape(Rectangle())
                .onTapGesture { beginEdit() }
                .help("Click to type a new time")
        }
    }

    @ViewBuilder private var caption: some View {
        Group {
            if engine.state == .standing && engine.breakCredited {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Self.sitInk)
                    Text("Break counted")
                }
            } else {
                Text(captionText)
            }
        }
        .font(.system(size: 12))
        .foregroundColor(.secondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Paused: one Resume button. Otherwise Pause plus the main button, which
    /// names where it takes you.
    @ViewBuilder private var controls: some View {
        if engine.state == .paused {
            mainButton(icon: "play.fill", title: "Resume", fill: Self.sitColor, ink: .white) {
                engine.toggleRunning()
            }
        } else {
            HStack(spacing: 8) {
                Button(action: { engine.toggleRunning() }) {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 40, height: 36)
                        .contentShape(Rectangle())
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Pause")

                if engine.activeMode == .standing {
                    mainButton(icon: nil, title: "Back to desk", fill: Self.sitColor, ink: .white) {
                        engine.switchNow()
                    }
                } else {
                    mainButton(icon: nil, title: "Move now", fill: Self.moveColor, ink: Self.moveButtonInk,
                               glow: engine.isOvertime) {
                        engine.switchNow()
                    }
                }
            }
        }
    }

    private func mainButton(icon: String?, title: String, fill: Color, ink: Color,
                            glow: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                }
                Text(title).font(.system(size: 14, weight: .semibold))
            }
            .foregroundColor(ink)
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill))
            .shadow(color: fill.opacity(glow ? 0.55 : 0), radius: 8)
        }
        .buttonStyle(.plain)
    }

    /// Reset wipes today's sits, so it asks first.
    private func confirmResetToday() {
        let alert = NSAlert()
        alert.messageText = "Reset today?"
        alert.informativeText = "This clears today's sits and clean score. It cannot be undone."
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        // Return and Esc both cancel; only a click on Reset wipes the day.
        alert.buttons[0].hasDestructiveAction = true
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            engine.resetTodayTotals()
        }
    }

    // MARK: - Inline edit helpers

    private func beginEdit() {
        // Drop the overtime "+" so the field holds a plain MM:SS to edit.
        editBuffer = engine.formattedTime.replacingOccurrences(of: "+", with: "")
        isEditingTime = true
        engine.isEditingCustomTime = true
        // Defer focus to next runloop tick so the TextField exists.
        DispatchQueue.main.async { timeFieldFocused = true }
    }

    private func cancelEdit() {
        isEditingTime = false
        timeFieldFocused = false
        engine.isEditingCustomTime = false
    }

    private func commitEdit() {
        defer { cancelEdit() }
        guard let total = parseTimeInput(editBuffer), total >= 1 else { return }
        engine.setCurrentCycleSeconds(total)
    }

    // Accepts: "4" → 4:00, "15" → 15:00, "430" → 4:30, "1230" → 12:30, "4:30" → 4:30.
    // Also tolerates "4.30" and stray whitespace.
    private func parseTimeInput(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }

        let mm: Int
        let ss: Int
        if let sep = trimmed.firstIndex(where: { $0 == ":" || $0 == "." }) {
            let lhs = trimmed[..<sep]
            let rhs = trimmed[trimmed.index(after: sep)...]
            guard let m = Int(lhs), let s = Int(rhs) else { return nil }
            mm = m; ss = s
        } else {
            guard trimmed.allSatisfy(\.isNumber) else { return nil }
            switch trimmed.count {
            case 1, 2:
                // "4" → 4 min; "15" → 15 min
                guard let m = Int(trimmed) else { return nil }
                mm = m; ss = 0
            case 3:
                // "430" → 4:30
                guard let m = Int(trimmed.prefix(1)), let s = Int(trimmed.suffix(2)) else { return nil }
                mm = m; ss = s
            case 4:
                // "1230" → 12:30
                guard let m = Int(trimmed.prefix(2)), let s = Int(trimmed.suffix(2)) else { return nil }
                mm = m; ss = s
            default:
                return nil
            }
        }

        guard mm >= 0, mm <= 99, ss >= 0, ss <= 59 else { return nil }
        return mm * 60 + ss
    }

    // MARK: - Helpers

    /// MM:SS, H:MM:SS from one hour on, "+" in overtime.
    private var timeText: String {
        let total = abs(engine.currentSeconds)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        let t = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        return engine.currentSeconds < 0 ? "+" + t : t
    }

    /// Sitting past the alert: "time to move" is amber everywhere.
    private var sittingOvertime: Bool { engine.state == .sitting && engine.isOvertime }

    /// One short line: what the time means, or what keeps this sit clean.
    private var captionText: String {
        if engine.state == .paused { return "Paused" }
        if engine.state == .standing {
            let left = max(0, TimerEngine.minMoveSeconds - engine.moveAwaySeconds)
            return "Step away · counts in \(Self.clock(left))"
        }
        let streak = engine.sittingStreakSeconds
        if !engine.isOvertime {
            // A break that did not count carries the sit over into this phase.
            let phaseSat = TimerEngine.sittingDuration - engine.currentSeconds
            return streak > phaseSat + 60 ? "until you move · \(streak / 60) min sat" : "until you move"
        }
        if streak <= TimerEngine.cleanSitLimit {
            let left = (TimerEngine.cleanSitLimit - streak) / 60 + 1
            return "Move within \(left) min to stay clean"
        }
        return "Long sit. Move now."
    }

    private static func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private var stateTitle: String {
        switch engine.state {
        case .sitting: return engine.isOvertime ? "Time to move" : "Sitting"
        case .standing: return "Moving"
        case .paused: return "Paused"
        }
    }

    private var stateDot: Color {
        switch engine.state {
        case .sitting: return engine.isOvertime ? Self.moveColor : Self.sitColor
        case .standing: return Self.moveColor
        case .paused: return .secondary
        }
    }

    private var stateInk: Color {
        switch engine.state {
        case .sitting: return engine.isOvertime ? Self.moveInk : Self.sitInk
        case .standing: return Self.moveInk
        case .paused: return .secondary
        }
    }

    private var timeInk: Color {
        if engine.state == .paused { return .secondary }
        return sittingOvertime ? Self.moveInk : .primary
    }
}
