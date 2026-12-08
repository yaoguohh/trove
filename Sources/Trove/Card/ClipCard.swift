import SwiftUI

/// A clip as a card: one meta row along the top (source icon and name at the left; the pin, the pinboard
/// dot, truncation and the time at the right, or the card's number while ⌘ is held), then the content.
/// The card is a light pane of the panel's glass; the source app shows as its icon, not as a color on
/// the card. See docs/adr/0019-card-meta-row.md and docs/adr/0024-card-names-source-app.md.
struct ClipCard: View {
    let item: Clip
    let pinboard: Pinboard?
    let isSelected: Bool
    let isHovered: Bool
    let searchQuery: String
    let metrics: CardMetrics
    // Inline title rename. isRenaming + the callbacks are defaulted so off-screen renders (the drag
    // image) can omit them; `renameFocus` is required — a FocusState.Binding can't have a default, and
    // every live call site (the timeline ForEach and the drag-image render) provides $focus.
    var isRenaming: Bool = false
    var renameText: Binding<String> = .constant("")
    var onCommitRename: () -> Void = {}
    var onCancelRename: () -> Void = {}
    /// The shared single focus authority; this card's editor is `.rename(.clip(item.id))`.
    var renameFocus: FocusState<PanelFocus?>.Binding
    /// What the meta row's "5 min ago" is measured against: the moment the panel was shown.
    var now: Date = .now
    /// While ⌘ is held, the card's number for ⌘1–⌘9 (`CardNumbering`), shown in place of the time.
    var number: Int?
    /// The hover rename button (`CardRenameButton`) is over the end of the meta row: the time gives way to it.
    var showsRenameButton = false
    /// The panel pointing this card out once (`CardEcho`), or nil.
    var echo: CardEcho?

    private var sourceStyle: SourceAppStyle {
        SourceAppStyle.resolve(for: item.sourceApp)
    }

    /// The selected card's ember line, inside the edge. With the card one step up the glass it is all the
    /// selection needs; an outer ember ring turned brown over the glass (ADR 0022).
    private static let selectedLineWidth: CGFloat = 1.5

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: metrics.metaSpace) {
            ClipCardMetaRow(
                item: item,
                pinboard: pinboard,
                sourceStyle: sourceStyle,
                metrics: metrics,
                now: now,
                number: number,
                hidesTime: showsRenameButton,
                isRenaming: isRenaming,
                renameText: renameText,
                renameFocus: renameFocus,
                onCommit: onCommitRename,
                onCancel: onCancelRename
            )
            .frame(height: metrics.iconSize)
            // The pin and the pinboard dot fade in and out in place; the card's move is the row's.
            .animation(Theme.Motion.ease, value: item.isPinned)
            .animation(Theme.Motion.ease, value: pinboard?.id)
            cardBody
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: metrics.contentHeight, alignment: .topLeading)
                .clipped()
        }
        .padding(.horizontal, metrics.contentInset)
        .padding(.top, metrics.metaSpace)
        .padding(.bottom, metrics.contentInset)
        .frame(width: metrics.width, height: metrics.height, alignment: .topLeading)
        // A pane of the glass, not an opaque block: no drop shadow either, since a shadow of a
        // see-through card would fall from its text.
        .background {
            ZStack(alignment: .topLeading) {
                shape.fill(isSelected || isHovered ? Theme.Surface.glassCardRaised : Theme.Surface.glassCard)
                // glass-hi: the one-pixel top highlight every raised surface gets.
                Rectangle().fill(Theme.Line.glassHi).frame(height: 1)
            }
        }
        .clipShape(shape)
        .overlay {
            // Hairline (l2) at rest; the accent line when selected, inside the edge like the hairline.
            shape.strokeBorder(isSelected ? Theme.accent : Theme.Line.l2, lineWidth: isSelected ? Self.selectedLineWidth : 1)
        }
        // Outside the card's clip: the echo spreads past its edge.
        .overlay {
            CardEchoRing(echo: echo, cornerRadius: metrics.cornerRadius, lineWidth: Self.selectedLineWidth)
        }
        // Hover and selection change colors (the glass step, the line), so they ease.
        .animation(Theme.Motion.ease, value: isHovered)
        .animation(Theme.Motion.ease, value: isSelected)
        // The number and the time fade into each other, in place; so do the time and the rename button.
        .animation(Theme.Motion.ease, value: number)
        .animation(Theme.Motion.ease, value: showsRenameButton)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityDescription(of: item, source: sourceStyle.displayName, pinboard: pinboard))
        .accessibilityAddTraits(.isButton)
    }

    /// What VoiceOver reads for the card: its name (the kind when it has none of its own), the source
    /// app, the marks the meta row shows (pinned, the pinboard it is in), then the content excerpt.
    static func accessibilityDescription(of item: Clip, source: String, pinboard: Pinboard?) -> String {
        var parts = [item.name, source]
        if item.isPinned { parts.append(String(localized: "pinned", bundle: .module)) }
        if let pinboard { parts.append(String(localized: "in “\(pinboard.name)”", bundle: .module)) }
        let head = parts.joined(separator: ", ")
        let excerpt = item.kind == .image ? "" : String(item.excerpt.prefix(200))
        return excerpt.isEmpty ? head : "\(head): \(excerpt)"
    }

    @ViewBuilder
    private var cardBody: some View {
        if item.kind == .image {
            ImageCardBody(item: item)
        } else if item.kind == .link {
            LinkCardBody(item: item, searchQuery: searchQuery, metrics: metrics)
        } else {
            let lines = metrics.bodyLines
            HighlightedText(text: item.excerpt, query: searchQuery)
                .font(Font(lines.font))
                .lineSpacing(lines.spacing)
                .foregroundStyle(Theme.Text.t1)
                .lineLimit(metrics.bodyLineLimit)
        }
    }
}

