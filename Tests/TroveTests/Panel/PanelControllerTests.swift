import AppKit
import SwiftUI
import Testing
@testable import Trove

@MainActor
@Suite(.serialized)
struct PanelControllerTests {
    // The content stays mounted between shows (ADR 0015): a reshow reuses the same hosting view instead
    // of rebuilding the SwiftUI tree.
    @Test func hiddenPanelKeepsContentMountedAndReopens() async throws {
        let (controller, directory) = makePanel()
        defer {
            controller.hide()
            try? FileManager.default.removeItem(at: directory)
        }
        controller.show()
        let hosting = try #require(hostingView())
        #expect(hosting.sizingOptions.isEmpty)
        controller.hide()
        #expect(!controller.isVisible)
        try await Task.sleep(for: .milliseconds(100))
        controller.show()
        #expect(controller.isVisible)
        #expect(hostingView() === hosting)
        #expect((hosting.window?.frame.width ?? 0) >= PanelController.minimumSize.width)
        #expect((hosting.window?.frame.height ?? 0) >= PanelController.minimumSize.height)
        // SwiftUI hands the search field focus a few run-loop turns after the show; a fixed 100ms was
        // enough locally and flaky on a loaded CI runner, so wait for the condition instead.
        #expect(await eventually { hosting.window?.firstResponder is NSTextView })
        controller.hide(animated: true)
        try await Task.sleep(for: .milliseconds(350))
        #expect(!controller.isVisible)
    }

    @Test func reopeningDuringFadeEndsFullyOpaque() async throws {
        let (controller, directory) = makePanel()
        defer {
            controller.hide()
            try? FileManager.default.removeItem(at: directory)
        }
        controller.show()
        let hosting = try #require(hostingView())
        controller.hide(animated: true)
        controller.show()
        try await Task.sleep(for: .milliseconds(350))
        #expect(controller.isVisible)
        #expect(hosting.window?.alphaValue == 1)
    }

    // Another app becoming active hides the panel (the Spotlight-style auto-dismiss). The notification is
    // posted in this process, as NSWorkspace would deliver it, so the real desktop is left alone.
    @Test func anotherAppBecomingActiveHidesThePanel() async throws {
        let (controller, directory) = makePanel(dismissesOnOutsideActivity: true)
        defer {
            controller.hide()
            try? FileManager.default.removeItem(at: directory)
        }
        controller.show()
        #expect(controller.isVisible)
        postActivation(ofAnotherApp: true)
        #expect(await eventually { !controller.isVisible })
    }

    // Trove itself becoming active (opening the inspector) keeps the panel up, and so does any
    // activation when the auto-dismiss is off, as in the layout audit.
    @Test(arguments: [(true, false), (false, true)])
    func activationThatKeepsThePanelUp(dismissesOnOutsideActivity: Bool, anotherApp: Bool) async throws {
        let (controller, directory) = makePanel(dismissesOnOutsideActivity: dismissesOnOutsideActivity)
        defer {
            controller.hide()
            try? FileManager.default.removeItem(at: directory)
        }
        controller.show()
        postActivation(ofAnotherApp: anotherApp)
        // Past the observer's turn on the main queue and the hide fade.
        try await Task.sleep(for: .milliseconds(350))
        #expect(controller.isVisible)
    }

    /// Posts `didActivateApplicationNotification` for another running app, or for this process.
    private func postActivation(ofAnotherApp anotherApp: Bool) {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let app = anotherApp
            ? NSWorkspace.shared.runningApplications.first { $0.processIdentifier != ownPID }
            : NSRunningApplication.current
        NSWorkspace.shared.notificationCenter.post(
            name: NSWorkspace.didActivateApplicationNotification,
            object: NSWorkspace.shared,
            userInfo: app.map { [NSWorkspace.applicationUserInfoKey: $0] }
        )
    }

    /// Polls `condition` every 50ms until it holds or `timeout` passes; returns its final value.
    private func eventually(timeout: Duration = .seconds(3), _ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    private func hostingView() -> NSHostingView<PanelView>? {
        NSApplication.shared.windows.filter(\.isVisible)
            .flatMap { $0.contentView?.subviews ?? [] }
            .compactMap { $0 as? NSHostingView<PanelView> }.first
    }

    /// The panel shows on the real desktop. Unless a test is about the auto-dismiss, it is off, so
    /// switching apps or clicking there doesn't hide the panel mid-test.
    private func makePanel(dismissesOnOutsideActivity: Bool = false) -> (PanelController, URL) {
        let directory = makeTempDirectory()
        let store = ClipStore(files: ClipFiles(root: directory))
        store.add(text: "Panel lifecycle fixture", sourceApp: "Test")
        let pasteboard = NSPasteboard.withUniqueName()
        let clipPasteboard = ClipPasteboard(
            store: store,
            monitor: ClipboardMonitor(store: store, pasteboard: pasteboard),
            pasteboard: pasteboard
        )
        return (PanelController(store: store, pasteboard: clipPasteboard, dismissesOnOutsideActivity: dismissesOnOutsideActivity), directory)
    }
}
