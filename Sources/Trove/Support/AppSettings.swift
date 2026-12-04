import Foundation

/// Every user preference, persisted in `UserDefaults` under the keys below. Views bind to the
/// published properties directly, so a setting has exactly one in-memory value. Not whether Trove opens
/// at login: the system keeps that (`LoginItem`, ADR 0026).
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    enum Key {
        static let shortcut = "Trove.showPanelShortcut"
        static let linkPreviews = "Trove.linkMetadataAutoFetch"
        static let runInBackground = "Trove.runInBackground"
        /// No UI: `defaults write io.github.yaoguohh.trove Trove.maxItems 1000`.
        static let maxItems = "Trove.maxItems"
        static let welcomeSeen = "Trove.welcomeSeen"
        static let defaultPinboardSeeded = "Trove.defaultPinboardSeeded"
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

    /// Menu-bar only (no Dock icon). On by default, like other menu-bar utilities.
    @Published var runInBackground: Bool {
        didSet { defaults.set(runInBackground, forKey: Key.runInBackground) }
    }

    /// History cap, read once at launch.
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

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortcut = defaults.data(forKey: Key.shortcut)
            .flatMap { try? JSONDecoder().decode(HotKeyShortcut.self, from: $0) }
            ?? .defaultShowPanel
        linkPreviews = defaults.bool(forKey: Key.linkPreviews)
        runInBackground = defaults.object(forKey: Key.runInBackground) as? Bool ?? true
        let configured = defaults.integer(forKey: Key.maxItems)
        maxItems = configured == 0
            ? Self.defaultMaxItems
            : min(Self.maxItemsRange.upperBound, max(Self.maxItemsRange.lowerBound, configured))
    }
}
