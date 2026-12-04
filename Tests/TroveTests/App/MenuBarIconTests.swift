import AppKit
import Testing
@testable import Trove

/// The menu-bar icon is a template image the menu bar inks itself; a new version adds a dot at its top
/// right. Drawn in memory at 2x.
@MainActor
struct MenuBarIconTests {
    /// The image's alpha at a point, top-left origin, in points.
    private func alpha(_ image: NSImage, at point: CGPoint) -> CGFloat {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 36, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: CGRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.colorAt(x: Int(point.x * 2), y: Int(point.y * 2))?.alphaComponent ?? 0
    }

    @Test func isATemplateOfTheMenuBarsSize() {
        let image = MenuBarIcon.image(updateWaiting: false)
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: MenuBarIcon.size, height: MenuBarIcon.size))
        #expect(image.accessibilityDescription == "Trove")
    }

    @Test func aNewVersionAddsTheDot() {
        // In the dot, right of the card's outline (the dot overlaps the card's top right corner).
        let point = CGPoint(x: MenuBarIcon.dot.maxX - 0.4, y: MenuBarIcon.size - MenuBarIcon.dot.midY)
        #expect(alpha(MenuBarIcon.image(updateWaiting: true), at: point) > 0.9)
        #expect(alpha(MenuBarIcon.image(updateWaiting: false), at: point) < 0.1)
    }
}
