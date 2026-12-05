import CoreGraphics

/// The panel's spacing, on a 4pt grid: one inset between the panel's edges and its content on every
/// side, the same inset between the toolbar and the cards, and one height for every toolbar control.
enum PanelLayout {
    static let inset: CGFloat = 12
    static let toolbarHeight: CGFloat = 28
    /// Between the toolbar's controls: the ends, the search field, the pinboard chips, the toast.
    static let toolbarSpacing: CGFloat = 14
    /// A pinboard chip's room on each side of its dot and name. An unselected chip has no fill, so this
    /// is empty space at its ends.
    static let chipPadding: CGFloat = 10
    /// The type token in the search field: a capsule 4pt inside the field's top and bottom.
    static let tokenHeight: CGFloat = toolbarHeight - 8
    /// The token's × sits on a disc this far inside the token's top, bottom and end, so the disc and the
    /// token's rounded end share a center.
    static let tokenClearInset: CGFloat = 2
    /// The panel's height minus the card row: inset, toolbar, inset above the cards, inset below.
    static let chromeHeight = inset * 3 + toolbarHeight
}
