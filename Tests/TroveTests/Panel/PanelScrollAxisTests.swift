import AppKit
import Testing
@testable import Trove

struct PanelScrollAxisTests {
    private struct Scroll {
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        var phase: NSEvent.Phase = []
        var momentum: NSEvent.Phase = []
    }

    /// Feeds the events to one `PanelScrollAxis` in order; which of them turn sideways.
    private func turnsSideways(_ events: [Scroll]) -> [Bool] {
        var axis = PanelScrollAxis()
        return events.map {
            axis.turnsSideways(deltaX: $0.dx, deltaY: $0.dy, phase: $0.phase, momentumPhase: $0.momentum)
        }
    }

    // A precise scroll with no gesture around it: a mouse a utility smooths.
    @Test func ungesturedVerticalScrollTurnsSideways() {
        #expect(turnsSideways([Scroll(dy: -3), Scroll(dy: 1)]) == [true, true])
    }

    @Test func ungesturedSidewaysScrollPassesThrough() {
        #expect(turnsSideways([Scroll(dx: -3)]) == [false])
    }

    @Test func horizontalSwipePassesThrough() {
        #expect(turnsSideways([
            Scroll(phase: .mayBegin),
            Scroll(dx: -6, dy: 1, phase: .began),
            // Drifting vertical later doesn't flip the gesture.
            Scroll(dx: -1, dy: 4, phase: .changed),
            Scroll(phase: .ended),
            Scroll(dx: -1, dy: 3, momentum: .began)
        ]) == [false, false, false, false, false])
    }

    @Test func verticalSwipeTurnsSidewaysWithItsMomentum() {
        #expect(turnsSideways([
            Scroll(phase: .mayBegin),
            // The first movement can come after `began`; that one decides.
            Scroll(phase: .began),
            Scroll(dx: 1, dy: -5, phase: .changed),
            Scroll(dx: 4, dy: -1, phase: .changed),
            Scroll(phase: .ended),
            Scroll(dx: 2, dy: -1, momentum: .began),
            Scroll(momentum: .ended)
        ]) == [false, false, true, true, true, true, true])
    }

    @Test func eachGestureDecidesAgain() {
        #expect(turnsSideways([
            Scroll(dy: -5, phase: .began),
            Scroll(dx: -5, phase: .began),
            Scroll(dy: -5, phase: .changed)
        ]) == [true, false, false])
    }

    @Test(arguments: [CGScrollEventUnit.line, .pixel])
    func turnedSidewaysMovesTheVerticalDelta(units: CGScrollEventUnit) throws {
        let source = try #require(CGEvent(
            scrollWheelEvent2Source: nil, units: units, wheelCount: 2, wheel1: -3, wheel2: 0, wheel3: 0
        ))
        let event = try #require(NSEvent(cgEvent: source))
        #expect(event.scrollingDeltaY < 0)
        #expect(event.scrollingDeltaX == 0)

        let turned = try #require(event.turnedSideways())
        #expect(turned.type == .scrollWheel)
        #expect(turned.scrollingDeltaX == event.scrollingDeltaY)
        #expect(turned.scrollingDeltaY == 0)
        #expect(turned.hasPreciseScrollingDeltas == event.hasPreciseScrollingDeltas)
    }
}
