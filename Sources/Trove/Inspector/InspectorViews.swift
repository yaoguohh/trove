import AppKit
import SwiftUI

/// Rich, native, zero-dependency previews shown ONLY in the full inspector (never per-card —
/// cards keep the cheap capped `HighlightedText`). Each is a pure display layer over verbatim text.
/// URLs are intentionally NOT rendered here: a single bare URL opens in the default browser instead
/// (see `PanelController.showInspector`), so there is no in-app web card.

/// A read-only, natively selectable text view — an `NSTextView` in an `NSScrollView`. SwiftUI `Text`
/// + `.textSelection(.enabled)` selects awkwardly inside a `ScrollView`; a real `NSTextView` gives
/// reliable drag-select, ⌘C/⌘A, and the right-click Copy / Select All menu, with native scrolling
/// (so the SwiftUI `ScrollView` is dropped where this is used). Read-only and plain (non-rich) so it
/// can't be edited — the clip's verbatim copy/paste fidelity lives elsewhere.
struct SelectableText: NSViewRepresentable {
    let text: String
    var font: NSFont = .systemFont(ofSize: Theme.FontSize.body)

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        if let textView = scroll.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.isRichText = false
            textView.drawsBackground = false
            textView.isAutomaticQuoteSubstitutionEnabled = false
            textView.isAutomaticDashSubstitutionEnabled = false
            textView.textContainerInset = NSSize(width: 6, height: 10)
            // Wrap long lines to the view width instead of scrolling horizontally.
            textView.isHorizontallyResizable = false
            textView.textContainer?.widthTracksTextView = true
            textView.font = font
            textView.textColor = NSColor(Theme.Text.t1)
            textView.applyThemeTextChrome()
            textView.string = text
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView else { return }
        // Only reset the string when it actually changed (e.g. the JSON Formatted/Raw toggle), so a
        // SwiftUI re-render doesn't clobber the user's in-progress selection.
        if textView.string != text { textView.string = text }
        textView.font = font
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
            HStack(spacing: Self.segmentGap) {
                InspectorSegment(label: Text("Formatted", bundle: .module), isSelected: showFormatted) { showFormatted = true }
                InspectorSegment(label: Text("Raw Text", bundle: .module), isSelected: !showFormatted) { showFormatted = false }
            }
            // The segments' corners are the control's less this padding, so the two curves run parallel.
            .padding(Self.segmentGap)
            .background(Theme.Control.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .strokeBorder(Theme.Control.hairline, lineWidth: 1)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)

            Divider()

            SelectableText(
                text: showFormatted ? formatted : raw,
                font: .monospacedSystemFont(ofSize: Theme.FontSize.callout, weight: .regular)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Surface.coal)
        }
    }
}

/// One choice of the Formatted / Raw Text switch, drawn in the line ladder as a selected pinboard chip
/// is: selected `l2` with `t1`, hovered `l1` with `t1`, otherwise `t2`. The system segmented control
/// marks its selection in the system accent.
private struct InspectorSegment: View {
    let label: Text
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label
                .font(.system(size: Theme.FontSize.callout, weight: .semibold))
                .foregroundStyle(isSelected || hovering ? Theme.Text.t1 : Theme.Text.t2)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isTruncated {
                // The content itself was lost at the ceiling — paste won't be complete. Be honest
                // (matches the card's truncation mark) rather than promising full fidelity.
                notice(String(localized: "This clip was too large and was shortened; pasting will not include the full content.", bundle: .module))
            } else if bounded.isClipped {
                notice(String(localized: "Preview shortened for performance; copy or paste delivers the full content.", bundle: .module))
            }
            SelectableText(text: bounded.text)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.Surface.coal)
    }

    private func notice(_ text: String) -> some View {
        Text(text)
            .font(.system(size: Theme.FontSize.subheadline, weight: .semibold))
            .foregroundStyle(Theme.Text.t2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 14)
    }
}

struct InspectorView: View {
    let item: Clip
    let image: NSImage?
    /// Bounded plain-text body, resolved once in `show()` (off the body). Nil for image items.
    let plainBody: (text: String, isClipped: Bool)?

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var content: some View {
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
            // Detection runs on the bounded inline `text` (cheap); each branch is a pure display
            // layer. Rich previews live ONLY here, never per-card.
            switch InspectorRenderer.detect(item.text, kind: item.kind) {
            case .json(let pretty):
                JSONInspectorView(formatted: pretty, raw: item.text)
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
