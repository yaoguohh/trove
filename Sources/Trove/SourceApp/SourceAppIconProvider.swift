import AppKit

@MainActor
enum SourceAppIconProvider {
    private static var iconCache: [String: NSImage?] = [:]

    // Keys are bundle identifiers, so this stays in the tens in practice; the cap is a
    // hard ceiling against pathological growth from many transient unbundled sources.
    private static let cacheEntryLimit = 256

    /// Drop half the entries past the cap rather than everything, so hitting the limit costs a few
    /// re-decodes instead of a full re-decode of every visible card's icon.
    private static func evictIfNeeded() {
        if iconCache.count > cacheEntryLimit {
            for key in Array(iconCache.keys.prefix(cacheEntryLimit / 2)) { iconCache[key] = nil }
        }
    }

    static func icon(for item: Clip) -> NSImage? {
        let key = cacheKey(for: item)
        if let cached = iconCache[key] {
            return cached
        }

        let resolvedIcon: NSImage?
        if let path = item.sourceAppPath, FileManager.default.fileExists(atPath: path) {
            resolvedIcon = NSWorkspace.shared.icon(forFile: path)
        } else if let bundleIdentifier = item.sourceBundleIdentifier,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            resolvedIcon = NSWorkspace.shared.icon(forFile: url.path)
        } else if let runningApplication = NSWorkspace.shared.runningApplications.first(where: { application in
            application.localizedName == item.sourceApp
        }), let url = runningApplication.bundleURL {
            resolvedIcon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            resolvedIcon = nil
        }

        let preparedIcon = preparedForDisplay(resolvedIcon)
        evictIfNeeded()
        iconCache[key] = preparedIcon
        return preparedIcon
    }

    private static func cacheKey(for item: Clip) -> String {
        item.sourceBundleIdentifier ?? item.sourceAppPath ?? item.sourceApp
    }

    private static func preparedForDisplay(_ image: NSImage?) -> NSImage? {
        guard let image else { return nil }
        guard let copy = image.copy() as? NSImage else { return image }
        copy.size = NSSize(width: 256, height: 256)
        return copy
    }
}
