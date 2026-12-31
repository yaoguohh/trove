import Foundation
import Testing
@testable import Trove

/// Where the status menu opens: under the icon, and still on screen when the icon can't be seen.
struct StatusMenuPlacementTests {
    private let visible = NSRect(x: 0, y: 0, width: 1440, height: 870)
    private let size = NSSize(width: 300, height: 400)

    private func frame(under icon: NSRect?) -> NSRect {
        StatusMenuController.frame(size: size, under: icon, in: visible)
    }

    @Test func centeredUnderTheIcon() {
        #expect(frame(under: NSRect(x: 1000, y: 870, width: 30, height: 30)) == NSRect(x: 865, y: 466, width: 300, height: 400))
    }

    @Test func keptOnScreenAtTheRightEnd() {
        #expect(frame(under: NSRect(x: 1405, y: 870, width: 30, height: 30)).maxX == 1432)
    }

    @Test func atTheRightEndWithoutAnIcon() {
        #expect(frame(under: nil) == NSRect(x: 1132, y: 466, width: 300, height: 400))
    }
}
