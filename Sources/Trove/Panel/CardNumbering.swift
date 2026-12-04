import CoreGraphics

/// ⌘1–⌘9: while ⌘ is held the cards in view show a number, and ⌘ and that number pastes the card. The
/// cards are numbered from the left, each at least half in view, nine at most: a card cut off at the
/// panel's edge mostly out of view would take the 1 the person is looking for (docs/DESIGN.md "卡片").
enum CardNumbering {
    static let limit = 9

    /// The positions in the row of the cards numbered 1, 2, …: `rowMinX` is where the scrolled row starts
    /// in its viewport (its leading inset before the first card), `viewport` the width it shows.
    static func positions(count: Int, rowMinX: CGFloat, viewport: CGFloat, leading: CGFloat, cardWidth: CGFloat, spacing: CGFloat) -> [Int] {
        let pitch = cardWidth + spacing
        guard count > 0, pitch > 0, viewport > 0 else { return [] }
        // The first card that could be half in view; the ones before it are further out to the left.
        let first = max(0, Int(((-rowMinX - leading - cardWidth / 2) / pitch).rounded(.down)))
        var numbered: [Int] = []
        var index = first
        while index < count, numbered.count < limit {
            let minX = rowMinX + leading + CGFloat(index) * pitch
            if minX >= viewport { break }
            let shown = min(minX + cardWidth, viewport) - max(minX, 0)
            if shown >= cardWidth / 2 { numbered.append(index) }
            index += 1
        }
        return numbered
    }
}
