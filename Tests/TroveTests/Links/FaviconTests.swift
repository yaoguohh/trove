import AppKit
import Testing
@testable import Trove

/// How a card draws a site icon is read off its pixels: its own background when it is opaque to its edges,
/// the light plate when its mark is lost on the dark card, nothing otherwise.
@MainActor
struct FaviconTests {
    private func icon(_ draw: @escaping (CGRect) -> Void) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            draw(rect)
            return true
        }
    }

    @Test func anOpaqueSquareBringsItsOwnBackground() {
        for color in [NSColor.black, .white, .systemBlue] {
            let square = icon { rect in
                color.setFill()
                rect.fill()
            }
            #expect(Favicon(image: square).look == .ownBackground, "\(color)")
        }
    }

    /// An icon that comes already rounded is still its own background: the corners don't count.
    @Test func aRoundedSquareBringsItsOwnBackground() {
        let rounded = icon { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12).fill()
        }
        #expect(Favicon(image: rounded).look == .ownBackground)
    }

    @Test func aDarkMarkOnTransparencyGoesOnThePlate() {
        let mark = icon { rect in
            NSColor(white: 0.08, alpha: 1).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 8, dy: 8)).fill()
        }
        #expect(Favicon(image: mark).look == .onPlate)
    }

    @Test func aMarkThatShowsOnTheCardIsDrawnBare() {
        for color in [NSColor.white, .systemRed, .systemYellow] {
            let mark = icon { rect in
                color.setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: 8, dy: 8)).fill()
            }
            #expect(Favicon(image: mark).look == .bare, "\(color)")
        }
    }
}
