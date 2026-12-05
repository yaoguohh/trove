import AppKit
import Testing
@testable import Trove

/// The inspector's text keeps to the column the notice above it is laid out on
/// (`InspectorLayout.columnStart` over the view's width), whether the scroller floats over the text or,
/// with "Show scroll bars: Always", takes a strip of the width beside it. Set up in memory, no window.
@MainActor
struct InspectorTextViewTests {
    /// Long enough to scroll, so a legacy scroller shows.
    private static let text = Array(repeating: "A line of prose in the column.", count: 200).joined(separator: "\n")

    private func layOut(width: CGFloat, scrollers: NSScroller.Style) -> (scroll: NSScrollView, text: NSTextView) {
        let scroll = InspectorTextView.scrollView(text: Self.text, style: .prose)
        scroll.scrollerStyle = scrollers
        scroll.frame = NSRect(x: 0, y: 0, width: width, height: 300)
        scroll.tile()
        scroll.layoutSubtreeIfNeeded()
        return (scroll, scroll.documentView as! NSTextView)
    }

    @Test func theTextStartsOnTheNoticesEdgeWithEitherScroller() {
        let column = InspectorTextStyle.prose.column
        for scrollers in [NSScroller.Style.overlay, .legacy] {
            // Narrower and wider than the column with its insets.
            for width in [CGFloat(400), 800] {
                let (scroll, text) = layOut(width: width, scrollers: scrollers)
                let start = InspectorLayout.columnStart(width: width, column: column)
                #expect(text.textContainerInset.width == start, "\(scrollers == .legacy ? "legacy" : "overlay") \(width)")
                // The column ends clear of the scroller.
                let end = text.textContainerInset.width + (text.textContainer?.size.width ?? 0)
                #expect(end <= scroll.contentSize.width - (width > 600 ? 0 : InspectorLayout.inset))
            }
        }
        // A legacy scroller does take width here, or the test proves nothing.
        let legacy = layOut(width: 800, scrollers: .legacy)
        #expect(legacy.scroll.contentSize.width < 800)
    }
}
