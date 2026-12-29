import Foundation
import Testing
@testable import Trove

/// The watcher on real folders of its own, with a preferences domain of its own naming them.
@MainActor
final class ScreenshotWatcherTests {
    private let domain = "TroveTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let folder = makeTempDirectory()
    private let store: ClipStore
    private let watcher: ScreenshotWatcher

    init() {
        defaults = UserDefaults(suiteName: domain)!
        defaults.set(folder.path, forKey: "location-screenshot")
        store = makeTempStore().0
        watcher = ScreenshotWatcher(store: store, preferencesDomain: domain, retryDelay: 0.2)
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: domain)
    }

    private func wait(until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }

    /// Longer than a change takes to be reported and read.
    private func settle() async throws {
        try await Task.sleep(for: .seconds(1))
    }

    @Test func aScreenshotSavedAsAFileJoinsTheHistory() async throws {
        try saveScreenshot(makePNG(width: 3, height: 3), as: "before.png", in: folder)
        watcher.start()
        try await settle()
        #expect(store.items.isEmpty)

        let png = makePNG(width: 8, height: 8)
        try saveScreenshot(png, as: "shot.png", in: folder)
        try await wait { !store.items.isEmpty }
        let clip = try #require(store.items.first)
        #expect(clip.kind == .image)
        #expect(clip.contentHash == Clip.hash(png))
        #expect(clip.sourceBundleIdentifier == "com.apple.screenshot.launcher")
        // The file stays, and a clip deleted from the history doesn't come back when its file is renamed, or
        // moved out and back.
        store.delete(clip)
        try FileManager.default.moveItem(at: folder.appendingPathComponent("shot.png"), to: folder.appendingPathComponent("kept.png"))
        try await settle()
        let elsewhere = makeTempDirectory().appendingPathComponent("kept.png")
        try FileManager.default.moveItem(at: folder.appendingPathComponent("kept.png"), to: elsewhere)
        try await settle()
        try FileManager.default.moveItem(at: elsewhere, to: folder.appendingPathComponent("kept.png"))
        try await settle()
        #expect(store.items.isEmpty)
        watcher.stop()
    }

    @Test func nothingIsTakenInOnceStopped() async throws {
        watcher.start()
        try await settle()
        watcher.stop()
        try saveScreenshot(makePNG(width: 8, height: 8), as: "paused.png", in: folder)
        try await settle()
        // Nor when it starts again.
        watcher.start()
        try await settle()
        #expect(store.items.isEmpty)
        watcher.stop()
    }

    @Test func itFollowsTheUserToAnotherFolder() async throws {
        watcher.start()
        try await settle()
        let other = makeTempDirectory()
        defaults.set(other.path, forKey: "location-screenshot")
        try await settle()
        try saveScreenshot(makePNG(width: 8, height: 8), as: "shot.png", in: other)
        try await wait { !store.items.isEmpty }
        #expect(store.items.count == 1)
        watcher.stop()
    }

    @Test func itWaitsForAFolderThatIsNotThereYet() async throws {
        let later = folder.appendingPathComponent("later", isDirectory: true)
        defaults.set(later.path, forKey: "location-screenshot")
        watcher.start()
        try await settle()
        #expect(!watcher.accessDenied)
        try FileManager.default.createDirectory(at: later, withIntermediateDirectories: true)
        try await settle()
        try saveScreenshot(makePNG(width: 8, height: 8), as: "shot.png", in: later)
        try await wait { !store.items.isEmpty }
        #expect(store.items.count == 1)
        watcher.stop()
    }

    @Test func aFolderOffLimitsStopsItAndSaysSo() async throws {
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        var reported = false
        watcher.onAccessDenied = { reported = true }
        watcher.start()
        try await wait { reported }
        #expect(reported)
        #expect(watcher.accessDenied)
        watcher.acknowledgeAccessDenied()
        #expect(!watcher.accessDenied)
    }
}
