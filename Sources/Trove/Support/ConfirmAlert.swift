import AppKit

/// The confirmations Trove asks before a change ⌘Z can't take back. The destructive button comes first,
/// but Return chooses Cancel (docs/adr/0010-undoable-delete.md).
enum ConfirmAlert {
    /// "Clear History" in the status menu removes every unpinned clip and their files at once.
    @MainActor
    static func clearHistory() -> Bool {
        run(
            message: String(localized: "Clear History?", bundle: .module),
            detail: String(localized: "Removes every clip that isn't pinned. This can't be undone.", bundle: .module),
            action: String(localized: "Clear History", bundle: .module)
        )
    }

    /// Deleting a pinboard that holds clips: they stay pinned and only leave the group
    /// (docs/adr/0021-delete-pinboard-keeps-pins.md).
    @MainActor
    static func deletePinboard(named name: String, clipCount: Int) -> Bool {
        run(
            message: String(localized: "Delete Pinboard “\(name)”?", bundle: .module),
            detail: clipCount == 1
                ? String(localized: "1 clip in it stays in your history, still pinned.", bundle: .module)
                : String(localized: "\(clipCount) clips in it stay in your history, still pinned.", bundle: .module),
            action: String(localized: "Delete Pinboard", bundle: .module)
        )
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
