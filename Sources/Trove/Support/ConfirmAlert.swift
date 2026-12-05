import AppKit

/// The confirmations Trove asks before a change ⌘Z can't take back. The destructive button comes first,
/// but Return chooses Cancel (docs/adr/0010-undoable-delete.md).
enum ConfirmAlert {
    /// "Clear History" in the status menu removes every clip that isn't kept (pinned or in a pinboard)
    /// and their files at once.
    @MainActor
    static func clearHistory() -> Bool {
        run(
            message: String(localized: "Clear History?", bundle: .module),
            detail: String(localized: "Removes every clip that isn't pinned or in a pinboard. This can't be undone.", bundle: .module),
            action: String(localized: "Clear History", bundle: .module)
        )
    }

    /// Deleting a pinboard that holds clips: they only leave the group, each with its pin as it was
    /// (docs/adr/0025-pins-and-pinboards-apart.md).
    @MainActor
    static func deletePinboard(named name: String, clipCount: Int, pinnedCount: Int) -> Bool {
        run(
            message: String(localized: "Delete Pinboard “\(name)”?", bundle: .module),
            detail: deletePinboardDetail(clipCount: clipCount, pinnedCount: pinnedCount),
            action: String(localized: "Delete Pinboard", bundle: .module)
        )
    }

    /// What becomes of the `clipCount` clips in a deleted pinboard, `pinnedCount` of them pinned: they
    /// all stay in the history, pinned ones still pinned; the others can be cleared from then on.
    static func deletePinboardDetail(clipCount: Int, pinnedCount: Int) -> String {
        if pinnedCount == clipCount {
            return clipCount == 1
                ? String(localized: "1 clip in it stays in your history, still pinned.", bundle: .module)
                : String(localized: "\(clipCount) clips in it stay in your history, still pinned.", bundle: .module)
        }
        if pinnedCount == 0 {
            return clipCount == 1
                ? String(localized: "1 clip in it stays in your history, and can now be cleared like any other.", bundle: .module)
                : String(localized: "\(clipCount) clips in it stay in your history, and can now be cleared like any other.", bundle: .module)
        }
        return String(localized: "\(clipCount) clips in it stay in your history. Pinned ones stay pinned; the others can now be cleared like any other.", bundle: .module)
    }

    @MainActor
    private static func run(message: String, detail: String, action: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = detail
        let confirm = alert.addButton(withTitle: action)
        confirm.hasDestructiveAction = true
        confirm.keyEquivalent = ""
        alert.addButton(withTitle: String(localized: "Cancel", bundle: .module)).keyEquivalent = "\r"
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}
