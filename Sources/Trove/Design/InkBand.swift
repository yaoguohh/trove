import AppKit
import SwiftUI

/// The band a line of text reads as, for centering it on an icon or in a box (docs/DESIGN.md "对齐",
/// docs/adr/visual.md). Chinese and Latin share one baseline. Han, kana and hangul fill the em; capitals and digits
/// reach the cap height; lowercase letters only the x-height, so a mostly lowercase word centered on its
/// capitals reads about 1pt low (11–15pt, measured in the layout audit). That one is raised.
///
/// The one place this is decided, from the text as it is shown, never from the language: the same row
/// can read either way with another app's name in it. The rule is the one ulegal uses (its `inkBand`).
enum InkBand: Equatable {
    /// Han, kana or hangul in it, or no letter or digit at all (↩, ⌘): centered as set.
    case face
    /// Capitals and digits enough to reach the cap height, or punctuation only: centered as set.
    case capitals
    /// Mostly lowercase Latin: raised by `lift(for:font:scale:)`.
    case xHeight

    /// Glyphs that fill the em.
    private static let fullBody = try! NSRegularExpression(pattern: #"[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]"#)
    /// Lowercase letters with a stroke up past the x-height.
    private static let ascenders: Set<Character> = ["b", "d", "f", "h", "k", "l", "t"]

    /// Strokes above the x-height: a capital or a digit counts 1, a lowercase letter with an ascender ½.
    /// Under 0.375 of the letters and digits, the run reads from its x-height.
    init(of text: String) {
        if Self.fullBody.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
            self = .face
            return
        }
        if !text.isEmpty, text.allSatisfy({ $0.isPunctuation || $0.isWhitespace }) {
            self = .capitals
            return
        }
        var count = 0.0
        var tall = 0.0
        for character in text where character.isLetter || character.isNumber {
            count += 1
            if !character.isLowercase {
                tall += 1
            } else if Self.ascenders.contains(character) {
                tall += 0.5
            }
        }
        if count == 0 {
            self = .face
        } else {
            self = tall < 0.375 * count ? .xHeight : .capitals
        }
    }

    /// How far to raise a line of `text` set in `font` so it centers on its x-height band rather than on
    /// its capitals: half of (cap height − x-height), on the device pixel grid at `scale` so the glyphs
    /// stay sharp. 1pt at 11–13pt on every screen; 1.5pt at 15–17pt on a 2× screen. Zero unless the text
    /// reads from its x-height.
    static func lift(for text: String, font: NSFont, scale: CGFloat) -> CGFloat {
        guard InkBand(of: text) == .xHeight, scale > 0 else { return 0 }
        return ((font.capHeight - font.xHeight) / 2 * scale).rounded() / scale
    }
}

extension View {
    /// Draws a line of `text` set in `font` where it reads centered (`InkBand`): a mostly lowercase Latin
    /// line goes up by `InkBand.lift`. Only the drawing moves; the layout, and any icon beside the text,
    /// stay put. Several runs on one line take the same `text` (all of it) and `font`, so they keep one
    /// baseline. Not for body text or for text fields (docs/DESIGN.md "对齐").
    func inkCentered(_ text: String, font: NSFont) -> some View {
        modifier(InkCentered(text: text, font: font))
    }
}

private struct InkCentered: ViewModifier {
    @Environment(\.displayScale) private var scale
    let text: String
    let font: NSFont

    func body(content: Content) -> some View {
        content.offset(y: -InkBand.lift(for: text, font: font, scale: scale))
    }
}
