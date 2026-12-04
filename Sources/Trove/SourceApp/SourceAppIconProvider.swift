import AppKit
import SwiftUI

@MainActor
enum SourceAppIconProvider {
    private static var iconCache: [String: NSImage?] = [:]
    private static var paletteCache: [String: [Color]] = [:]

    // Keys are bundle identifiers, so these stay in the tens in practice; the cap is a
    // hard ceiling against pathological growth from many transient unbundled sources.
    private static let cacheEntryLimit = 256

    /// Drop half the entries past the cap rather than everything, so hitting the limit costs a few
    /// re-decodes instead of a full re-decode of every visible card's icon.
    private static func evictIfNeeded() {
        if iconCache.count > cacheEntryLimit {
            for key in Array(iconCache.keys.prefix(cacheEntryLimit / 2)) { iconCache[key] = nil }
        }
        if paletteCache.count > cacheEntryLimit {
            for key in Array(paletteCache.keys.prefix(cacheEntryLimit / 2)) { paletteCache[key] = nil }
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

    /// The source app's color: the strongest hue of its icon, else `fallback` (its identity hue). Not the
    /// accent (`Theme.accent`); a link card without a site icon tints its placeholder with it.
    static func sourceColor(for item: Clip, fallback: Color) -> Color {
        sourcePalette(for: item, fallback: fallback).first ?? fallback
    }

    private static func sourcePalette(for item: Clip, fallback: Color) -> [Color] {
        let key = cacheKey(for: item)
        if let cached = paletteCache[key] {
            return cached
        }

        guard let icon = icon(for: item) else {
            return [fallback]
        }

        let colors = dominantPalette(in: icon)
        let palette = colors.isEmpty ? [fallback] : colors.map { Color(nsColor: $0) }
        evictIfNeeded()
        paletteCache[key] = palette
        return palette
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

    private static func dominantPalette(in image: NSImage) -> [NSColor] {
        let sampleSize = NSSize(width: 26, height: 26)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(sampleSize.width),
            pixelsHigh: Int(sampleSize.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return []
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(origin: .zero, size: sampleSize), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        var buckets = Array(repeating: ColorBucket(), count: 12)

        for x in 0..<bitmap.pixelsWide {
            for y in 0..<bitmap.pixelsHigh {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let alpha = color.alphaComponent
                let saturation = max(color.redComponent, color.greenComponent, color.blueComponent) - min(color.redComponent, color.greenComponent, color.blueComponent)
                let brightness = max(color.redComponent, color.greenComponent, color.blueComponent)
                guard alpha > 0.20, saturation > 0.16, brightness > 0.18, brightness < 0.96 else { continue }

                let hsb = color.hsb
                let bucketIndex = min(buckets.count - 1, max(0, Int((hsb.hue * CGFloat(buckets.count)).rounded(.down))))
                let pixelWeight = alpha * max(0.20, hsb.saturation) * max(0.28, hsb.brightness)
                buckets[bucketIndex].add(color: color, weight: pixelWeight)
            }
        }

        let rankedColors = buckets
            .filter { $0.weight > 0.05 }
            .sorted { $0.weight > $1.weight }
            .compactMap(\.color)

        var selected: [NSColor] = []
        for color in rankedColors {
            guard selected.allSatisfy({ color.hueDistance(from: $0) > 0.08 }) else { continue }
            selected.append(normalized(color))
            if selected.count == 3 { break }
        }

        if selected.count == 1, let companion = rankedColors.first(where: { selected[0].hueDistance(from: $0) > 0.05 }) {
            selected.append(normalized(companion))
        }

        return selected
    }

    private static func normalized(_ color: NSColor) -> NSColor {
        guard let deviceColor = color.usingColorSpace(.deviceRGB) else { return color }
        let hsb = deviceColor.hsb
        return NSColor(
            calibratedHue: hsb.hue,
            saturation: min(0.88, max(0.46, hsb.saturation)),
            brightness: min(0.82, max(0.42, hsb.brightness)),
            alpha: 1
        )
    }
}

private struct ColorBucket {
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var weight: CGFloat = 0

    mutating func add(color: NSColor, weight: CGFloat) {
        red += color.redComponent * weight
        green += color.greenComponent * weight
        blue += color.blueComponent * weight
        self.weight += weight
    }

    var color: NSColor? {
        guard weight > 0 else { return nil }
        return NSColor(deviceRed: red / weight, green: green / weight, blue: blue / weight, alpha: 1)
    }
}

private extension NSColor {
    /// Hue, saturation and brightness (an RGB-compatible color is required).
    var hsb: (hue: CGFloat, saturation: CGFloat, brightness: CGFloat) {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return (hue, saturation, brightness)
    }

    func hueDistance(from other: NSColor) -> CGFloat {
        guard let lhs = usingColorSpace(.deviceRGB), let rhs = other.usingColorSpace(.deviceRGB) else {
            return 1
        }
        let distance = abs(lhs.hsb.hue - rhs.hsb.hue)
        return min(distance, 1 - distance)
    }
}
