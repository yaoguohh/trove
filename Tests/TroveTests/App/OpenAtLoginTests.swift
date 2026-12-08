import Foundation
import Testing
@testable import Trove

/// The status menu's "Open at Login" row over a fake login item (docs/adr/menu-bar-and-settings.md).
@MainActor
struct OpenAtLoginTests {
    private struct Refused: Error {}

    @Test(arguments: [
        (LoginItemStatus.on, OpenAtLogin.Presentation.toggle(isOn: true)),
        (.off, .toggle(isOn: false)),
        (.needsApproval, .needsApproval),
        (.unavailable, .hidden)
    ])
    func eachStatusHasItsRow(status: LoginItemStatus, presentation: OpenAtLogin.Presentation) {
        #expect(OpenAtLogin(item: FakeLoginItem(status), openSystemSettings: {}).presentation == presentation)
    }

    @Test func theSwitchRegistersAndUnregisters() {
        let item = FakeLoginItem(.off)
        let row = OpenAtLogin(item: item, openSystemSettings: {})
        row.click()
        #expect(item.registerCalls == 1)
        #expect(row.presentation == .toggle(isOn: true))
        row.click()
        #expect(item.unregisterCalls == 1)
        #expect(row.presentation == .toggle(isOn: false))
        #expect(item.registerCalls == 1)
    }

    // A change that doesn't take leads to System Settings, for as long as this menu is open; the next
    // one reads the status afresh and shows the switch again.
    @Test func aChangeThatFailsLeadsToSystemSettingsUntilTheMenuReopens() {
        let item = FakeLoginItem(.off)
        item.error = Refused()
        let row = OpenAtLogin(item: item, openSystemSettings: {})
        row.click()
        #expect(item.registerCalls == 1)
        #expect(row.status == .off)
        #expect(row.presentation == .changeFailed)
        #expect(OpenAtLogin(item: item, openSystemSettings: {}).presentation == .toggle(isOn: false))
    }

    // What the system has after the call counts, not whether the call threw.
    @Test func theRowShowsWhatTheSystemHasAfterTheCall() {
        let registered = FakeLoginItem(.off)
        registered.error = Refused()
        registered.afterChange = .on
        let row = OpenAtLogin(item: registered, openSystemSettings: {})
        row.click()
        #expect(row.presentation == .toggle(isOn: true))

        let waiting = FakeLoginItem(.off)
        waiting.afterChange = .needsApproval
        let other = OpenAtLogin(item: waiting, openSystemSettings: {})
        other.click()
        #expect(other.presentation == .needsApproval)
        #expect(!other.changeFailed)
    }

    @Test(arguments: [false, true])
    func whereOnlySystemSettingsCanChangeItTheRowGoesThere(failed: Bool) {
        let item = FakeLoginItem(failed ? .on : .needsApproval)
        if failed {
            item.error = Refused()
        }
        var opened = 0
        let row = OpenAtLogin(item: item) { opened += 1 }
        if failed {
            row.click()
            #expect(item.unregisterCalls == 1)
        }
        row.click()
        #expect(opened == 1)
        #expect(item.registerCalls == 0)
        #expect(item.unregisterCalls == (failed ? 1 : 0))
    }

    // A change made in System Settings shows the next time the menu opens.
    @Test func eachOpeningReadsTheSystemsStatus() {
        let item = FakeLoginItem(.off)
        #expect(OpenAtLogin(item: item, openSystemSettings: {}).presentation == .toggle(isOn: false))
        item.status = .on
        #expect(OpenAtLogin(item: item, openSystemSettings: {}).presentation == .toggle(isOn: true))
    }

    @Test func aHiddenRowDoesNothing() {
        let item = FakeLoginItem(.unavailable)
        var opened = 0
        OpenAtLogin(item: item) { opened += 1 }.click()
        #expect(item.registerCalls == 0)
        #expect(opened == 0)
    }
}
