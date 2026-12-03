import CoreGraphics
import Testing
@testable import Trove

struct PanelWheelTests {
    private func notches(
        dx: CGFloat = 0, dy: CGFloat = 0, linesX: Int64 = 0, linesY: Int64 = 0, natural: Bool
    ) -> CGFloat {
        PanelWheel.forwardNotches(deltaX: dx, deltaY: dy, linesX: linesX, linesY: linesY, invertedFromDevice: natural)
    }

    // Rolling the wheel down (toward you) moves to older clips, whichever way the setting turns the deltas.
    @Test func wheelDownMovesForwardInEitherDirectionSetting() {
        #expect(notches(dy: -1, linesY: -1, natural: false) == 1)
        #expect(notches(dy: 1, linesY: 1, natural: true) == 1)
    }

    @Test func wheelUpMovesBack() {
        #expect(notches(dy: 1, linesY: 1, natural: false) == -1)
        #expect(notches(dy: -1, linesY: -1, natural: true) == -1)
    }

    // Shift-wheel and a tilting wheel follow the same rule: down (or right) is forward.
    @Test func sidewaysWheelMovesForwardWhenPushedRight() {
        #expect(notches(dx: -1, linesX: -1, natural: false) == 1)
        #expect(notches(dx: 1, linesX: 1, natural: true) == 1)
    }

    @Test func fastSpinTravelsFarther() {
        #expect(notches(dy: -6.5, linesY: -6, natural: false) == 6)
    }

    // An accelerated slow notch can report a fraction of a line and zero whole lines; it still moves.
    @Test func everyNotchCountsAtLeastOnce() {
        #expect(notches(dy: -0.1, linesY: 0, natural: false) == 1)
    }

    @Test func noMovementIsNoNotch() {
        #expect(notches(natural: false) == 0)
    }
}
