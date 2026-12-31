import Foundation
import Testing
@testable import Trove

/// Which of two running copies stays: the one opened last.
@MainActor
struct RunningCopiesTests {
    @Test func theCopyOpenedLastStays() {
        let old = RunningCopies.Launch(start: 1000, pid: 900)
        let new = RunningCopies.Launch(start: 2000, pid: 100)
        #expect(old < new)
        #expect(!(new < old))
    }

    // Both would quit the other otherwise, and none would be left.
    @Test func openedAtTheSameMomentExactlyOneStays() {
        let a = RunningCopies.Launch(start: 1000, pid: 100)
        let b = RunningCopies.Launch(start: 1000, pid: 101)
        #expect((a < b) != (b < a))
    }

    // Read from the kernel for any process of this user, however it was started; a copy never counts as
    // opened before itself.
    @Test func aProcessStartsAfterTheOneThatStartedIt() throws {
        let ours = try #require(RunningCopies.Launch(of: getpid()))
        let parent = try #require(RunningCopies.Launch(of: getppid()))
        #expect(parent < ours)
        #expect(!(ours < ours))
        #expect(RunningCopies.Launch(of: 999_999) == nil)
    }

    // A test process, like `swift run`, never quits the Trove installed on this machine.
    @Test func outsideAnAppBundleThereAreNoOthers() {
        #expect(RunningCopies.openedEarlier().isEmpty)
    }
}
