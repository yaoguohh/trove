import AppKit

/// Where Return sends a clip. The panel's toolbar says it when the panel shows ("Paste to Safari ↩"), and
/// the paste does it, from this one decision (docs/adr/0028-paste-target-when-trove-is-in-front.md).
enum PasteDestination {
    /// Into this app: Trove has Accessibility and an app to paste into.
    case app(PasteTargetSnapshot)
    /// Onto the clipboard only: Trove may not paste for the user, since Accessibility isn't granted.
    case clipboardOnly
    /// Onto the clipboard: there's no app to paste into (none but Trove has been in front, or it quit).
    /// A ⌘V sent blind would land in whatever app came forward.
    case clipboard

    static func resolve(trusted: Bool, target: PasteTargetSnapshot?) -> PasteDestination {
        guard trusted else { return .clipboardOnly }
        guard let target, !target.application.isTerminated else { return .clipboard }
        return .app(target)
    }
}
