import AppKit
import SwiftUI

/// Rich, native, zero-dependency previews shown ONLY in the full inspector (never per-card —
/// cards keep the cheap capped `HighlightedText`). Each is a pure display layer over verbatim text.
/// URLs are intentionally NOT rendered here: a single bare URL opens in the default browser instead
/// (see `PanelController.showInspector`), so there is no in-app web card.

/// The inspector's measures (docs/DESIGN.md "检查器"). Every line of content — the text, the notice above
/// it, the Formatted / Raw Text switch — starts on one left edge, at least `inset` in from the window's
/// side; prose keeps to a column of readable length, centered when the window is wider.
enum InspectorLayout {
    static let inset: CGFloat = 24
    /// Above the text's first line and below its last, and above the notice.
    static let textInset: CGFloat = 16
    /// Above and below the Formatted / Raw Text switch.
    static let switchPadding: CGFloat = 12

    /// Where a column of text at most `column` wide starts in a view `width` wide: centered, and at
    /// least `inset` in. Without a column, the text fills the view inside `inset`.
    static func columnStart(width: CGFloat, column: CGFloat?) -> CGFloat {
        guard let column else { return inset }
        return max(inset, (width - column) / 2)
    }
}

/// How the inspector sets text. Prose: the body size at 1.6× line height, in a column 38 ems wide at
/// most (about 38 Chinese characters, or 80 Latin letters). Code and JSON: monospaced at `callout`,
/// 1.45×, as wide as the window, so indentation and columns line up.
struct InspectorTextStyle {
    let font: NSFont
    /// Every line is this tall, whatever its script: a line of Chinese would otherwise be taller than
    /// one of Latin letters.
    let lineHeight: CGFloat
    let column: CGFloat?

    static var prose: InspectorTextStyle {
        InspectorTextStyle(
            font: .systemFont(ofSize: Theme.FontSize.body),
            lineHeight: (Theme.FontSize.body * 1.6).rounded(),
            column: Theme.FontSize.body * 38
        )
    }
    static var code: InspectorTextStyle {
        InspectorTextStyle(
            font: .monospacedSystemFont(ofSize: Theme.FontSize.callout, weight: .regular),
            lineHeight: (Theme.FontSize.callout * 1.45).rounded(),
            column: nil
        )
    }

    var attributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        // A line box taller than the font puts all the extra above the letters; raising them by half of
        // it splits it above and below, so the first line isn't set lower than the rest are spaced.
        let natural = font.ascender - font.descender + font.leading
        return [
            .font: font,
            .foregroundColor: NSColor(Theme.Text.t1),
            .paragraphStyle: paragraph,
            .baselineOffset: (lineHeight - natural) / 2
        ]
    }
}

/// A read-only, natively selectable text view — an `NSTextView` in an `NSScrollView`. SwiftUI `Text`
/// + `.textSelection(.enabled)` selects awkwardly inside a `ScrollView`; a real `NSTextView` gives
/// reliable drag-select, ⌘C/⌘A, and the right-click Copy / Select All menu, with native scrolling
/// (so the SwiftUI `ScrollView` is dropped where this is used). Read-only and plain (non-rich) so it
/// can't be edited — the clip's verbatim copy/paste fidelity lives elsewhere.
struct SelectableText: NSViewRepresentable {
    let text: String
    var style: InspectorTextStyle = .prose

    func makeNSView(context: Context) -> NSScrollView {
        InspectorTextView.scrollView(text: text, style: style)
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView else { return }
        // Only reset the string when it actually changed (e.g. the JSON Formatted/Raw toggle), so a
        // SwiftUI re-render doesn't clobber the user's in-progress selection.
        if textView.string != text {
            textView.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: style.attributes))
        }
    }
}

