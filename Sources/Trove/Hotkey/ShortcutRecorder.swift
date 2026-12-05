import AppKit
import SwiftUI

/// A compact rounded key-cap badge, e.g. ⇧ ⌘ V — sized to sit inline on a menu row.
struct KeyCapView: View {
    let symbol: String

    var body: some View {
        Text(symbol)
            .font(.system(size: Theme.FontSize.subheadline, weight: .medium, design: .rounded))
            .frame(minWidth: 15, minHeight: 19)
            .padding(.horizontal, 3)
            .foregroundStyle(Theme.Text.t1)
            .background(Theme.Line.l1, in: RoundedRectangle(cornerRadius: Theme.Radius.keycap, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.keycap, style: .continuous)
                    .strokeBorder(Theme.Line.l2, lineWidth: 1)
            }
    }
}

/// Records a global shortcut, showing key-cap badges and the live-held modifiers
/// while recording (Escape cancels). A combo it can't take beeps and shakes the pill; a recorded one
/// lands in place.
struct ShortcutRecorder: View {
    @ObservedObject var settings: AppSettings

    @State private var isRecording = false
    @State private var hovering = false
    @State private var liveModifiers: NSEvent.ModifierFlags = []
    @State private var monitor: Any?
    /// Counts the combos turned down; each one is a shake (`RecorderShake`).
    @State private var refusals = 0
    /// The ember line dimmed down the ladder for a moment, with a refusal.
    @State private var refused = false
    /// The new key caps just recorded, still above their place.
    @State private var landing = false

    /// The cancel / reset button's square, left of the pill.
    private static let slot: CGFloat = 18
    /// The pill's room around its key caps, for its outline.
    private static let pillPadding: CGFloat = 5

    var body: some View {
        HStack(spacing: 6) {
            // One affordance left of the pill: cancel while recording, otherwise reset, offered only when
            // the shortcut isn't the default already. An empty slot of the same size stands in for it, so
            // the row's title keeps its room when it comes and goes. It is on the left so the key caps
            // never move: they stay on the row's content edge, in line with the switches.
            if isRecording || settings.shortcut != .defaultShowPanel {
                Button {
                    isRecording ? stopRecording() : (settings.shortcut = .defaultShowPanel)
                } label: {
                    // The glyph sits on the frame's trailing edge, next to the pill; the frame keeps the
                    // click target.
                    Image(systemName: isRecording ? "xmark.circle.fill" : "arrow.counterclockwise")
                        .font(.system(size: isRecording ? Theme.FontSize.callout : Theme.FontSize.subheadline, weight: .medium))
                        .frame(width: Self.slot, height: Self.slot, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RecorderGlyphButtonStyle())
                .help(isRecording ? String(localized: "Cancel", bundle: .module) : String(localized: "Reset to default", bundle: .module))
            } else {
                Color.clear.frame(width: Self.slot, height: Self.slot)
            }

            // The shortcut shown as a compact pill of key caps; click to (re)record. While recording it
            // shows the live-held modifiers, or "Recording" until the first modifier goes down.
            Button {
                isRecording ? stopRecording() : startRecording()
            } label: {
                HStack(spacing: 3) {
                    if isRecording {
                        if liveModifierSymbols.isEmpty {
                            let recording = String(localized: "Recording", bundle: .module)
                            let font = NSFont.systemFont(ofSize: Theme.FontSize.subheadline, weight: .medium)
                            Text(verbatim: recording)
                                .font(Font(font))
                                .foregroundStyle(Theme.accent)
                                .inkCentered(recording, font: font)
                        } else {
                            ForEach(Array(liveModifierSymbols.enumerated()), id: \.offset) { _, symbol in
                                KeyCapView(symbol: symbol)
                            }
                        }
                    } else {
                        HStack(spacing: 3) {
                            ForEach(Array(settings.shortcut.symbols.enumerated()), id: \.offset) { _, symbol in
                                KeyCapView(symbol: symbol)
                            }
                        }
                        // Recorded: from `Motion.scale` and a nudge above, as `popIn`; not on reduced motion.
                        .scaleEffect(landing && !Theme.Motion.reduce ? Theme.Motion.scale : 1)
                        .offset(y: landing && !Theme.Motion.reduce ? -Theme.Motion.Nudge.small : 0)
                    }
                }
                // Fixed min size so the pill doesn't jump between the idle chips and the recording
                // prompt; the key caps keep to its trailing edge. At rest only the key caps show; the
                // pill's outline comes up the line ladder under the pointer (`l3`) and turns ember while
                // recording, the one "now" in the menu.
                .frame(minWidth: 58, minHeight: 25, alignment: .trailing)
                .padding(.horizontal, Self.pillPadding)
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
                        .strokeBorder(isRecording ? (refused ? Theme.Line.l3 : Theme.accent) : hovering ? Theme.Line.l3 : Color.clear,
                                      lineWidth: isRecording ? 1.5 : 1)
                }
                .modifier(RecorderShake(refusals: CGFloat(refusals)))
                .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
            }
            .buttonStyle(.pressable)
            .onHover { hovering = $0 }
            .animation(Theme.Motion.ease, value: hovering)
        }
        // The recorder ends where its key caps do (ADR 0017): the pill's padding and outline hang past
        // that edge, so the caps sit on a row's content edge like a switch.
        .padding(.trailing, -Self.pillPadding)
        .onDisappear {
            stopRecording()
        }
    }

