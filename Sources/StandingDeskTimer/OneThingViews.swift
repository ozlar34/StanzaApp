import SwiftUI

/// The thing with its check circle. A check shows briefly before the thing is replaced.
struct ThingLabel: View {
    let text: String
    let done: Bool
    let theme: Theme
    let onCheck: () -> Void
    let onUncheck: () -> Void
    var onEdit: (() -> Void)?
    @State private var checking = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var checked: Bool { done || checking }

    var body: some View {
        HStack(spacing: 9) {
            Button(action: toggle) {
                ZStack {
                    if checked {
                        Circle().fill(theme.accent)
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                            .foregroundStyle(theme.ground)
                    } else {
                        Circle().strokeBorder(theme.ring, lineWidth: 1.5)
                    }
                }
                .frame(width: 18, height: 18)
                .padding(4).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-4)
            .accessibilityLabel(checked ? "Mark as not done" : "Mark as done")
            .accessibilityValue(text)
            .help(checked ? "Not done yet" : "Done")
            Group {
                if let onEdit, !checked {
                    Button(action: onEdit) { title }
                        .buttonStyle(.plain).help(text + "\nClick to change")
                } else {
                    title.help(text)
                }
            }
        }
        .animation(.easeOut(duration: reduceMotion ? 0 : 0.15), value: checked)
        // The same view can go on to show another thing.
        .onChange(of: text) { _ in checking = false }
        .onChange(of: done) { _ in checking = false }
    }

    private var title: some View {
        Text(text)
            .font(.system(size: 13.5))
            .foregroundStyle(checked ? theme.muted : theme.ink)
            .strikethrough(checked)
            .multilineTextAlignment(.leading)
            .lineLimit(2).truncationMode(.tail)
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
    }

    private func toggle() {
        if done { return onUncheck() }
        guard !checking else { return }
        checking = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            // A second look: the circle can be gone, but the check still counts.
            onCheck()
        }
    }
}

/// The text field of the panel, shared by asking and changing.
struct ThingField: View {
    let placeholder: String
    @Binding var text: String
    let theme: Theme
    let onSubmit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundColor(theme.muted))
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .foregroundStyle(theme.ink)
            .focused($focused)
            .onSubmit(onSubmit)
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.quiet))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(focused ? theme.main : theme.line).allowsHitTesting(false))
            .accessibilityLabel(placeholder)
            .onAppear { DispatchQueue.main.async { focused = true } }
    }
}
