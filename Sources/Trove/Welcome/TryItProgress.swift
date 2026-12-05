import Combine

/// The two "Try It" steps the welcome window offers a fresh install once Accessibility is granted: copy
/// something, then summon the panel. Each is ticked on its own, in any order, and stays ticked. They are
/// reported from outside (`AppDelegate` watches the history and the panel), so Welcome reaches into
/// neither, and nothing about what was copied comes along.
@MainActor
final class TryItProgress: ObservableObject {
    @Published private(set) var copied = false
    @Published private(set) var summoned = false

    /// The history has something in it: on a fresh install, the first copy.
    func historyChanged(isEmpty: Bool) {
        if !isEmpty, !copied { copied = true }
    }

    func panelShown() {
        if !summoned { summoned = true }
    }
}
