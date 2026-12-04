import CoreGraphics

/// Trove's mark, in its app icon's 1024-point art space (y up): two clip cards, the one behind tilted
/// left and the one in front tilted right, each with a header band and lines of text, and a clip across
/// the front card's header. The app icon (`scripts/generate-app-icon.swift`) and the menu-bar icon
/// (`MenuBarIcon`) both take the shapes from here, so the two can't drift apart. It uses nothing else of
/// Trove's: the icon script is compiled with this file alone (`scripts/generate-app-icon.sh`).
enum TroveMark {
    /// A card: its rect before the tilt, and the tilt, counterclockwise about its center.
    struct Card {
        let rect: CGRect
        let degrees: CGFloat

        /// The tilt, about the card's center, in a space `scale` times the art space.
        func tilt(scale: CGFloat = 1) -> CGAffineTransform {
            CGAffineTransform(translationX: rect.midX * scale, y: rect.midY * scale)
                .rotated(by: degrees * .pi / 180)
                .translatedBy(x: -rect.midX * scale, y: -rect.midY * scale)
        }
    }

    static let back = Card(rect: CGRect(x: 218, y: 246, width: 510, height: 520), degrees: -10)
    static let front = Card(rect: CGRect(x: 298, y: 206, width: 510, height: 560), degrees: 8)
    static let cardRadius: CGFloat = 52
    /// The colored band along a card's top.
    static let headerHeight: CGFloat = 128

    /// A card's lines of text, top first, in its rect before the tilt.
    static func lines(in card: CGRect) -> [CGRect] {
        (0..<3).map { index in
            let index = CGFloat(index)
            return CGRect(x: card.minX + 72, y: card.maxY - (210 + index * 92), width: 310 - index * 42, height: 28)
        }
    }
    static let lineRadius: CGFloat = 14

    /// The clip across the front card's header, upright, and the dot on it.
    static let clip = CGRect(x: 370, y: 626, width: 210, height: 96)
    static let clipRadius: CGFloat = 44
    static let clipDot = CGRect(x: 420, y: 660, width: 28, height: 28)
}
