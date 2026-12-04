import AppKit
import Testing
@testable import Trove

/// Where Return sends a clip: the toolbar says it and the paste does it, from `PasteDestination.resolve`.
@MainActor
struct PasteDestinationTests {
    /// A target that is a live app: Finder, which always runs. (The test process is no app: its
    /// `NSRunningApplication.current` reads as terminated.)
    private func liveTarget(capturedAt: Date = Date()) throws -> PasteTargetSnapshot {
        let finder = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first)
        return PasteTargetSnapshot(application: finder, processIdentifier: finder.processIdentifier, localizedName: "Finder", focusedElement: nil, capturedAt: capturedAt)
    }

    @Test func withoutAccessibilityOnlyCopies() throws {
        guard case .clipboardOnly = PasteDestination.resolve(trusted: false, target: try liveTarget()) else {
            Issue.record("expected clipboardOnly"); return
        }
        guard case .clipboardOnly = PasteDestination.resolve(trusted: false, target: nil) else {
            Issue.record("expected clipboardOnly"); return
        }
    }

    @Test func withNoAppToPasteIntoCopies() {
        guard case .clipboard = PasteDestination.resolve(trusted: true, target: nil) else {
            Issue.record("expected clipboard"); return
        }
    }

    @Test func aLiveTargetGetsThePasteHoweverOld() throws {
        // Past the 90 seconds its focused element is trusted for: still the app the paste goes to.
        let old = try liveTarget(capturedAt: Date().addingTimeInterval(-600))
        guard case .app(let target) = PasteDestination.resolve(trusted: true, target: old) else {
            Issue.record("expected app"); return
        }
        #expect(target.localizedName == "Finder")
        #expect(!target.isFresh)
    }

    @Test func anotherAppIsNotTrove() throws {
        #expect(!PasteTargetSnapshot.isTrove(try liveTarget().application))
    }
}
