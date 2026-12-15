import SwiftUI
import AppKit

struct MenuView: View {
    @ObservedObject var engine: TimerEngine

    @State private var isEditingTime: Bool = false
    @State private var editBuffer: String = ""
    @State private var pulseOpacity: Double = 1.0
    @FocusState private var timeFieldFocused: Bool

    private static let sittingColor = Color(red: 0.40, green: 0.55, blue: 1.0)
    private static let standingColor = Color(red: 1.0, green: 0.60, blue: 0.20)

    var body: some View {
        ZStack {
            if isEditingTime {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { cancelEdit() }
            }
        VStack(spacing: 0) {
            // Top row: state indicator (centered) + quit button (top-right)
            ZStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(stateColor)
                        .frame(width: 6, height: 6)
                    Text(stateTitle.uppercased())
                        .font(.system(size: 11, weight: .medium, design: .default))
                        .tracking(2)
                        .foregroundColor(stateColor)
                }
                .animation(.easeInOut(duration: 0.4), value: engine.state)

                HStack {
                    Spacer()
                    Button(action: { NSApplication.shared.terminate(nil) }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Quit")
                }
            }
            .padding(.top, 14)
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            // The goal first: today's clean sits, then the sit in progress.
            VStack(alignment: .leading, spacing: 8) {
                StanzaScore(sits: engine.todaySits)
                StanzaStrip(sits: engine.todaySits, current: engine.sittingStreakSeconds)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.bottom, 14)

            // Compact timer: the menu bar already shows it, so it stays small.
            VStack(spacing: 2) {
                if isEditingTime {
                    TextField("", text: $editBuffer)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 30, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.primary)
                        .frame(width: 110)
                        .focused($timeFieldFocused)
                        .onSubmit { commitEdit() }
                        .onExitCommand { cancelEdit() }
                        .onChange(of: timeFieldFocused, perform: { focused in
                            if !focused && isEditingTime { cancelEdit() }
                        })
                } else {
                    Text(timeText)
                        .font(.system(size: 30, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(engine.isOvertime && engine.state == .sitting ? .orange : .primary)
                        .lineLimit(1)
                        .opacity(engine.state == .paused ? pulseOpacity : 1.0)
                        .contentShape(Rectangle())
                        .onTapGesture { beginEdit() }
                        .help("Click to type a new time")
                }
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)

            // Controls: one labelled main action, two small helpers.
            HStack(spacing: 8) {
                Button(action: { engine.resetCurrent() }) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 34, height: 32)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .help("Restart this phase's time")

                Button(action: { engine.toggleRunning() }) {
                    Image(systemName: engine.isRunning ? "pause" : "play")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 34, height: 32)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .help(engine.isRunning ? "Pause" : "Resume")

                Button(action: { engine.switchNow() }) {
                    HStack(spacing: 5) {
                        Image(systemName: switchTargetIcon)
                            .font(.system(size: 12, weight: .semibold))
                        Text(switchTargetLabel)
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .contentShape(Rectangle())
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(engine.activeMode == .standing ? Self.sittingColor : Self.standingColor)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)

            // Divider
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
                .padding(.horizontal, 20)

            // Today's totals with SF Symbol icons
            HStack(spacing: 6) {
                Image(systemName: "figure.walk")
                    .font(.system(size: 10))
                Text(formatMinutes(engine.todayStandingSeconds))
                    .font(.system(size: 10, weight: .regular))
                    .monospacedDigit()
                Text("·")
                    .font(.system(size: 10))
                    .padding(.horizontal, 2)
                Image(systemName: "figure.seated.side")
                    .font(.system(size: 10))
                Text(formatMinutes(engine.todaySittingSeconds))
                    .font(.system(size: 10, weight: .regular))
                    .monospacedDigit()

                Button(action: { engine.resetTodayTotals() }) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Reset today's totals")
                .padding(.leading, 4)
            }
            .foregroundColor(.secondary)
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
        .frame(width: 240)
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

    private func formatMinutes(_ seconds: Int) -> String {
        let minutes = seconds / 60
        if minutes < 60 {
            return "\(minutes)m"
        }
        let h = minutes / 60
        let m = minutes % 60
        return m == 0 ? "\(h)h" : "\(h)h\(m)m"
    }

    // MARK: - Helpers

    /// MM:SS, H:MM:SS from one hour on, "+" in overtime.
    private var timeText: String {
        let total = abs(engine.currentSeconds)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        let t = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        return engine.currentSeconds < 0 ? "+" + t : t
    }

    /// What the time means, and what keeps this sit clean.
    private var caption: String {
        if engine.state == .paused { return "Paused" }
        if engine.state == .standing {
            if engine.breakCredited {
                return engine.isOvertime ? "Break counted. Back when you like." : "Break counted. Keep moving."
            }
            let left = max(0, TimerEngine.minMoveSeconds - engine.moveAwaySeconds)
            return "Step away: \(Self.clock(left)) more away from the keyboard counts the break."
        }
        let streak = engine.sittingStreakSeconds
        if !engine.isOvertime {
            // A break that did not count carries the sit over into this phase.
            let phaseSat = TimerEngine.sittingDuration - engine.currentSeconds
            return streak > phaseSat + 60
                ? "until your move break (sitting \(streak / 60) min straight)"
                : "until your move break"
        }
        if streak <= TimerEngine.cleanSitLimit {
            let left = (TimerEngine.cleanSitLimit - streak) / 60 + 1
            return "Get up within \(left) min to keep this sit clean."
        }
        return "This sit is past 30 min. Get up now."
    }

    private static func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private var stateTitle: String {
        switch engine.state {
        case .sitting: return "Sitting"
        case .standing: return "Moving"
        case .paused: return "Paused"
        }
    }

    // The main button names where it takes you.
    private var switchTargetIcon: String {
        engine.activeMode == .standing ? "figure.seated.side" : "figure.walk"
    }

    private var switchTargetLabel: String {
        engine.activeMode == .standing ? "Back to desk" : "Move now"
    }

    private var stateColor: Color {
        switch engine.state {
        case .sitting: return Self.sittingColor
        case .standing: return Self.standingColor
        case .paused: return .secondary
        }
    }
}
