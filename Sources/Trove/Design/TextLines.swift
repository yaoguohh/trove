import AppKit

/// Lines of text as SwiftUI lays them out, for a view that fits text to whole lines: a card's body caps
/// its `lineLimit` with it, and the peek bubble ends on a whole line. Draw the text with `font` and
/// `.lineSpacing(spacing)`, and these numbers are the ones on screen.
struct TextLines {
    let font: NSFont
    /// Added between two lines (SwiftUI's `lineSpacing`), not after the last one.
    var spacing: CGFloat = 0

    /// One line as SwiftUI sets it: the ascender rounded to the nearest point, the descender rounded up.
    /// Chinese and emoji lines keep the same height. TextKit's `defaultLineHeight(for:)` differs at some
    /// sizes (18 against SwiftUI's 19 at 15pt), so it can't stand in for this.
    var lineHeight: CGFloat {
        font.ascender.rounded() + (-font.descender).rounded(.up) + font.leading
    }

    /// From the top of one line to the top of the next.
    var pitch: CGFloat { lineHeight + spacing }

    /// The most whole lines that fit in `height`, at least one.
    func count(fitting height: CGFloat) -> Int {
        max(1, Int(((height + spacing) / pitch).rounded(.down)))
    }

    /// How tall `count` lines are.
    func height(of count: Int) -> CGFloat {
        CGFloat(count) * pitch - spacing
    }
}
