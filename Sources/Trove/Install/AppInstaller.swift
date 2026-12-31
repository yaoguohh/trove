import AppKit

/// Puts a Trove opened from a disk image into the Applications folder (docs/adr/distribution.md).
///
/// Dragging it there is Finder's copy, which refuses while the installed Trove runs, and Trove has no
/// Dock icon to quit it from. Opened instead, the new copy does it itself: the running one quits, the new
/// one takes its place and opens.
enum AppInstaller {
    static let applicationsCopy = URL(fileURLWithPath: "/Applications/Trove.app", isDirectory: true)

    /// Whether the copy at `bundle` runs from where it can't stay: a disk image, or the read-only place
    /// macOS runs a freshly downloaded app from until Finder has moved it (App Translocation). Any other
    /// folder is the user's choice.
    static func needsInstalling(_ bundle: URL) -> Bool {
        guard bundle.pathExtension == "app" else { return false }
        // The mount's own flag: Foundation's `volumeIsReadOnly` says no for the sealed system volume, which is.
        var volume = statfs()
        return statfs(bundle.path, &volume) == 0 && volume.f_flags & UInt32(MNT_RDONLY) != 0
    }

    /// What is at a place Trove would be installed to.
    enum Occupant: Equatable {
        case nothing
        case trove(version: String)
        /// Something else by the same name: another app called Trove, or a folder. Never replaced.
        case other
    }

    static func occupant(of url: URL, identifier: String = AppInfo.bundleIdentifier) -> Occupant {
        guard FileManager.default.fileExists(atPath: url.path) else { return .nothing }
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == identifier else { return .other }
        return .trove(version: info?["CFBundleShortVersionString"] as? String ?? "?")
    }

    enum InstallError: Error {
        /// `Occupant.other` is where Trove would go.
        case nameTaken
    }

    /// Copies the app at `source` to `destination`, replacing the Trove there. The copy is made whole beside
    /// it first, so a failure on the way leaves the old one as it was.
    static func install(_ source: URL, to destination: URL, identifier: String = AppInfo.bundleIdentifier) throws {
        let files = FileManager.default
        let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
        defer { try? files.removeItem(at: staging) }
        let copy = staging.appendingPathComponent(destination.lastPathComponent, isDirectory: true)
        try files.copyItem(at: source, to: copy)
        clearQuarantine(copy)
        switch occupant(of: destination, identifier: identifier) {
        case .nothing: try files.moveItem(at: copy, to: destination)
        case .trove: _ = try files.replaceItemAt(destination, withItemAt: copy, options: .usingNewMetadataOnly)
        case .other: throw InstallError.nameTaken
        }
    }

    /// Opens the app at `url` as a process of its own, though this one has the same bundle identifier.
    @MainActor
    static func open(_ url: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    /// The user has already let this very app through Gatekeeper to get here. Left on the copy, the mark
    /// would ask again and keep it running from a read-only place, where Sparkle can't update it.
    private static func clearQuarantine(_ app: URL) {
        let inside = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for url in [app] + inside {
            removexattr(url.path, "com.apple.quarantine", XATTR_NOFOLLOW)
        }
    }
}
