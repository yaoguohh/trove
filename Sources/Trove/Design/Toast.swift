import SwiftUI

/// A short notice on a button's capsule pane (`controlPane`): what just happened, and at most one action
/// that answers it, with its shortcut ("Deleted · Undo ⌘Z"). The message is `t2`, the action `t1`, all
/// in `callout`. With an action the whole capsule is the button: one step up the ladder under the
/// pointer, pressed to `Motion.scale`. A toast says what happened and goes when it no longer applies,
/// with no countdown or progress bar (docs/DESIGN.md "轻提示"). The panel shows one in its toolbar; a
/// notice after the panel has closed is the same view in a window of its own.
struct Toast: View {
    struct Action {
        let title: Text
        /// The shortcut that does the same, as key-cap symbols ("⌘Z").
        let keys: String
        let perform: () -> Void
    }

    let message: Text
    var action: Action?
    @State private var hovering = false

    var body: some View {
        if let action {
            Button(action: action.perform) { face }
                .buttonStyle(.pressable)
                .onHover { hovering = $0 }
                .animation(Theme.Motion.ease, value: hovering)
                // Read as "Deleted, Undo": the dot and the keys are for the eye.
                .accessibilityLabel(message + Text(verbatim: ", ") + action.title)
        } else {
            face
                .accessibilityElement(children: .combine)
        }
    }

    private var face: some View {
        HStack(spacing: Self.spacing) {
            message
                .foregroundStyle(Theme.Text.t2)
            if let action {
                Text(verbatim: "·")
                    .foregroundStyle(Theme.Text.t2)
                action.title
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.Text.t1)
                Text(verbatim: action.keys)
                    .foregroundStyle(Theme.Text.t2)
            }
        }
        .font(.system(size: Theme.FontSize.callout))
        .lineLimit(1)
        .fixedSize()
        .controlPane(.capsule, lifted: hovering)
    }

    /// Between the message, the dot, the action and its keys.
    static let spacing: CGFloat = 4
}
