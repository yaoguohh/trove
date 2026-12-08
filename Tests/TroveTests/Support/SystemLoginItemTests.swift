import ServiceManagement
import Testing
@testable import Trove

/// The system's login item: in a process outside an app bundle (a test process, like `swift run`), and the
/// statuses the system reports to the app.
@MainActor
struct SystemLoginItemTests {
    // Outside an app bundle Trove can't be a login item, so the status menu shows no row in a development
    // build, and nothing is passed on to the system. register() runs only once the status is known to be
    // unavailable, which is decided before the system is asked: this machine's login items stay as they are.
    @Test func outsideAnAppBundleNothingReachesTheSystem() throws {
        let item = SystemLoginItem()
        try #require(item.status == .unavailable)
        #expect(throws: LoginItemError.unavailable) { try item.register() }
        #expect(throws: LoginItemError.unavailable) { try item.unregister() }
    }

    // An app the system has never registered reports `notFound` too: the switch shows off, so it can be
    // turned on. Read as unavailable, the row was hidden and never could be (docs/adr/menu-bar-and-settings.md).
    @Test(arguments: [
        (SMAppService.Status.enabled, LoginItemStatus.on),
        (.notRegistered, .off),
        (.notFound, .off),
        (.requiresApproval, .needsApproval)
    ])
    func inAnAppBundleEachSystemStatusReads(system: SMAppService.Status, status: LoginItemStatus) {
        #expect(LoginItemStatus(system) == status)
    }
}
