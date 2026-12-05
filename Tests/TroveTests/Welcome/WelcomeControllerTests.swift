import Testing
@testable import Trove

struct WelcomeControllerTests {
    @Test func freshInstallGetsTheWelcome() {
        #expect(WelcomeController.showsAtLaunch(seen: false, historyIsEmpty: true))
    }

    // Upgrading from a version without the welcome: there is history, so it isn't shown on its own.
    @Test func upgradeWithHistorySkipsIt() {
        #expect(!WelcomeController.showsAtLaunch(seen: false, historyIsEmpty: false))
    }

    @Test func shownOnceOnly() {
        #expect(!WelcomeController.showsAtLaunch(seen: true, historyIsEmpty: true))
    }
}

/// "Try It" takes the usage lines' place only on a fresh install, once Auto-Paste works; its two steps
/// tick on their own, in any order, and stay ticked.
@MainActor
struct TryItTests {
    @Test func onlyAFreshInstallWithAccessibilityTriesIt() {
        #expect(WelcomeView.showsTryIt(reason: .firstLaunch, accessibilityGranted: true))
        #expect(!WelcomeView.showsTryIt(reason: .firstLaunch, accessibilityGranted: false))
        #expect(!WelcomeView.showsTryIt(reason: .pasteNeedsAccessibility, accessibilityGranted: true))
    }

    @Test func theStepsTickOnTheirOwnInAnyOrder() {
        let progress = TryItProgress()
        progress.historyChanged(isEmpty: true)
        #expect(!progress.copied && !progress.summoned)

        progress.panelShown()
        #expect(progress.summoned && !progress.copied)

        progress.historyChanged(isEmpty: false)
        #expect(progress.copied)
    }

    // Clearing the history afterwards doesn't take the tick back: the step was done.
    @Test func aTickStays() {
        let progress = TryItProgress()
        progress.historyChanged(isEmpty: false)
        progress.historyChanged(isEmpty: true)
        #expect(progress.copied)
    }
}
