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
/// while recording (Escape cancels, an invalid combo beeps).
struct ShortcutRecorder: View {
    @ObservedObject var settings: AppSettings

    @State private var isRecording = false
    @State private var liveModifiers: NSEvent.ModifierFlags = []
    @State private var monitor: Any?

    /// The cancel / reset button's square.
    private static let trailingSlot: CGFloat = 18

    var body: some View {
        HStack(spacing: 6) {
            // The shortcut shown as a compact pill of key caps; click to (re)record. While recording it
            // shows the live-held modifiers, or "Recording" until the first modifier goes down.
            Button {
                isRecording ? stopRecording() : startRecording()
            } label: {
                HStack(spacing: 3) {
                    if isRecording {
                        if liveModifierSymbols.isEmpty {
                            Text("Recording", bundle: .module)
                                .font(.system(size: Theme.FontSize.subheadline, weight: .medium))
                                .foregroundStyle(Theme.accent)
                        } else {
                            ForEach(Array(liveModifierSymbols.enumerated()), id: \.offset) { _, symbol in
                                KeyCapView(symbol: symbol)
                            }
                        }
                    } else {
                        ForEach(Array(settings.shortcut.symbols.enumerated()), id: \.offset) { _, symbol in
                            KeyCapView(symbol: symbol)
                        }
                    }
                }
                // Fixed min size so the pill doesn't jump between the idle chips and the recording
                // prompt; a clean accent border (no filled blob) marks the active state.
                .frame(minWidth: 58, minHeight: 25)
                .padding(.horizontal, 5)
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
                        .strokeBorder(isRecording ? Theme.accent : Theme.Line.l3,
                                      lineWidth: isRecording ? 1.5 : 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
            }
            .buttonStyle(.pressable)

            // One trailing affordance: cancel while recording, otherwise reset, offered only when the
            // shortcut isn't the default already. An empty slot of the same size stands in for it, so
            // the recorder doesn't shift when it comes and goes.
            if isRecording || settings.shortcut != .defaultShowPanel {
                Button {
                    isRecording ? stopRecording() : (settings.shortcut = .defaultShowPanel)
                } label: {
                    // The glyph sits on the frame's trailing edge, so its visible edge lines up with the
                    // other controls at the end of a row; the frame keeps the click target.
                    Image(systemName: isRecording ? "xmark.circle.fill" : "arrow.counterclockwise")
                        .font(.system(size: isRecording ? Theme.FontSize.callout : Theme.FontSize.subheadline, weight: .medium))
                        .foregroundStyle(Theme.Text.t3)
                        .frame(width: Self.trailingSlot, height: Self.trailingSlot, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .help(isRecording ? String(localized: "Cancel", bundle: .module) : String(localized: "Reset to default", bundle: .module))
            } else {
                Color.clear.frame(width: Self.trailingSlot, height: Self.trailingSlot)
            }
        }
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
                stopRecording()
                return nil
            }
            // Needs at least one modifier — reject with the standard system beep.
            NSSound.beep()
            return nil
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
