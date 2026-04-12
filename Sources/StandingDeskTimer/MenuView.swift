import SwiftUI
import AppKit

struct MenuView: View {
    @ObservedObject var engine: TimerEngine

    var body: some View {
        VStack(spacing: 0) {
            // State indicator with color dot
            HStack(spacing: 6) {
                Circle()
                    .fill(stateColor)
                    .frame(width: 6, height: 6)
                Text(stateTitle.uppercased())
                    .font(.system(size: 11, weight: .medium, design: .default))
                    .tracking(2)
                    .foregroundColor(stateColor)
            }
            .padding(.top, 20)
            .padding(.bottom, 8)

            // Circular progress ring + countdown
            ZStack {
                // Track
                Circle()
                    .stroke(stateColor.opacity(0.12), lineWidth: 3)
                    .frame(width: 120, height: 120)

                // Progress
                Circle()
                    .trim(from: 0, to: progressFraction)
                    .stroke(
                        stateColor,
                        style: StrokeStyle(lineWidth: 3, lineCap: .round)
                    )
                    .frame(width: 120, height: 120)
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: progressFraction)

                // Time
                Text(engine.formattedTime)
                    .font(.system(size: 32, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.primary)
            }
            .padding(.vertical, 16)

            // Time adjust (±1 / ±5 minutes on the current cycle)
            HStack(spacing: 8) {
                adjustButton(label: "−5", seconds: -300, disabled: engine.currentSeconds <= 1)
                adjustButton(label: "−1", seconds: -60,  disabled: engine.currentSeconds <= 1)
                adjustButton(label: "+1", seconds: 60,   disabled: false)
                adjustButton(label: "+5", seconds: 300,  disabled: false)
            }
            .padding(.bottom, 12)

            // Controls
            HStack(spacing: 12) {
                Button(action: { engine.resetCurrent() }) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 40, height: 32)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)

                Button(action: { engine.toggleRunning() }) {
                    Image(systemName: engine.isRunning ? "pause" : "play")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 40, height: 32)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)

                Button(action: { engine.switchNow() }) {
                    Image(systemName: "forward.end")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 40, height: 32)
                        .contentShape(Rectangle())
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 20)

            // Divider
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
                .padding(.horizontal, 20)

            // Quit
            Button(action: { NSApplication.shared.terminate(nil) }) {
                Text("Quit")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 12)
        }
        .frame(width: 200)
    }

    @ViewBuilder
    private func adjustButton(label: String, seconds: Int, disabled: Bool) -> some View {
        Button(action: { engine.adjustCurrentCycle(bySeconds: seconds) }) {
            Text(label)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .monospacedDigit()
                .frame(width: 36, height: 28)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.primary.opacity(disabled ? 0.03 : 0.06))
                )
                .foregroundColor(disabled ? .secondary : .primary)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    // MARK: - Helpers

    private var stateTitle: String {
        switch engine.state {
        case .sitting: return "Sitting"
        case .standing: return "Standing"
        case .paused: return "Paused"
        }
    }

    private var stateColor: Color {
        switch engine.state {
        case .sitting: return .blue
        case .standing: return .orange
        case .paused: return .secondary
        }
    }

    private var totalDuration: Double {
        switch engine.state {
        case .sitting, .paused: return Double(TimerEngine.sittingDuration)
        case .standing: return Double(TimerEngine.standingDuration)
        }
    }

    private var progressFraction: Double {
        let elapsed = totalDuration - Double(engine.currentSeconds)
        return max(0, min(1, elapsed / totalDuration))
    }
}
