import Testing
@testable import Trove

/// The system's login item, as a process outside an app bundle sees it: a test process, like `swift run`.
@MainActor
struct SystemLoginItemTests {
    // Outside an app bundle the system can't find Trove as a login item, so the status menu shows no row
    // in a development build, and nothing is passed on to the system. The status is only read, and
    // register() runs only once it is known to be unavailable: this machine's login items stay as they are.
    @Test func outsideAnAppBundleNothingReachesTheSystem() throws {
        let item = SystemLoginItem()
        try #require(item.status == .unavailable)
        #expect(throws: LoginItemError.unavailable) { try item.register() }
        #expect(throws: LoginItemError.unavailable) { try item.unregister() }
    }
}
