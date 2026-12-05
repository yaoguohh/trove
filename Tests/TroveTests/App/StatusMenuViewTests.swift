import AppKit
import Testing
@testable import Trove

struct StatusMenuViewTests {
    @Test func groupCornersAreConcentricWithTheMenus() {
        // A group card sits `groupInset` inside the menu, so its radius is the menu's less that much.
        #expect(Theme.Radius.panel - StatusMenuView.Layout.groupInset == Theme.Radius.control)
    }

    @Test func rowsLineUpOnTheMenuGrid() {
        let grid = StatusMenuView.Layout.self
        // A row's content in a group card starts on the menu's content edge.
        #expect(grid.groupInset + grid.groupPadding == grid.inset)
        // The hairlines between rows start where the text does.
        #expect(grid.groupInset + grid.textStart == grid.inset + grid.iconColumn + grid.iconGap)
    }
}
