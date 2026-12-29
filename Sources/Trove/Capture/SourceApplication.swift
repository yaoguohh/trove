import AppKit

/// The app a clip is said to come from.
struct SourceApplication: Sendable {
    let name: String
    let bundleIdentifier: String?
    let path: String?

    /// The app in front: the one the user just copied in.
    @MainActor
    static var frontmost: SourceApplication {
        let application = NSWorkspace.shared.frontmostApplication
        return SourceApplication(
            name: application?.localizedName ?? "Unknown",
            bundleIdentifier: application?.bundleIdentifier,
            path: application?.bundleURL?.path
        )
    }

    /// macOS's own Screenshot app, for a screenshot saved as a file: it is saved seconds after it is taken,
    /// when another app may be in front.
    @MainActor
    static var screenshot: SourceApplication {
        let bundleIdentifier = "com.apple.screenshot.launcher"
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
        let name = url.flatMap(Bundle.init(url:))?.localizedInfoDictionary?["CFBundleDisplayName"] as? String
        return SourceApplication(name: name ?? "Screenshot", bundleIdentifier: bundleIdentifier, path: url?.path)
    }
}
