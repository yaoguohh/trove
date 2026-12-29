import Foundation

/// Every user preference, persisted in `UserDefaults` under the keys below. Views bind to the
/// published properties directly, so a setting has exactly one in-memory value. Not whether Trove opens
/// at login: the system keeps that (`LoginItem`, docs/adr/menu-bar-and-settings.md).
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    enum Key {
        static let shortcut = "Trove.showPanelShortcut"
        static let linkPreviews = "Trove.linkMetadataAutoFetch"
        static let showsDockIcon = "Trove.showsDockIcon"
        static let recordsScreenshotFiles = "Trove.recordsScreenshotFiles"
        /// No UI: `defaults write io.github.yaoguohh.trove Trove.maxItems 1000`.
        static let maxItems = "Trove.maxItems"
        static let welcomeSeen = "Trove.welcomeSeen"
        static let defaultPinboardSeeded = "Trove.defaultPinboardSeeded"
        static let firstCardEchoPending = "Trove.firstCardEchoPending"
    }

    static let defaultMaxItems = 500
    static let maxItemsRange = 50...5000

    /// The global hotkey that summons the panel.
    @Published var shortcut: HotKeyShortcut {
        didSet {
            if let data = try? JSONEncoder().encode(shortcut) {
                defaults.set(data, forKey: Key.shortcut)
            }
        }
    }

    /// Whether link cards may fetch the page title and favicon (see `LinkMetadataProvider`).
    @Published var linkPreviews: Bool {
        didSet { defaults.set(linkPreviews, forKey: Key.linkPreviews) }
    }

    /// Whether Trove shows an icon in the Dock as well. Off by default: it lives in the menu bar, like other
    /// menu-bar utilities (docs/adr/menu-bar-and-settings.md).
    @Published var showsDockIcon: Bool {
        didSet { defaults.set(showsDockIcon, forKey: Key.showsDockIcon) }
    }

    /// Whether screenshots saved as files join the history (`ScreenshotWatcher`). Off by default: it needs
    /// the user to let Trove into the folder they are saved to (docs/adr/capture-and-storage.md).
    @Published var recordsScreenshotFiles: Bool {
        didSet { defaults.set(recordsScreenshotFiles, forKey: Key.recordsScreenshotFiles) }
    }

    /// History cap: how many clips the plain history keeps, pinned ones and those in a pinboard aside
    /// (docs/adr/history-and-pinboards.md). Read once at launch.
    let maxItems: Int

    /// Whether the welcome window has been shown once; it opens on its own only before that.
    var welcomeSeen: Bool {
        get { defaults.bool(forKey: Key.welcomeSeen) }
        set { defaults.set(newValue, forKey: Key.welcomeSeen) }
    }

    /// Whether this install's one-time default pinboard has been dealt with: made on a fresh install, or
    /// skipped for one that already had history or pinboards (`ClipStore.seedDefaultPinboard`).
    var defaultPinboardSeeded: Bool {
        get { defaults.bool(forKey: Key.defaultPinboardSeeded) }
        set { defaults.set(newValue, forKey: Key.defaultPinboardSeeded) }
    }

    /// Set on a fresh install when the welcome first opens; the first show of the panel with a card in it
    /// points that card out once (`CardEcho`) and clears it. It holds nothing about the clip.
    var firstCardEchoPending: Bool {
        get { defaults.bool(forKey: Key.firstCardEchoPending) }
        set { defaults.set(newValue, forKey: Key.firstCardEchoPending) }
    }

    private let defaults: UserDefaults

    /// Versions up to 1.5.1 kept the same choice the other way round, as "Run in Background" (on: no Dock
    /// icon). Its value moves to `showsDockIcon`, inverted, once; then the old key goes. A value already
    /// under the new key wins. TODO(v1.7): remove, with the old key's name.
    private static func migrateRunInBackground(in defaults: UserDefaults) {
        let runInBackground = "Trove.runInBackground"
        guard let value = defaults.object(forKey: runInBackground) as? Bool else { return }
        if defaults.object(forKey: Key.showsDockIcon) == nil {
            defaults.set(!value, forKey: Key.showsDockIcon)
        }
        defaults.removeObject(forKey: runInBackground)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortcut = defaults.data(forKey: Key.shortcut)
            .flatMap { try? JSONDecoder().decode(HotKeyShortcut.self, from: $0) }
            ?? .defaultShowPanel
        linkPreviews = defaults.bool(forKey: Key.linkPreviews)
        Self.migrateRunInBackground(in: defaults)
        showsDockIcon = defaults.bool(forKey: Key.showsDockIcon)
        recordsScreenshotFiles = defaults.bool(forKey: Key.recordsScreenshotFiles)
        let configured = defaults.integer(forKey: Key.maxItems)
        maxItems = configured == 0
            ? Self.defaultMaxItems
            : min(Self.maxItemsRange.upperBound, max(Self.maxItemsRange.lowerBound, configured))
    }
}
