import Combine
import Foundation

/// Live state of the two permissions for the welcome window. Neither has a change notification, so
/// it re-reads them once a second while the window is open.
@MainActor
final class PermissionStatus: ObservableObject {
    @Published private(set) var accessibilityGranted: Bool
    @Published private(set) var clipboardAllowed: Bool
    private var timer: Timer?
    /// False for fixed values, which never re-read the system.
    private let watches: Bool

    init() {
        accessibilityGranted = AccessibilityPermission.isTrusted
        clipboardAllowed = ClipboardAccessPermission.isAllowed
        watches = true
    }

    /// Fixed values that never change: the layout audit draws the window in each state this way, whatever
    /// the test process itself is allowed.
    init(accessibilityGranted: Bool, clipboardAllowed: Bool) {
        self.accessibilityGranted = accessibilityGranted
        self.clipboardAllowed = clipboardAllowed
        watches = false
    }

    func startWatching() {
        guard watches else { return }
        refresh()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func stopWatching() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        let granted = AccessibilityPermission.isTrusted
        if granted != accessibilityGranted { accessibilityGranted = granted }
        let allowed = ClipboardAccessPermission.isAllowed
        if allowed != clipboardAllowed { clipboardAllowed = allowed }
    }
}
