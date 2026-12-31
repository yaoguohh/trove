import AppKit

/// Other copies of Trove running beside this one. Launch Services keeps one process per copy on disk, not
/// one per app: opening the Trove on a disk image while the installed one runs starts a second process,
/// and two of them would write the same `history.json` over each other. The copy opened last stays
/// (docs/adr/distribution.md).
@MainActor
enum RunningCopies {
    /// How long the others get to quit on their own. One with an alert open doesn't, and is ended: its
    /// history on disk stays whole, short of the changes `HistoryWriter` was still gathering into a write.
    private static let patience: TimeInterval = 5

    /// The copies opened before this one. Outside an app bundle (`swift run`, tests) there are none: a
    /// development build never quits the installed Trove.
    static func openedEarlier() -> [NSRunningApplication] {
        guard Bundle.main.bundleURL.pathExtension == "app", let identifier = Bundle.main.bundleIdentifier else { return [] }
        let ours = Launch(of: getpid())
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter { copy in
            guard copy.processIdentifier != getpid() else { return false }
            // One that can't be placed counts as earlier: gone, it is nothing to wait for; alive, it must quit.
            guard let ours, let theirs = Launch(of: copy.processIdentifier) else { return true }
            return theirs < ours
        }
    }

    /// Asks the copies opened before this one to quit, saving as they do, and returns once they are gone.
    /// False if one is still there after all: this copy must then not go on. Call it before this copy reads
    /// the history. It blocks the main thread for that moment on purpose: there is nothing to show yet, and
    /// nothing here may run beside them.
    static func quitEarlier() -> Bool {
        let others = openedEarlier()
        guard !others.isEmpty else { return true }
        Log.install.notice("quitting \(others.count, privacy: .public) copy(ies) of Trove opened earlier")
        others.forEach { $0.terminate() }
        waitUntilGone(others, for: patience)
        let stuck = others.filter(isRunning)
        guard !stuck.isEmpty else { return true }
        Log.install.error("ending \(stuck.count, privacy: .public) copy(ies) of Trove that didn't quit")
        stuck.forEach { $0.forceTerminate() }
        waitUntilGone(stuck, for: patience)
        let gone = !stuck.contains(where: isRunning)
        if !gone { Log.install.error("a copy of Trove opened earlier can't be ended; this one gives way") }
        return gone
    }

    /// When a copy was started, on the kernel's own clock: `launchDate` is missing for a process Launch
    /// Services didn't start, and goes wrong when the system clock is set back. Two started at the same
    /// moment still compare one way, so exactly one stays.
    struct Launch: Comparable {
        let start: UInt64
        let pid: pid_t

        init(start: UInt64, pid: pid_t) {
            self.start = start
            self.pid = pid
        }

        /// Nil when the kernel has nothing on it: the process is gone.
        init?(of pid: pid_t) {
            var usage = rusage_info_v0()
            let status = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V0, $0) }
            }
            guard status == 0 else { return nil }
            self.init(start: usage.ri_proc_start_abstime, pid: pid)
        }

        static func < (a: Launch, b: Launch) -> Bool {
            (a.start, a.pid) < (b.start, b.pid)
        }
    }

    private static func waitUntilGone(_ copies: [NSRunningApplication], for limit: TimeInterval) {
        let deadline = Date().addingTimeInterval(limit)
        while copies.contains(where: isRunning), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
    }

    /// Asked of the kernel: `isTerminated` only changes as the main run loop turns, and it is held here.
    private static func isRunning(_ copy: NSRunningApplication) -> Bool {
        kill(copy.processIdentifier, 0) == 0
    }
}
