import AppKit
import Sparkle

/// Wraps Sparkle's standard updater so the menu bar can offer "Check for Updates" and run
/// scheduled background checks. Sparkle verifies updates with its OWN EdDSA key (`SUPublicEDKey`
/// in Info.plist + `sparkle:edSignature` in the appcast), independent of Apple notarization — so
/// this works on Trove's free, ad-hoc-signed distribution path. See RELEASE.md for the key setup
/// and the constraints existing installs depend on.
///
/// A new version found by a scheduled check doesn't put Sparkle's window up: it becomes a `reminder`,
/// which the status menu offers in its header and the menu-bar icon marks with a dot, and Sparkle shows
/// the update when the user asks for it (gentle reminders, docs/adr/distribution.md).
///
/// Note: the update runtime (Sparkle.framework's embedded Autoupdate.app / XPC services) only
/// exists in the packaged `.app`. In a raw `swift run` dev build there's no SUFeedURL/SUPublicEDKey
/// in the bundle, so `canCheckForUpdates` is false, Sparkle never reports an update and there is never
/// a reminder: the status menu's footer shows only the version.
@MainActor
final class UpdaterController {
    private let controller: SPUStandardUpdaterController
    /// Sparkle holds its delegates weakly; this keeps the one it reports to alive.
    private let userDriverDelegate: ReminderDelegate

    init() {
        let delegate = ReminderDelegate()
        userDriverDelegate = delegate
        // startingUpdater: true → begins scheduled background checks (Info.plist sets
        // SUEnableAutomaticChecks; the interval is Sparkle's default). Missing feed config is handled
        // gracefully by Sparkle (logged, no crash).
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: delegate
        )
    }

    /// True once Sparkle is configured (feed URL + key present) and not mid-check — used to
    /// enable/disable the menu item. An update waiting for the user doesn't count as mid-check.
    var canCheckForUpdates: Bool {
        controller.updater.canCheckForUpdates
    }

    /// The new version a scheduled check found, until the user has seen it or the session is over.
    var reminder: UpdateReminder {
        userDriverDelegate.reminder
    }

    /// Called when `reminder` changes: the menu-bar icon shows a dot while there is one.
    var onReminderChange: (() -> Void)? {
        get { userDriverDelegate.onChange }
        set { userDriverDelegate.onChange = newValue }
    }

    /// Checks for updates, showing Sparkle's progress and result. With an update already waiting (a
    /// `reminder`), Sparkle brings its window for that update to the front instead.
    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}

/// Sparkle's standard user driver reports the update session here; the session's state ends up in
/// `reminder`. Sparkle calls it on the main thread.
@MainActor
private final class ReminderDelegate: NSObject, @preconcurrency SPUStandardUserDriverDelegate {
    private(set) var reminder = UpdateReminder() {
        didSet { if reminder != oldValue { onChange?() } }
    }
    var onChange: (() -> Void)?

    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Never Sparkle, for a scheduled check: not even near launch, when it would bring Trove to the
    /// front with its window. Checks the user asked for aren't asked about; Sparkle always shows those.
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        reminder.willShow(version: update.displayVersionString, bySparkle: handleShowingUpdate)
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        reminder.userAttended()
    }

    func standardUserDriverWillFinishUpdateSession() {
        reminder.sessionFinished()
    }
}