/// The text view under `SelectableText`: whenever its width changes, it moves its text to the column
/// (`InspectorLayout.columnStart`), the same edge the SwiftUI notice above it uses. The column is placed
/// by the scroll view's width, as the notice is: with "Show scroll bars: Always" the scroller takes a
/// strip of the text view's width, and placing it by that would set the text 7.5pt left of the notice.
final class InspectorTextView: NSTextView {
    var column: CGFloat? {
        didSet { fitColumn() }
    }

    /// A scroll view holding one, set up as `SelectableText` shows it: `text` in `style`, read-only,
    /// wrapped to the view's width.
    static func scrollView(text: String, style: InspectorTextStyle) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        // TextKit 1: TextKit 2 adds a baseline offset to the line's height instead of moving the letters
        // inside it, and the fixed line height (`InspectorTextStyle`) is lost. Non-contiguous layout
        // keeps a long clip from being laid out all at once.
        let textView = InspectorTextView(usingTextLayoutManager: false)
        textView.layoutManager?.allowsNonContiguousLayout = true
        // As `NSTextView.scrollableTextView()` sets one up.
        textView.frame = NSRect(origin: .zero, size: scroll.contentSize)
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        // Wrap long lines to the view width instead of scrolling horizontally.
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        // The text starts at the inset itself, not 5pt inside it.
        textView.textContainer?.lineFragmentPadding = 0
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.column = style.column
        textView.applyThemeTextChrome()
        textView.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: style.attributes))
        scroll.documentView = textView
        return scroll
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitColumn()
    }

    private func fitColumn() {
        let width = enclosingScrollView?.frame.width ?? frame.width
        let inset = NSSize(width: InspectorLayout.columnStart(width: width, column: column), height: InspectorLayout.textInset)
        if textContainerInset != inset { textContainerInset = inset }
    }
}

/// A JSON clip pretty-printed (sorted keys, indented) in a monospaced, selectable view, with a
/// Formatted / Raw Text toggle. The pretty string is precomputed by `InspectorRenderer.prettyJSON`
/// (native `JSONSerialization`, validity- and size-gated).
struct JSONInspectorView: View {
    let formatted: String
    let raw: String

    @State private var showFormatted = true
    /// Between the segments and around them; equal to `Radius.control − Radius.chip`.
    private static let segmentGap = Theme.Radius.control - Theme.Radius.chip

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Side by side in one control, the two labels are one line of words, centered together.
            let formattedLabel = String(localized: "Formatted", bundle: .module)
            let rawLabel = String(localized: "Raw Text", bundle: .module)
            let line = "\(formattedLabel) \(rawLabel)"
            HStack(spacing: Self.segmentGap) {
                InspectorSegment(label: formattedLabel, line: line, isSelected: showFormatted) { showFormatted = true }
                InspectorSegment(label: rawLabel, line: line, isSelected: !showFormatted) { showFormatted = false }
            }
            // The segments' corners are the control's less this padding, so the two curves run parallel.
            .padding(Self.segmentGap)
            .background(Theme.Control.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .strokeBorder(Theme.Control.hairline, lineWidth: 1)
            }
            .padding(.horizontal, InspectorLayout.inset)
            .padding(.vertical, InspectorLayout.switchPadding)

            Rectangle()
                .fill(Theme.Line.l2)
                .frame(height: 1)

            SelectableText(text: showFormatted ? formatted : raw, style: .code)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.Surface.coal)
    }
}

/// One choice of the Formatted / Raw Text switch, drawn in the line ladder as a selected pinboard chip
/// is: selected `l2` with `t1`, hovered `l1` with `t1`, otherwise `t2`. The system segmented control
/// marks its selection in the system accent.
private struct InspectorSegment: View {
    let label: String
    /// All the control's labels: what this one is centered by, so the two keep one baseline.
    let line: String
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    private static let font = NSFont.systemFont(ofSize: Theme.FontSize.callout, weight: .semibold)

