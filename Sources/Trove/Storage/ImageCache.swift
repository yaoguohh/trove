import AppKit

/// Decoded-image caches keyed by file path, so SwiftUI bodies don't re-read and re-decode the same
/// PNG on every render (hover/selection animations re-evaluate bodies constantly).
///
/// Two tiers of pictures, because they have different lifetimes, and the site icons:
/// - `thumbnails` backs the cards. Thumbnails are small (`ImageFiles.thumbnailMaxPixelSize`), so even a full strip
///   of image cards decodes to a few MB; this tier survives hide/show so re-summoning is instant.
/// - `fullImages` backs the peek bubble, the inspector and drag-out. A single 4K screenshot
///   decodes to 33 MB, so this tier is purged whenever the panel hides — the footprint of a
///   background clipboard manager should not include every screenshot the user looked at.
/// - `favicons` backs the link cards' site icons, each with how it is drawn (`Favicon`); it survives
///   hide/show like the thumbnails.
///
/// All have cost limits: without one an NSCache only evicts under system memory pressure, so
/// decoded bitmaps would accumulate unbounded. Each entry is charged its approximate RGBA size
/// (Apple: a 0-cost entry never counts against totalCostLimit).
@MainActor
enum ImageCache {
    private static let thumbnails: NSCache<NSString, NSImage> = makeCache(megabytes: 24)
    private static let fullImages: NSCache<NSString, NSImage> = makeCache(megabytes: 48)
    private static let favicons: NSCache<NSString, Favicon> = makeCache(megabytes: 4)

    /// The card-sized rendition: the item's thumbnail, else (a failed thumbnail, or an image kept by
    /// v1.1.x, before thumbnails existed) the original.
    static func thumbnail(for item: Clip, in files: ClipFiles) -> NSImage? {
        if let url = files.thumbnailURL(for: item) {
            return cached(url, in: thumbnails)
        }
        return image(for: item, in: files)
    }

    /// The full-resolution image (peek, inspector, drag-out).
    static func image(for item: Clip, in files: ClipFiles) -> NSImage? {
        files.imageURL(for: item).flatMap { cached($0, in: fullImages) }
    }

    /// A link's site icon, with how a card draws it (`Favicon.Look`), read off its pixels once. Kept like
    /// the thumbnails, so it survives hide/show instead of being decoded and read again on every summon.
    static func favicon(at url: URL) -> Favicon? {
        let key = url.path as NSString
        if let cached = favicons.object(forKey: key) {
            return cached
        }
        guard let image = NSImage(contentsOf: url) else { return nil }
        let favicon = Favicon(image: image)
        favicons.setObject(favicon, forKey: key, cost: estimatedCost(of: image))
        return favicon
    }

    /// Drop every full-size decode. Called when the panel hides; thumbnails stay.
    static func purgeFullImages() {
        fullImages.removeAllObjects()
    }

    private static func cached(_ url: URL, in cache: NSCache<NSString, NSImage>) -> NSImage? {
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: key, cost: estimatedCost(of: image))
        return image
    }

    private static func makeCache<Object: AnyObject>(megabytes: Int) -> NSCache<NSString, Object> {
        let cache = NSCache<NSString, Object>()
        cache.totalCostLimit = megabytes * 1024 * 1024
        return cache
    }

    private static func estimatedCost(of image: NSImage) -> Int {
        // Approximate the decoded RGBA footprint from the largest pixel representation.
        var maxPixels = 0
        for rep in image.representations {
            maxPixels = max(maxPixels, rep.pixelsWide * rep.pixelsHigh)
        }
        if maxPixels == 0 {
            maxPixels = max(0, Int(image.size.width * image.size.height))
        }
        return maxPixels * 4
    }
}

/// Sizing an image for display: aspect-preserving, never upscaled past 1:1, with a floor so a tiny
/// image doesn't become a sliver, and clamped back into the bounds.
enum ImageFit {
    static func size(of image: CGSize, within bounds: CGSize, atLeast floor: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0 else { return floor }
        let scale = min(bounds.width / image.width, bounds.height / image.height, 1)
        return CGSize(
            width: min(bounds.width, max(floor.width, image.width * scale)),
            height: min(bounds.height, max(floor.height, image.height * scale))
        )
    }
}
