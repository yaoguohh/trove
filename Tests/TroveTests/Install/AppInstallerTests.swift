import Foundation
import Testing
@testable import Trove

/// Installing a Trove opened from a disk image, on made-up apps in a temporary folder: nothing in
/// /Applications is touched and nothing is opened.
struct AppInstallerTests {
    private let folder: URL

    init() throws {
        folder = try makeTempDirectory()
    }

    /// An app as the installer sees one: an Info.plist with its identifier and version, and a file inside.
    private func makeApp(_ path: String, version: String, file: String = "Old", identifier: String = AppInfo.bundleIdentifier) throws -> URL {
        let app = folder.appendingPathComponent(path, isDirectory: true)
        let macOS = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try NSDictionary(dictionary: ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version]).write(to: app.appendingPathComponent("Contents/Info.plist"))
        try Data().write(to: macOS.appendingPathComponent(file))
        return app
    }

    private func files(in app: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: app.appendingPathComponent("Contents/MacOS").path)
    }

    @Test func aFirstInstallCopiesTheApp() throws {
        let source = try makeApp("image/Trove.app", version: "2.0", file: "New")
        let destination = folder.appendingPathComponent("Trove.app", isDirectory: true)
        #expect(AppInstaller.occupant(of: destination) == .nothing)
        try AppInstaller.install(source, to: destination)
        #expect(AppInstaller.occupant(of: destination) == .trove(version: "2.0"))
        #expect(AppInstaller.occupant(of: source) == .trove(version: "2.0"))
    }

    // Replaced whole: a file only the old version had doesn't stay behind, which would break the signature.
    @Test func anUpdateLeavesNothingOfTheOldVersion() throws {
        let source = try makeApp("image/Trove.app", version: "2.0", file: "New")
        let destination = try makeApp("Trove.app", version: "1.0", file: "Old")
        try AppInstaller.install(source, to: destination)
        #expect(AppInstaller.occupant(of: destination) == .trove(version: "2.0"))
        #expect(try files(in: destination) == ["New"])
    }

    @Test func theCopyIsNotQuarantined() throws {
        let source = try makeApp("image/Trove.app", version: "2.0", file: "New")
        let mark = "com.apple.quarantine"
        for path in [source.path, source.appendingPathComponent("Contents/MacOS/New").path] {
            try #require(setxattr(path, mark, "0081;00000000;Test;", 19, 0, 0) == 0)
        }
        let destination = folder.appendingPathComponent("Trove.app", isDirectory: true)
        try AppInstaller.install(source, to: destination)
        #expect(getxattr(destination.path, mark, nil, 0, 0, 0) == -1)
        #expect(getxattr(destination.appendingPathComponent("Contents/MacOS/New").path, mark, nil, 0, 0, 0) == -1)
    }

    @Test func aFailedInstallLeavesTheOldVersion() throws {
        let destination = try makeApp("Trove.app", version: "1.0")
        #expect(throws: (any Error).self) {
            try AppInstaller.install(folder.appendingPathComponent("missing/Trove.app"), to: destination)
        }
        #expect(AppInstaller.occupant(of: destination) == .trove(version: "1.0"))
        #expect(try files(in: destination) == ["Old"])
    }

    // Another developer's app can be called Trove too; so can a folder.
    @Test func somethingElseByTheSameNameIsNeverReplaced() throws {
        let source = try makeApp("image/Trove.app", version: "2.0", file: "New")
        let stranger = try makeApp("Trove.app", version: "9.0", file: "Theirs", identifier: "com.example.trove")
        #expect(AppInstaller.occupant(of: stranger) == .other)
        #expect(throws: AppInstaller.InstallError.nameTaken) { try AppInstaller.install(source, to: stranger) }
        #expect(try files(in: stranger) == ["Theirs"])

        let plain = folder.appendingPathComponent("folder/Trove.app", isDirectory: true)
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        #expect(AppInstaller.occupant(of: plain) == .other)
        #expect(throws: AppInstaller.InstallError.nameTaken) { try AppInstaller.install(source, to: plain) }
    }

    // The system's own apps are on a read-only volume, as an app on a disk image is.
    @Test func onlyAnAppOnAReadOnlyVolumeNeedsInstalling() throws {
        #expect(AppInstaller.needsInstalling(URL(fileURLWithPath: "/System/Applications/Calculator.app")))
        #expect(!AppInstaller.needsInstalling(try makeApp("Trove.app", version: "1.0")))
        // `swift run`: the executable's folder, not an app.
        #expect(!AppInstaller.needsInstalling(URL(fileURLWithPath: "/System/Applications")))
    }

    @Test func theOfferSaysWhatItReplaces() {
        #expect(InstallAlert.detail(version: "2.0", installed: nil) == String(localized: "It opens by itself once installed.", bundle: .module))
        let update = InstallAlert.detail(version: "2.0", installed: "1.0")
        #expect(update.contains("1.0") && update.contains("2.0"))
    }
}
