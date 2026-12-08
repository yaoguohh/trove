/// A new version that a scheduled update check found and the user hasn't looked at yet. The status menu
/// offers it in its header ("↑ 更新") instead of Sparkle putting its window up over whatever the user
/// is doing (docs/adr/distribution.md). `UpdaterController` reports Sparkle's update session into it; it knows nothing
/// of Sparkle, so its transitions are tested without a network.
struct UpdateReminder: Equatable {
    /// The new version's display string while there is one to offer; nil otherwise.
    private(set) var version: String?

    /// Sparkle is about to show an update. A check the user asked for shows Sparkle's window right away
    /// (`bySparkle`), and there's nothing to remind of; a scheduled check leaves showing it to Trove.
    mutating func willShow(version: String, bySparkle: Bool) {
        guard !bySparkle else { return }
        self.version = version
    }

    /// The user has seen the update: Sparkle's window came to the front, or they answered it.
    mutating func userAttended() {
        version = nil
    }

    /// The update session is over: installed, skipped, put off until Sparkle's next check, or failed.
    mutating func sessionFinished() {
        version = nil
    }
}
