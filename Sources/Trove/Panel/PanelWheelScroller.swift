import AppKit

/// Scrolls the card row for a mouse wheel. A wheel arrives as notches with no gesture around them, and a
/// scroll view turns each notch into a jump of a few points: the row stuttered along about 10pt a notch.
/// Here each notch moves the row half a card, animated on the `out` curve; a notch that arrives while the
/// row is still moving extends the same motion toward a farther target instead of starting from scratch.
@MainActor
final class PanelWheelScroller {
    /// A card's width plus the gap after it; set by `PanelController` for the current card size.
    var cardPitch: CGFloat = CardMetrics(size: .small).width + PanelLayout.inset

    /// Where the running animation ends, so the next notch adds to it rather than to the row's position.
    private var target: (clipView: NSClipView, x: CGFloat)?
    private var generation = 0

    /// Scrolls the row under the pointer for a mouse-wheel event. False for any other scroll (a trackpad,
    /// or a mouse a utility already smooths) or when there's no row under the pointer: the window then
    /// delivers the event as usual.
    func scroll(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard !event.hasPreciseScrollingDeltas, event.phase.isEmpty, event.momentumPhase.isEmpty,
              let content = window.contentView,
              let scrollView = content.hitTest(content.convert(event.locationInWindow, from: nil))?.enclosingScrollView,
              let cgEvent = event.cgEvent else {
            return false
        }
        let notches = PanelWheel.forwardNotches(
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY,
            linesX: cgEvent.getIntegerValueField(.scrollWheelEventDeltaAxis2),
            linesY: cgEvent.getIntegerValueField(.scrollWheelEventDeltaAxis1),
            invertedFromDevice: event.isDirectionInvertedFromDevice
        )
        guard notches != 0 else { return true }

        let clipView = scrollView.contentView
        let start = target.flatMap { $0.clipView === clipView ? $0.x : nil } ?? clipView.bounds.origin.x
        var bounds = clipView.bounds
        bounds.origin.x = start + notches * cardPitch / 2
        let end = clipView.constrainBoundsRect(bounds).origin
        target = (clipView, end.x)
        generation += 1
        let generation = generation
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Theme.Motion.outSeconds(Theme.Motion.Duration.move)
            context.timingFunction = Theme.Motion.outTiming
            clipView.animator().setBoundsOrigin(end)
        }, completionHandler: { [weak self] in
            // NSAnimationContext completion runs on the main thread.
            MainActor.assumeIsolated {
                guard let self, self.generation == generation else { return }
                self.target = nil
            }
        })
        return true
    }
}

/// Which way, and how far, a mouse wheel moves the card row.
enum PanelWheel {
    /// Notches toward the row's end (older clips); negative toward its start. Rolling the wheel down, or
    /// pushing it right, moves forward whatever the scroll direction setting: "natural" scrolling is
    /// about content following the fingers, and a wheel turned under a sideways row has nothing to follow,
    /// so people expect down to mean "next". Each notch counts at least once; a fast spin reports more
    /// lines per event and travels farther.
    static func forwardNotches(
        deltaX: CGFloat,
        deltaY: CGFloat,
        linesX: Int64,
        linesY: Int64,
        invertedFromDevice: Bool
    ) -> CGFloat {
        let vertical = abs(deltaY) >= abs(deltaX)
        let delta = vertical ? deltaY : deltaX
        guard delta != 0 else { return 0 }
        // Undo the setting's flip, then a negative delta is the wheel going down (or right).
        let physical = invertedFromDevice ? -delta : delta
        let lines = max(1, abs(vertical ? linesY : linesX))
        return physical < 0 ? CGFloat(lines) : -CGFloat(lines)
    }
}
