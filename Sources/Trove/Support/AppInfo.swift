import Foundation

/// Facts about the running build, read from the bundle once instead of re-spelled at each use site.
/// Under `swift run` / `swift test` there is no app bundle, so each falls back to a development value.
enum AppInfo {
    static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "io.github.yaoguohh.trove"

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// The language Trove's own text is in: the user's first language the app ships strings for.
    /// Formatters and borrowed strings (PermissionFlow's) follow it, so one screen never mixes two.
    static var language: String {
        Bundle.main.preferredLocalizations.first ?? "en"
    }
}