    private var liveModifierSymbols: [String] {
        ModifierKey.symbols(flags: liveModifiers)
    }

    private func startRecording() {
        guard monitor == nil else { return }
        isRecording = true
        liveModifiers = []
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            if event.type == .flagsChanged {
                liveModifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                return nil
            }
            if event.keyCode == KeyCode.escape {
                stopRecording()
                return nil
            }
            if let shortcut = HotKeyShortcut(event: event) {
                settings.shortcut = shortcut
                landing = true
                stopRecording()
                DispatchQueue.main.async {
                    withAnimation(Theme.Motion.out(Theme.Motion.Duration.appear)) { landing = false }
                }
                return nil
            }
            // Needs at least one modifier: the standard system beep, and the pill shakes its head.
            NSSound.beep()
            refuse()
            return nil
        }
    }

    /// The shake (`slow`, `out`; none under reduced motion) and the ember line dimming to `l3` and back
    /// over `linger`. The line stays on the ladder: `warn` is only for icons (docs/DESIGN.md "语义色").
    private func refuse() {
        withAnimation(Theme.Motion.out(Theme.Motion.Duration.slow)) { refusals += 1 }
        withAnimation(Theme.Motion.ease) { refused = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + Theme.Motion.Duration.fade) {
            withAnimation(Theme.Motion.ease(Theme.Motion.Duration.linger)) { refused = false }
        }
    }

    private func stopRecording() {
        isRecording = false
        liveModifiers = []
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

/// The recorder's pill shaking its head (`Theme.Motion.Shake`): each refusal moves `refusals` up by one,
/// and the fraction on the way there is how far into that shake it is, so at rest it is still.
struct RecorderShake: GeometryEffect {
    var refusals: CGFloat

    var animatableData: CGFloat {
        get { refusals }
        set { refusals = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let progress = refusals - refusals.rounded(.down)
        let swing = sin(progress * .pi * 2 * Theme.Motion.Shake.swings) * (1 - progress)
        return ProjectionTransform(CGAffineTransform(translationX: Theme.Motion.Shake.distance * swing, y: 0))
    }
}

/// The recorder's cancel / reset glyph: `t2`, which keeps 3:1 on the status menu's group card where
/// `t3` doesn't, stepping up to `t1` under the pointer (docs/DESIGN.md "悬停").
private struct RecorderGlyphButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RecorderGlyphFace(configuration: configuration)
    }
}

private struct RecorderGlyphFace: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false

    var body: some View {
        configuration.label
            .foregroundStyle(hovering ? Theme.Text.t1 : Theme.Text.t2)
            .scaleEffect(configuration.isPressed ? Theme.Motion.scale : 1)
            .animation(Theme.Motion.press, value: configuration.isPressed)
            .onHover { hovering = $0 }
            .animation(Theme.Motion.ease, value: hovering)
    }
}
