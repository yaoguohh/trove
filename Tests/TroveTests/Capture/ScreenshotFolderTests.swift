import Foundation
import Testing
@testable import Trove

/// Saves `data` the way macOS saves a screenshot: under a hidden name first, marked, then renamed.
func saveScreenshot(_ data: Data, as name: String, in folder: URL) throws {
    let hidden = folder.appendingPathComponent(".\(name)")
    try data.write(to: hidden)
    let mark = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
    let result = mark.withUnsafeBytes { setxattr(hidden.path, ScreenshotFolder.markAttribute, $0.baseAddress, $0.count, 0, 0) }
    try #require(result == 0)
    try FileManager.default.moveItem(at: hidden, to: folder.appendingPathComponent(name))
}

@MainActor
struct ScreenshotFolderTests {
    private let folder = makeTempDirectory()
    private let png = makePNG(width: 4, height: 4)
    private let longAgo = Date.distantPast

    private func names(since: Date = .distantPast) throws -> [String] {
        try ScreenshotFolder.screenshots(in: folder, since: since).map(\.name)
    }

    @Test func onlyMarkedImagesAreScreenshots() throws {
        try saveScreenshot(png, as: "shot.png", in: folder)
        try png.write(to: folder.appendingPathComponent("photo.png"))
        // A screen recording has the same mark.
        try saveScreenshot(Data("movie".utf8), as: "recording.mov", in: folder)
        #expect(try names() == ["shot.png"])
    }

    @Test func screenshotsFromBeforeAreLeftAlone() throws {
        try saveScreenshot(png, as: "before.png", in: folder)
        #expect(try names(since: Date().addingTimeInterval(1)).isEmpty)
    }

    private func shot(_ name: String, _ id: UInt64, at createdAt: Date = .distantPast) -> ScreenshotFolder.Screenshot {
        .init(name: name, identity: .init(fileID: id, createdAt: createdAt))
    }

    @Test func eachScreenshotIsTakenOnce() {
        var taken = ScreenshotFolder.Taken()
        #expect(taken.new(in: [shot("a.png", 1), shot("b.png", 2)]) == [shot("a.png", 1), shot("b.png", 2)])
        // One renamed, one edited in place (its file replaced), one new.
        #expect(taken.new(in: [shot("renamed.png", 1), shot("b.png", 7), shot("c.png", 3)]) == [shot("c.png", 3)])
        // Moved out, then back.
        #expect(taken.new(in: []).isEmpty)
        #expect(taken.new(in: [shot("renamed.png", 1), shot("b.png", 7)]).isEmpty)
        // Another screenshot may take a name that is free again.
        #expect(taken.new(in: [shot("c.png", 9)]) == [shot("c.png", 9)])
        // So may a new one get a deleted one's file ID.
        let later = shot("d.png", 9, at: Date())
        #expect(taken.new(in: [later]) == [later])
    }

    @Test func oneThatCouldNotBeReadIsNewAgain() {
        var taken = ScreenshotFolder.Taken()
        _ = taken.new(in: [shot("a.png", 1), shot("b.png", 2)])
        taken.forget(shot("a.png", 1))
        #expect(taken.new(in: [shot("renamed.png", 1), shot("b.png", 2)]) == [shot("renamed.png", 1)])

        // Another look already saw the new name before the read of the old one failed.
        _ = taken.new(in: [shot("again.png", 1), shot("b.png", 2)])
        taken.forget(shot("renamed.png", 1))
        #expect(taken.new(in: [shot("again.png", 1), shot("b.png", 2)]) == [shot("again.png", 1)])
        // Or saw the file that replaced it under the same name.
        _ = taken.new(in: [shot("again.png", 1), shot("b.png", 5)])
        taken.forget(shot("b.png", 2))
        #expect(taken.new(in: [shot("again.png", 1), shot("b.png", 5)]) == [shot("b.png", 5)])
    }

    @Test func onlyTheFileThatWasFoundIsRead() throws {
        try saveScreenshot(png, as: "shot.png", in: folder)
        let found = try #require(try ScreenshotFolder.screenshots(in: folder, since: longAgo).first)
        #expect(ScreenshotFolder.contents(of: found, in: folder) == .data(png))

        try FileManager.default.moveItem(at: folder.appendingPathComponent("shot.png"), to: folder.appendingPathComponent("kept.png"))
        #expect(ScreenshotFolder.contents(of: found, in: folder) == .moved)
        // Another file under its name by now.
        let other = folder.appendingPathComponent("shot.png")
        try Data("private".utf8).write(to: other)
        #expect(ScreenshotFolder.contents(of: found, in: folder) == .moved)
        // Not even when the look mistook that file for the screenshot.
        let otherID = try #require(try FileManager.default.attributesOfItem(atPath: other.path)[.systemFileNumber] as? UInt64)
        #expect(ScreenshotFolder.contents(of: shot("shot.png", otherID), in: folder) == .moved)
    }

    @Test func aFolderOffLimitsIsToldFromAMissingOne() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        let denied = #expect(throws: (any Error).self) { try names() }
        #expect(ScreenshotFolder.isAccessDenied(try #require(denied)))

        let missing = #expect(throws: (any Error).self) {
            try ScreenshotFolder.screenshots(in: makeTempDirectory().appendingPathComponent("gone"), since: longAgo)
        }
        #expect(!ScreenshotFolder.isAccessDenied(try #require(missing)))
    }

    @Test func theFolderIsTheOneChosenForScreenshots() {
        let domain = "TroveTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        #expect(ScreenshotFolder.location(in: defaults).path == home + "/Desktop")
        defaults.set("~/Pictures/Shots", forKey: "location")
        #expect(ScreenshotFolder.location(in: defaults).path == home + "/Pictures/Shots")
        // macOS 27's own key for screenshots goes first.
        defaults.set("/tmp/shots", forKey: "location-screenshot")
        #expect(ScreenshotFolder.location(in: defaults).path == "/tmp/shots")
    }

    @Test func onlyChangesInTheFolderItselfCount() {
        #expect(FolderEvents.covers("/Users/a/Desktop/", folder: "/Users/a/Desktop"))
        #expect(!FolderEvents.covers("/Users/a/Desktop/project/", folder: "/Users/a/Desktop"))
        #expect(!FolderEvents.covers("/Users/a/Desk", folder: "/Users/a/Desktop"))
        // The system dropped the details and names a folder above.
        #expect(FolderEvents.covers("/Users/a/", folder: "/Users/a/Desktop"))
    }
}
