import AppKit
import SwiftUI
import Testing
@testable import Trove

@MainActor
@Suite(.serialized)
struct PanelControllerTests {
    // The content stays mounted between shows (docs/adr/panel.md): a reshow reuses the same hosting view instead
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
        // The fade plays even under reduced motion (docs/adr/visual.md), and the panel orders out when it ends:
        // on a loaded CI runner that came later than a fixed 350ms, so wait for the condition.
        controller.hide(animated: true)
        #expect(await eventually { !controller.isVisible })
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
        // Waited for rather than slept on: the fades end later on a loaded CI runner.
        #expect(await eventually { hosting.window?.alphaValue == 1 })
        #expect(controller.isVisible)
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

    // Esc takes away one layer per press, through the controller's real key path: the peek, the search
    // text, the type token, the pinboard, and only then the panel. Every press is consumed.
    @Test func escapeStepsBackOneLayerAtATime() async throws {
        let (controller, directory) = makePanel()
        defer {
            controller.hide()
            try? FileManager.default.removeItem(at: directory)
        }
        let model = controller.model
        let store = model.store
        let board = makePinboards(1, in: store)[0]
        let clip = try #require(store.items.first)
        store.move(clip, to: board)
        controller.show()
        // After the show, which starts every presentation from the whole history.
        model.filter.pinboardID = board.id
        model.filter.kind = clip.kind
        model.query = "fixture"
        #expect(model.filteredItems.map(\.id) == [clip.id])
        // ⌘Y: with text in the search, Space types.
        #expect(controller.handleKey("y", [.command]))
        #expect(controller.isPeekVisible)

        #expect(controller.handleKey(.escape, []))
        #expect(!controller.isPeekVisible)
        #expect(model.query == "fixture")

        #expect(controller.handleKey(.escape, []))
        #expect(model.query.isEmpty)
        #expect(model.filter == ClipFilter(kind: clip.kind, pinboardID: board.id))

        #expect(controller.handleKey(.escape, []))
        #expect(model.filter == ClipFilter(kind: nil, pinboardID: board.id))

        #expect(controller.handleKey(.escape, []))
        #expect(model.filter == ClipFilter())
        #expect(controller.isVisible)

        #expect(controller.handleKey(.escape, []))
        #expect(await eventually { !controller.isVisible })
    }

    // With text in the search, the arrows go to the cards or the caret by where the caret is, read from the
    // panel's real field editor. A key the panel leaves alone reaches the editor as the command it stands for.
    @Test func arrowsMoveTheCaretOrTheSelectionByWhereTheCaretIs() async throws {
        let (controller, directory) = makePanel()
        defer {
            controller.hide()
            try? FileManager.default.removeItem(at: directory)
        }
        let model = controller.model
        model.store.add(text: "arrow one", sourceApp: "X")
        model.store.add(text: "arrow two", sourceApp: "X")
        controller.show()
        let window = try #require(hostingView()?.window)
        #expect(await eventually { window.firstResponder is NSTextView })
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.insertText("arrow", replacementRange: editor.selectedRange())
        #expect(await eventually { model.query == "arrow" && model.filteredItems.count == 2 })
        let cards = model.filteredItems.map(\.id)

        // Typed, the caret is at the end: the cards, and back.
        #expect(controller.handleKey(.rightArrow, []))
        #expect(model.selectedID == cards[1])
        #expect(controller.handleKey(.leftArrow, []))
        #expect(model.selectedID == cards[0])

        // No card further left: the caret goes into the text, and the arrows and ⌦ stay with it.
        #expect(!controller.handleKey(.leftArrow, []))
        editor.doCommand(by: #selector(NSResponder.moveLeft(_:)))
        #expect(editor.selectedRange() == NSRange(location: 4, length: 0))
        #expect(!controller.handleKey(.leftArrow, []))
        #expect(!controller.handleKey(.deleteForward, []))
        #expect(!controller.handleKey(.rightArrow, []))
        editor.doCommand(by: #selector(NSResponder.moveRight(_:)))
        #expect(model.selectedID == cards[0])

        // Back at the end, the cards again.
        #expect(controller.handleKey(.rightArrow, []))
        #expect(model.selectedID == cards[1])
        #expect(model.store.items.filter { cards.contains($0.id) }.count == 2)
    }

    // A new pinboard is named in its chip: the chip's editor takes the focus with the default name all
    // selected, so typing replaces it; Return saves, and Esc on a later rename keeps the saved name.
    // Text goes in through the field editor of the panel's own window; nothing reaches the desktop.
    @Test func aNewPinboardIsNamedInItsChip() async throws {
        let (controller, directory) = makePanel()
        defer {
            controller.hide()
            try? FileManager.default.removeItem(at: directory)
        }
        controller.show()
        let window = try #require(hostingView()?.window)
        #expect(await eventually { window.firstResponder is NSTextView })
        let model = controller.model
        let board = try #require(model.createPinboard())
        let length = (board.name as NSString).length
        #expect(await eventually {
            guard let editor = window.firstResponder as? NSTextView else { return false }
            return editor.string == board.name && editor.selectedRange() == NSRange(location: 0, length: length)
        })
        let field = try #require(window.firstResponder as? NSTextView)

        field.insertText("Work", replacementRange: field.selectedRange())
        #expect(await eventually { model.nameDraft == "Work" })
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        #expect(await eventually { model.store.pinboards.last?.name == "Work" && !model.isRenaming })
        // Saved, the focus goes back to search (a turn later). Wait for it before renaming again: the
        // window's one field editor still reads "Work" until then, so the check below could otherwise
        // pass on the editor that is closing and send the typing and Esc there.
        #expect(await eventually { (window.firstResponder as? NSTextView)?.string == "" })

        model.startRenaming(try #require(model.store.pinboards.last))
        #expect(await eventually { (window.firstResponder as? NSTextView)?.string == "Work" })
        let again = try #require(window.firstResponder as? NSTextView)
        again.insertText("Other", replacementRange: again.selectedRange())
        again.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(await eventually { !model.isRenaming })
        #expect(model.store.pinboards.last?.name == "Work")
    }

    // A card is renamed in its meta row the way a pinboard is named in its chip: right after a show, the
    // editor gets the focus (a turn after it appears) instead of being saved and closed at once; typing
    // replaces the name, Return saves it, and the focus goes back to search.
    @Test func aCardIsRenamedInItsMetaRow() async throws {
        let (controller, directory) = makePanel()
        defer {
            controller.hide()
            try? FileManager.default.removeItem(at: directory)
        }
        let model = controller.model
        let card = try #require(model.store.items.first)
        // A name to find the editor by: the search field's editor reads "" too.
        model.store.rename(card, to: "Old")
        controller.show()
        let window = try #require(hostingView()?.window)
        model.startRenaming(try #require(model.store.items.first))
        #expect(await eventually { (window.firstResponder as? NSTextView)?.string == "Old" })
        #expect(model.renaming == .clip(card.id))
        let field = try #require(window.firstResponder as? NSTextView)
        field.insertText("Work", replacementRange: NSRange(location: 0, length: (field.string as NSString).length))
        #expect(await eventually { model.nameDraft == "Work" })
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        #expect(await eventually { model.store.items.first?.title == "Work" && !model.isRenaming })
        #expect(await eventually { (window.firstResponder as? NSTextView)?.string == "" })
        #expect(model.query.isEmpty)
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
