import AppKit
import SwiftUI

/// The pin on a pinned card's meta row: `pin.fill` turned 45°, laid out by its visible edges
/// (docs/DESIGN.md "对齐"). Turned about its frame's center, the glyph's ink ends up 1–1.3pt above that
/// center, so the turned symbol sat high on the row. It is rendered once per size, trimmed to its ink,
/// and the row centers that on the name's capitals.
struct PinMark: View {
    /// The symbol's point size: the card's detail size.
    let size: CGFloat

    var body: some View {
        Image(nsImage: Self.image(size: size))
            .renderingMode(.template)
    }

    /// Pixels per point of the rendered image: twice a Retina display's, so it is only ever scaled down.
    static let scale: CGFloat = 4

    @MainActor private static var images: [CGFloat: NSImage] = [:]

    /// The turned symbol, cut to the pixels it covers; a template, so the view's foreground style colors
    /// it.
    @MainActor static func image(size: CGFloat) -> NSImage {
        if let image = images[size] { return image }
        let image = makeImage(size: size)
        images[size] = image
        return image
    }

    @MainActor private static func makeImage(size: CGFloat) -> NSImage {
        // The symbol exactly as SwiftUI draws and turns it, with room around it for the turned corners.
        let renderer = ImageRenderer(content: Image(systemName: "pin.fill")
            .font(.system(size: size, weight: .semibold))
            .rotationEffect(.degrees(45))
            .foregroundStyle(.black)
            .padding(size / 2))
        renderer.scale = scale
        guard let rendered = renderer.cgImage, let ink = inkBounds(of: rendered),
              let trimmed = rendered.cropping(to: ink) else { return NSImage() }
        let image = NSImage(cgImage: trimmed, size: NSSize(width: ink.width / scale, height: ink.height / scale))
        image.isTemplate = true
        return image
    }

    /// The pixels with any coverage, so the cut keeps the edges' antialiasing.
    private static func inkBounds(of image: CGImage) -> CGRect? {
        let bitmap = NSBitmapImageRep(cgImage: image)
        var minX = bitmap.pixelsWide, maxX = -1, minY = bitmap.pixelsHigh, maxY = -1
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        // Both run from the top-left, as `cropping(to:)` counts.
        return CGRect(x: minX, y: minY, width: maxX + 1 - minX, height: maxY + 1 - minY)
    }
}
