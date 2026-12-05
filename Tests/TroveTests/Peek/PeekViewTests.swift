import SwiftUI
import Testing
@testable import Trove

/// Deterministic, dependency-free regression guard for the peek bubble outline — the shape we
/// iterated on the most (seam, size, the Dock-style ogee tail). Asserts the *geometry* of the path
/// (tail at bottom-center, rounded top corners, tip reaching the bottom edge) rather than pixels, so
/// it's CI-safe and not environment-sensitive.
struct BubbleTailShapeGeometryTests {
    private let rect = CGRect(x: 0, y: 0, width: 200, height: 140)
    private func makePath(tailHeight: CGFloat = 8) -> Path {
        BubbleTailShape(tailHeight: tailHeight).path(in: rect)
    }

    @Test func fillsItsRectAndTheTailReachesTheBottom() {
        let bounds = makePath().boundingRect
        #expect(abs(bounds.width - 200) < 1)
        #expect(abs(bounds.maxY - 140) < 1)   // the tail tip reaches the bottom edge
        #expect(bounds.minY <= 1)             // body starts at the top edge
    }

    @Test func tailIsANarrowCenteredSpike() {
        let path = makePath()
        // Filled at the tail's center column, below the body's bottom edge (132)...
        #expect(path.contains(CGPoint(x: 100, y: 137)))
        // ...but empty off to the sides at that depth (a narrow tail, not a full-width bar).
        #expect(!path.contains(CGPoint(x: 150, y: 136)))
        #expect(!path.contains(CGPoint(x: 50, y: 136)))
    }

    @Test func topCornersAreRounded() {
        let path = makePath()
        // The extreme top corners are clipped by the 16pt corner radius...
        #expect(!path.contains(CGPoint(x: 1, y: 1)))
        #expect(!path.contains(CGPoint(x: 199, y: 1)))
        // ...while the body interior and the straight middle of the top edge are filled.
        #expect(path.contains(CGPoint(x: 100, y: 60)))
        #expect(path.contains(CGPoint(x: 100, y: 5)))
    }

    @Test func tailHeightSetsTheBodyBottom() {
        let path = makePath(tailHeight: 8)
        #expect(path.contains(CGPoint(x: 100, y: 130)))   // just inside the body bottom (132)
        #expect(!path.contains(CGPoint(x: 100, y: 141)))  // below the tip → outside
    }
}

/// The text bubble's height in whole lines of `PeekController.textLines`.
@MainActor
struct PeekBubbleSizeTests {
    private let files = ClipFiles(root: makeTempDirectory())
    private let chrome = PeekController.contentInset * 2 + PeekController.tailHeight

    private func contentHeight(lines: Int, maxContentH: CGFloat) -> CGFloat {
        let text = (1...lines).map { "Line \($0)" }.joined(separator: "\n")
        let item = Clip(text: text, sourceApp: "X")
        return PeekController.bubbleSize(for: item, files: files, maxContentW: 600, maxContentH: maxContentH).height - chrome
    }

    @Test func aShortClipIsAsTallAsItsLines() {
        #expect(contentHeight(lines: 3, maxContentH: 400) == 3 * PeekController.textLines.lineHeight)
    }

    /// Measured as drawn: the bubble is exactly as tall as SwiftUI sets the text at the bubble's width.
    @Test(arguments: [
        String(repeating: "上面发现的问题 needs a professional standard, or a plan? ", count: 6),
        String(repeating: "好的 👍🎉 ok 😀 ", count: 20),
        "abc\n\n",
    ])
    func isAsTallAsTheTextIsDrawn(text: String) {
        let item = Clip(text: text, sourceApp: "X")
        let size = PeekController.bubbleSize(for: item, files: files, maxContentW: 600, maxContentH: 2000)
        let width = size.width - PeekController.hintGap - PeekController.hintWidth - PeekController.contentInset * 2
        let renderer = ImageRenderer(content: PeekController.bubbleText(for: item)
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true))
        renderer.scale = 2
        #expect(size.height - chrome == renderer.nsImage?.size.height)
    }

    /// A clip without text shows its kind, one line, and the bubble is sized for that line.
    @Test func anEmptyClipShowsItsKind() {
        let item = Clip(text: "", sourceApp: "X", kind: .link)
        let size = PeekController.bubbleSize(for: item, files: files, maxContentW: 600, maxContentH: 400)
        #expect(size.height - chrome == PeekController.textLines.lineHeight)
        // And it draws that line: it used to measure the kind but draw the empty text.
        let drawn = ImageRenderer(content: PeekController.bubbleText(for: item)).nsImage?.size
        #expect(drawn?.height == PeekController.textLines.lineHeight)
        #expect((drawn?.width ?? 0) > 10)
    }

    @Test func aCappedClipEndsOnAWholeLine() {
        let line = PeekController.textLines.lineHeight
        // Room for 10.5 lines: the bubble shows 10, not 10 and a half.
        #expect(contentHeight(lines: 40, maxContentH: line * 10.5) == 10 * line)
    }
}