    var body: some View {
        Button(action: action) {
            Text(verbatim: label)
                .font(Font(Self.font))
                .foregroundStyle(isSelected || hovering ? Theme.Text.t1 : Theme.Text.t2)
                .inkCentered(line, font: Self.font)
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(isSelected ? Theme.Line.l2 : hovering ? Theme.Line.l1 : Color.clear,
                            in: RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { hovering = $0 }
        .animation(Theme.Motion.ease, value: hovering)
        .animation(Theme.Motion.ease, value: isSelected)
    }
}

/// Plain-text fallback: the full clip (up to the inspector's layout guard), with a notice when
/// clipped. The bounded body is resolved off the SwiftUI body (in `InspectorController.show`) and
/// passed in, so re-renders never re-read the sidecar. Selectable.
struct BoundedPlainText: View {
    let bounded: (text: String, isClipped: Bool)
    /// Whether the clip hit the ultimate ceiling (its content was hard-truncated at ingestion).
    let isTruncated: Bool
    var style: InspectorTextStyle = .prose

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isTruncated {
                // The content itself was lost at the ceiling — paste won't be complete. Be honest
                // (matches the card's truncation mark) rather than promising full fidelity.
                notice(String(localized: "This clip was too large and was shortened; pasting will not include the full content.", bundle: .module))
            } else if bounded.isClipped {
                notice(String(localized: "Preview shortened for performance; copy or paste delivers the full content.", bundle: .module))
            }
            SelectableText(text: bounded.text, style: style)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.Surface.coal)
    }

    /// On the text's column: as wide as it at most, centered as it is (`InspectorLayout.columnStart`).
    private func notice(_ text: String) -> some View {
        Text(text)
            .font(.system(size: Theme.FontSize.callout))
            .foregroundStyle(Theme.Text.t2)
            .frame(maxWidth: style.column ?? .infinity, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, InspectorLayout.inset)
            .padding(.top, InspectorLayout.textInset)
    }
}

struct InspectorView: View {
    let item: Clip
    let image: NSImage?
    /// What the text is shown as, decided once in `show()` (off the body). Nil for image items.
    let content: InspectorContent?
    /// Bounded plain-text body, resolved once in `show()` (off the body). Nil for image items.
    let plainBody: (text: String, isClipped: Bool)?

    var body: some View {
        preview
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var preview: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.Surface.coal)
        } else if item.kind == .image {
            // An image item whose file went missing — show a clear placeholder, not blank.
            ImageUnavailableView(symbolHeight: 32, textSize: Theme.FontSize.title3)
                .background(Theme.Surface.coal)
        } else {
            // Each branch is a pure display layer. Rich previews live ONLY here, never per-card.
            switch content ?? .plain {
            case .json(let pretty):
                JSONInspectorView(formatted: pretty, raw: item.text)
            case .code:
                BoundedPlainText(bounded: plainBody ?? (item.text, false), isTruncated: item.isTruncated, style: .code)
            case .url, .plain:
                // A single URL opens in the default browser before this window is ever shown (see
                // PanelController.showInspector); the `.url` case here is a defensive fallback
                // that renders the raw URL as plain text rather than a native web card.
                BoundedPlainText(bounded: plainBody ?? (item.text, false), isTruncated: item.isTruncated)
            }
        }
    }

}

/// The Keep-on-Top toggle hosted in the inspector's titlebar (trailing accessory). Owns its
/// pinned state and calls back to flip the window's level/collectionBehavior.
struct PinTitlebarButton: View {
    let apply: (Bool) -> Void
    @State private var isPinned = false

    var body: some View {
        Button {
            isPinned.toggle()
            apply(isPinned)
        } label: {
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .font(.system(size: Theme.FontSize.body, weight: .semibold))
                .foregroundStyle(isPinned ? Theme.accent : Theme.Text.t3)
                .frame(width: 32, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .help(isPinned ? String(localized: "Unpin", bundle: .module) : String(localized: "Keep on Top", bundle: .module))
    }
}
