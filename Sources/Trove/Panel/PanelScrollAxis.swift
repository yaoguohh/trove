import AppKit

/// Decides which precise scroll events over the panel turn sideways. The panel scrolls only sideways (one
/// row of cards), and a vertical two-finger swipe is the first thing people try on a trackpad. Turned
/// sideways, the swipe keeps its own phases and momentum, and follows the scroll direction setting the
/// way the vertical swipe would. (A mouse wheel is `PanelWheelScroller`'s.)
///
/// A trackpad gesture decides once, at its first movement, and its momentum keeps that choice: a swipe
/// that drifts between the axes never flips mid-way between scrolling and not scrolling. A precise scroll
/// with no gesture around it (a mouse a utility smooths) decides event by event: it turns sideways when it
/// moves more vertically than sideways.
struct PanelScrollAxis {
    private var gestureTurnsSideways: Bool?

    mutating func turnsSideways(
        deltaX: CGFloat,
        deltaY: CGFloat,
        phase: NSEvent.Phase,
        momentumPhase: NSEvent.Phase
    ) -> Bool {
        let mostlyVertical = abs(deltaY) > abs(deltaX)
        // No phase at all: not a gesture.
        if phase.isEmpty, momentumPhase.isEmpty {
            return mostlyVertical
        }
        if !momentumPhase.isEmpty {
            return gestureTurnsSideways ?? mostlyVertical
        }
        if !phase.isDisjoint(with: [.mayBegin, .began]) {
            gestureTurnsSideways = nil
        }
        if gestureTurnsSideways == nil, deltaX != 0 || deltaY != 0 {
            gestureTurnsSideways = mostlyVertical
        }
        return gestureTurnsSideways ?? false
    }
}

extension NSEvent {
    /// This scroll event with its vertical movement put on the horizontal axis (in all three of the
    /// event's units: lines, fixed-point lines and points), so a horizontal scroll view takes it as its
    /// own. Phases, momentum and the scroll direction setting carry over unchanged. Nil when the event
    /// has no Quartz counterpart.
    func turnedSideways() -> NSEvent? {
        guard let turned = cgEvent?.copy() else { return nil }
        let lines = turned.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let fixedLines = turned.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let points = turned.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        turned.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: lines)
        turned.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: fixedLines)
        turned.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: points)
        turned.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0)
        turned.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)
        turned.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 0)
        return NSEvent(cgEvent: turned)
    }
}
