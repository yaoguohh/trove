import Testing
@testable import Trove

/// Deleting a pinboard says what becomes of its clips: all stay in the history, pinned ones still pinned,
/// and the others can be cleared from then on (docs/adr/0025-pins-and-pinboards-apart.md).
struct ConfirmAlertDeletePinboardTests {
    private func detail(_ clipCount: Int, pinned: Int) -> String {
        ConfirmAlert.deletePinboardDetail(clipCount: clipCount, pinnedCount: pinned)
    }

    @Test func allPinned() {
        #expect(detail(1, pinned: 1) == String(localized: "1 clip in it stays in your history, still pinned.", bundle: .module))
        #expect(detail(3, pinned: 3) == String(localized: "\(3) clips in it stay in your history, still pinned.", bundle: .module))
    }

    @Test func nonePinned() {
        #expect(detail(1, pinned: 0) == String(localized: "1 clip in it stays in your history, and can now be cleared like any other.", bundle: .module))
        #expect(detail(3, pinned: 0) == String(localized: "\(3) clips in it stay in your history, and can now be cleared like any other.", bundle: .module))
    }

    @Test func someOfEach() {
        #expect(detail(3, pinned: 1) == String(localized: "\(3) clips in it stay in your history. Pinned ones stay pinned; the others can now be cleared like any other.", bundle: .module))
    }
}
