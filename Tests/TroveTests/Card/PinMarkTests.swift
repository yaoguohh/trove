import AppKit
import Testing
@testable import Trove

/// The pin a pinned card shows: `pin.fill` turned 45°, its image trimmed to the ink, so the meta row
/// centers what is seen (docs/DESIGN.md "对齐"). Drawn in memory, not on screen.
@MainActor
struct PinMarkTests {
    /// The image drawn at 8× and where its ink is, in points, y down; and how much of the ink lies in the
    /// top-right and bottom-left quarters (the rising diagonal) and in the other two.
    private func ink(of image: NSImage) -> (box: CGRect, rising: Double, falling: Double) {
        let scale: CGFloat = 8
        let width = Int(image.size.width * scale), height = Int(image.size.height * scale)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        NSGraphicsContext.restoreGraphicsState()
        var minX = width, maxX = -1, minY = height, maxY = -1
        var rising = 0.0, falling = 0.0
        for y in 0..<height {
            for x in 0..<width {
                let alpha = Double(bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0)
                if (x < width / 2) == (y < height / 2) { falling += alpha } else { rising += alpha }
                guard alpha > 0.1 else { continue }
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        let box = CGRect(x: CGFloat(minX) / scale, y: CGFloat(minY) / scale, width: CGFloat(maxX + 1 - minX) / scale, height: CGFloat(maxY + 1 - minY) / scale)
        return (box, rising, falling)
    }

    // The detail sizes of the three card sizes, and one between.
    @Test(arguments: [Theme.FontSize.subheadline, Theme.FontSize.callout, Theme.FontSize.body])
    func itsImageEndsWhereTheInkDoes(size: CGFloat) {
        let image = PinMark.image(size: size)
        let (box, _, _) = ink(of: image)
        #expect(abs(box.minX) <= 0.25)
        #expect(abs(box.minY) <= 0.25)
        #expect(abs(box.maxX - image.size.width) <= 0.25)
        #expect(abs(box.maxY - image.size.height) <= 0.25)
        #expect(image.isTemplate)
    }

    // Turned 45° clockwise, as the pin always was: it lies along the rising diagonal.
    @Test func itLeansAlongTheRisingDiagonal() {
        let (_, rising, falling) = ink(of: PinMark.image(size: Theme.FontSize.subheadline))
        #expect(rising > falling * 2)
    }
}
