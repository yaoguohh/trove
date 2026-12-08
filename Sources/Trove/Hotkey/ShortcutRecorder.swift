import AppKit
import SwiftUI

/// Records a global shortcut, written as the system's menus write one ("⇧⌘V"), with the live-held
/// modifiers while recording (Escape cancels). A combo it can't take beeps and shakes the pill; a
/// recorded one lands in place.
struct ShortcutRecorder: View {
    @ObservedObject var settings: AppSettings

    @State private var isRecording = false
    @Hovering private var hovering
    @State private var liveModifiers: NSEvent.ModifierFlags = []
    @State private var monitor: Any?
    /// Counts the combos turned down; each one is a shake (`RecorderShake`).
    @State private var refusals = 0
    /// The ember line dimmed down the ladder for a moment, with a refusal.
    @State private var refused = false
    /// The shortcut just recorded, still above its place.
    @State private var landing = false

    /// The cancel / reset button's square, left of the pill.
    private static let slot: CGFloat = 18
    /// The pill's room around its text, for its outline.
    private static let pillPadding: CGFloat = 5

    var body: some View {
        HStack(spacing: 6) {
            // One affordance left of the pill: cancel while recording, otherwise reset, offered only when
            // the shortcut isn't the default already. An empty slot of the same size stands in for it, so
            // the row's title keeps its room when it comes and goes. It is on the left so the shortcut
            // never moves: it stays on the row's content edge, in line with the switches.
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

            // The shortcut in gray, as a menu writes one (docs/adr/menu-bar-and-settings.md); click to (re)record. While recording
            // it shows the live-held modifiers, or "Recording" until the first modifier goes down.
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
                            ShortcutText(symbols: liveModifierSymbols, lifted: true)
                        }
                    } else {
                        ShortcutText(symbols: settings.shortcut.symbols, lifted: hovering)
                        // Recorded: from `Motion.scale` and a nudge above, as `popIn`; not on reduced motion.
                        .scaleEffect(landing && !Theme.Motion.reduce ? Theme.Motion.scale : 1)
                        .offset(y: landing && !Theme.Motion.reduce ? -Theme.Motion.Nudge.small : 0)
                    }
                }
                // As wide as what it shows, so the reset glyph stays next to the shortcut; it grows
                // leftward for the recording prompt, the text kept to its trailing edge. At rest only the
                // text shows; the pill's outline comes up the line ladder under the pointer (`l3`) and
                // turns ember while recording, the one "now" in the menu.
                .frame(minHeight: 25, alignment: .trailing)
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
        // The recorder ends where its text does (docs/adr/visual.md): the pill's padding and outline hang past
        // that edge, so the shortcut sits on a row's content edge like a switch.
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

/// The shortcut as the system's menus write it, e.g. "⇧⌘V": the row's type, `t2` at rest so it stays
/// back with the row's other gray parts, `t1` under the pointer and while recording (docs/DESIGN.md "悬停").
private struct ShortcutText: View {
    let symbols: [String]
    let lifted: Bool

    var body: some View {
        Text(verbatim: symbols.joined())
            .font(.system(size: Theme.FontSize.body))
            .foregroundStyle(lifted ? Theme.Text.t1 : Theme.Text.t2)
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

/// The recorder's cancel / reset glyph: `t2`, as the row's other gray parts, stepping up to `t1` under
/// the pointer (docs/DESIGN.md "悬停").
private struct RecorderGlyphButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RecorderGlyphFace(configuration: configuration)
    }
}

private struct RecorderGlyphFace: View {
    let configuration: ButtonStyleConfiguration
    @Hovering private var hovering

    var body: some View {
        configuration.label
            .foregroundStyle(hovering ? Theme.Text.t1 : Theme.Text.t2)
            .scaleEffect(configuration.isPressed ? Theme.Motion.scale : 1)
            .animation(Theme.Motion.press, value: configuration.isPressed)
            .onHover { hovering = $0 }
            .animation(Theme.Motion.ease, value: hovering)
    }
}
