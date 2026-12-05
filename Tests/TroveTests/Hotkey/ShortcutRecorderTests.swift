import CoreGraphics
import Testing
@testable import Trove

/// The recorder's pill shaking its head at a combo it can't take: still at rest, within `distance` on
/// the way, and back where it was at the end.
struct RecorderShakeTests {
    private func offset(_ refusals: CGFloat) -> CGFloat {
        RecorderShake(refusals: refusals).effectValue(size: CGSize(width: 60, height: 25)).m31
    }

    @Test func stillAtRest() {
        for refusals in [0, 1, 4] as [CGFloat] {
            #expect(abs(offset(refusals)) < 0.0001)
        }
    }

    @Test func swingsWithinItsDistanceAndDiesOut() {
        let path = stride(from: 0.01, to: 1, by: 0.01).map { offset(2 + CGFloat($0)) }
        #expect(path.allSatisfy { abs($0) <= Theme.Motion.Shake.distance })
        #expect(path.contains { $0 > 1 } && path.contains { $0 < -1 })
        // The last swing is smaller than the first.
        let half = path.count / 2
        #expect(path[half...].map(abs).max()! < path[..<half].map(abs).max()!)
    }
}