/// The card's one line of metadata: the card's name, or its source app's, at the left; when at the right.
/// The name truncates first; the markers and the time keep their width.
struct ClipCardMetaRow: View {
    let item: Clip
    let pinboard: Pinboard?
    let sourceStyle: SourceAppStyle
    let metrics: CardMetrics
    let now: Date
    let number: Int?
    /// Under the hover rename button: the time is there, unseen, so nothing in the row moves.
    let hidesTime: Bool
    let isRenaming: Bool
    let renameText: Binding<String>
    let renameFocus: FocusState<PanelFocus?>.Binding
    let onCommit: () -> Void
    let onCancel: () -> Void

    /// "5 min ago" / "5分钟前" in the language of Trove's own text. The system locale differs from it
    /// when Trove has no strings for the user's first language: a Japanese Mac showed English names
    /// beside "5 分前".
    @MainActor private static let relativeTime: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: AppInfo.language)
        formatter.dateTimeStyle = .named
        formatter.unitsStyle = .short
        return formatter
    }()

    /// "5 min ago": when the clip was copied, against `now`.
    static func time(of item: Clip, relativeTo now: Date) -> String {
        relativeTime.localizedString(for: item.createdAt, relativeTo: now)
    }

    /// The row's words, the name shown and the time: what the row is centered by (`inkCentered`).
    static func line(of item: Clip, sourceName: String, time: String) -> String {
        "\(item.isRenamed ? item.name : sourceName) \(time)"
    }

    /// A name the user gave the card: t1, semibold.
    private var nameFont: NSFont { .systemFont(ofSize: metrics.nameSize, weight: .semibold) }
    /// The source app's name where the card has no name of its own: the same size, in the time's
    /// weight and t2, so a renamed card stands out in the row.
    private var sourceNameFont: NSFont { .systemFont(ofSize: metrics.nameSize, weight: .medium) }
    // The time is t2, not t3: on a glass card over a light desktop, t3 drops to 1.5:1.
    private var detailFont: NSFont { .systemFont(ofSize: metrics.detailSize, weight: .medium) }

    /// Name and time share one baseline, as a notification's app name and time do; the icon and the
    /// markers center on the name's capitals. Centered on a taller icon instead, the smaller time hung
    /// below the row's top and read as low. A mostly lowercase row is then drawn up to its x-height band
    /// (`inkCentered`), name and time together, judged on both: the time stays put while ⌘ swaps it for
    /// the card's number, and the editor of a rename is a field and never moves.
    var body: some View {
        // Puts a non-text item's center on the middle of the name's capitals.
        let lift = nameFont.capHeight / 2
        let onCapitals: @Sendable (ViewDimensions) -> CGFloat = { $0[VerticalAlignment.center] + lift }
        let time = Self.time(of: item, relativeTo: now)
        let rowText = Self.line(of: item, sourceName: sourceStyle.displayName, time: time)
        let rowFont = item.isRenamed ? nameFont : sourceNameFont
        return HStack(alignment: .firstTextBaseline, spacing: metrics.iconGap) {
            SourceIcon(item: item, style: sourceStyle, size: metrics.iconSize)
                .alignmentGuide(.firstTextBaseline, computeValue: onCapitals)
            if isRenaming {
                // Borderless, in-place editor: same font as the name, no separate box. Focus is driven by
                // the shared PanelFocus authority (`PanelView` moves it here once naming starts), not a
                // local @FocusState — so it focuses reliably and never cross-talks.
                // The prompt is what an empty name leaves: the source app's name.
                TextField("", text: renameText, prompt: Text(verbatim: sourceStyle.displayName))
                    .textFieldStyle(.plain)
                    .font(Font(nameFont))
                    .foregroundStyle(Theme.Text.t1)
                    .focused(renameFocus, equals: .rename(.clip(item.id)))
                    .onSubmit(onCommit)
                    .onExitCommand(perform: onCancel) // Esc cancels
            } else if item.isRenamed {
                Text(item.name)
                    .font(Font(nameFont))
                    .foregroundStyle(Theme.Text.t1)
                    .lineLimit(1)
                    .inkCentered(rowText, font: rowFont)
            } else {
                // Where the clip came from: the content already says what kind it is.
                Text(verbatim: sourceStyle.displayName)
                    .font(Font(sourceNameFont))
                    .foregroundStyle(Theme.Text.t2)
                    .lineLimit(1)
                    .inkCentered(rowText, font: rowFont)
            }
            Spacer(minLength: 6)
            // Pinned and in a pinboard are two things, each with its own mark; a clip can have both
            // (docs/adr/0025-pins-and-pinboards-apart.md).
            if item.isPinned {
                PinMark(size: metrics.detailSize)
                    .foregroundStyle(Theme.Text.t2)
                    .alignmentGuide(.firstTextBaseline, computeValue: onCapitals)
                    .transition(.opacity)
            }
            if let pinboard {
                Circle()
                    .fill(PinboardColor.color(named: pinboard.colorName))
                    .frame(width: 7, height: 7)
                    .help(pinboard.name)
                    .alignmentGuide(.firstTextBaseline, computeValue: onCapitals)
                    .transition(.opacity)
            }
            if item.isTruncated {
                // Only the rare ceiling-hit clip: honest signal that paste won't include the tail.
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: metrics.detailSize, weight: .semibold))
                    .foregroundStyle(Theme.Semantic.warn)
                    .help(String(localized: "This clip was too large and was shortened; pasting will not include the full content.", bundle: .module))
                    .alignmentGuide(.firstTextBaseline, computeValue: onCapitals)
            }
            if let number {
                // A key cap: a shape, so centered on the name's capitals like the marks.
                KeyCapView(symbol: "⌘\(number)")
                    .alignmentGuide(.firstTextBaseline, computeValue: onCapitals)
                    .transition(.opacity)
            } else {
                // Fixed at the time the panel was shown. A live `Text(_, style: .relative)` ticks every
                // second, and each tick re-lays out the whole panel.
                Text(verbatim: time)
                    .font(Font(detailFont))
                    .foregroundStyle(Theme.Text.t2)
                    .lineLimit(1)
                    .fixedSize()
                    .inkCentered(rowText, font: rowFont)
                    .opacity(hidesTime ? 0 : 1)
                    .transition(.opacity)
            }
        }
    }
}
