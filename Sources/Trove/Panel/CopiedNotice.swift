import AppKit
import SwiftUI

/// What the panel says after it has closed on a copy (docs/DESIGN.md "轻提示",
/// docs/adr/0030-copied-notice.md). A paste says nothing: the clip showing up in the app is the answer.
enum CopiedNotice: Equatable {
    /// ⌘C or the card menu's Copy: on the clipboard, as asked.
    case copied
    /// Return could only copy, with no Accessibility or no app to paste into: how to paste it now.
    case copiedPressToPaste

    /// After a paste went `strategy`: a notice only when it could only copy, and none when the welcome
    /// window came up for it, since that already says the clip is on the clipboard.
    static func afterPaste(_ strategy: PasteStrategy, welcomeShown: Bool) -> CopiedNotice? {
        switch strategy {
        case .pasteboardOnly: welcomeShown ? nil : .copiedPressToPaste
        case .noTarget: .copiedPressToPaste
        case .accessibilitySelectedText, .accessibilityValueRange, .pasteboardKeystroke: nil
        }
    }

    var message: String {
        switch self {
        case .copied: String(localized: "Copied", bundle: .module)
        case .copiedPressToPaste: String(localized: "Copied. Press ⌘V to paste.", bundle: .module)
        }
    }
}

/// A toast in a window of its own, for a notice after the panel has gone: the `Toast` capsule on the
/// menu's glass, centered where the panel was. It takes no clicks and never becomes key, so the app the
/// person is in keeps everything. It comes in as the glass windows do (the window fades, the content pops
/// in), stays `dwell` and fades out: with nothing to wait for, time is what takes it away.
@MainActor
final class NoticeWindow {
    private var window: NSPanel?
    private var hosting: NSHostingController<NoticeView>?
    /// Tells a show from the next, so a fade-out queued by an earlier one never takes a later one away.
    private var generation = 0

    func show(_ message: String, centeredIn area: NSRect) {
        generation &+= 1
        let generation = generation
        let frame = place(message, generation: generation, centeredIn: area)
        guard let window else { return }
        window.setFrame(frame, display: true)
        if !window.isVisible {
            window.alphaValue = 0
            window.orderFrontRegardless()
        }
        window.fadeIn()
        // VoiceOver hears it too: the window never takes focus, so nothing else would read it.
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: message,
            .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
        let stay = Theme.Motion.Duration.appear + Theme.Motion.Duration.dwell
        DispatchQueue.main.asyncAfter(deadline: .now() + stay) { [weak self] in
            self?.fadeOut(generation)
        }
    }

    /// Puts `message` in the window (made now if there is none, not shown) and returns the window's frame
    /// for it: the capsule's size, centered in `area`.
    func place(_ message: String, generation: Int = 0, centeredIn area: NSRect) -> NSRect {
        let view = NoticeView(message: message, generation: generation)
        if window == nil { makeWindow(view) }
        hosting?.rootView = view
        // Asked of the controller: with its sizing options off (the window is sized here), its view
        // reports no fitting size at all.
        let size = hosting?.sizeThatFits(in: area.size) ?? .zero
        return NSRect(
            x: (area.midX - size.width / 2).rounded(),
            y: (area.midY - size.height / 2).rounded(),
            width: size.width,
            height: size.height
        )
    }

    private func fadeOut(_ generation: Int) {
        guard generation == self.generation, let window else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Theme.Motion.Duration.fade
            context.timingFunction = Theme.Motion.easeTiming
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, generation == self.generation else { return }
                self.window?.orderOut(nil)
            }
        })
    }

    private func makeWindow(_ view: NoticeView) {
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = []
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = hosting
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true             // follows the capsule
        window.level = .floating            // where the panel was
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        self.hosting = hosting
        self.window = window
    }
}

/// The notice's content: a `Toast` without an action on the menu's glass.
struct NoticeView: View {
    let message: String
    /// Replays the entrance when a new notice comes while one is up.
    let generation: Int

    var body: some View {
        Toast(message: Text(verbatim: message))
            .background(GlassTint(opacity: Theme.Glass.menuOpacity))
            .background(GlassBackground())
            .clipShape(Capsule())
            .popIn(trigger: generation, nudge: Theme.Motion.Nudge.small)
    }
}
