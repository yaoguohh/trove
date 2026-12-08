import SwiftUI

struct ImageCardBody: View {
    let item: Clip
    @Environment(\.clipFiles) private var files

    var body: some View {
        Group {
            // The thumbnail, never the original: a card is ~300pt wide, and decoding every screenshot
            // at full size would keep tens of MB of bitmaps resident while the panel is hidden.
            if let image = ImageCache.thumbnail(for: item, in: files) {
                // Rounded and outlined at the picture's fitted size, then placed at the top-left like
                // text. Framed first, the outline drew around the whole body with the picture floating
                // in the middle of it.
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.media, style: .continuous))
                    // A hairline keeps a white-background image from reading as a hole in the card.
                    .overlay { RoundedRectangle(cornerRadius: Theme.Radius.media, style: .continuous).strokeBorder(Theme.Line.l2, lineWidth: 1) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ImageUnavailableView(symbolHeight: 22, textSize: Theme.FontSize.body)
            }
        }
    }
}

/// A link: the site icon in the column under the source icon, the title beside it on the name's edge, and
/// the address under the title. The title is as large as a text card's body, so a link weighs what the other
/// cards do.
struct LinkCardBody: View {
    let item: Clip
    let searchQuery: String
    let metrics: CardMetrics

    @State private var fetched: LinkMetadata?
    /// True once the metadata lookup has answered (with or without a title), so the shimmer that
    /// marks the title as "still loading" stops either way.
    @State private var lookedUp = false
    @Environment(\.linkPreviews) private var previews

    private static let titleLines = 3
    private static let titleLineSpacing: CGFloat = 2
    private static let addressLines = 3
    /// From the title to the address under it.
    private static let addressGap: CGFloat = 6

    /// The title and host: handed in (`linkPreviews`), else looked up.
    private var metadata: LinkMetadata? {
        previews.map { $0[item.text]?.metadata } ?? fetched
    }

    private var resolved: Bool { previews != nil || lookedUp }

    /// The site icon: handed in, else the cached one.
    private var favicon: Favicon? {
        if let previews { return previews[item.text]?.favicon }
        return metadata?.iconFileURL.flatMap(ImageCache.favicon(at:))
    }

    private var titleFont: NSFont {
        .systemFont(ofSize: metrics.bodySize, weight: .semibold)
    }

    var body: some View {
        // The fetched page title, else the smart path-tail, else the host (`LinkCardText`). The address
        // is the same in both states, so the card never reflows when the title arrives.
        let text = LinkCardText.make(rawURL: item.text, metadata: metadata)
        let address = text.host + (text.route ?? "")
        let loading = !resolved && LinkMetadataProvider.isFetchingEnabled
        // Read here: the alignment guide's closure is Sendable and can't reach the view's properties.
        let titleCapHeight = titleFont.capHeight
        VStack(alignment: .leading, spacing: Self.addressGap) {
            // The icon centers on the title's first line, at half its cap height, as the source icon does
            // on the name: centering on the whole title would move it with the number of lines. A mostly
            // lowercase title is then drawn up to its x-height band, all its lines with it; the icon
            // stays (`inkCentered`).
            HStack(alignment: .firstTextBaseline, spacing: metrics.iconGap) {
                LinkSiteIcon(favicon: favicon, size: metrics.iconSize)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + titleCapHeight / 2 }
                HighlightedText(text: text.primary, query: searchQuery)
                    .font(Font(titleFont))
                    .lineSpacing(Self.titleLineSpacing)
                    // Still loading under reduced motion, where the shimmer doesn't play: one step down.
                    .foregroundStyle(loading && Theme.Motion.reduce ? Theme.Text.t2 : Theme.Text.t1)
                    .lineLimit(Self.titleLines)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Tern's working-state shimmer while the page title is still on its way; the
                    // fetched title then cross-fades in instead of snapping.
                    .shimmer(loading)
                    .contentTransition(.opacity)
                    .animation(Theme.Motion.ease, value: metadata)
                    .animation(Theme.Motion.ease, value: resolved)
                    .inkCentered(text.primary, font: titleFont)
            }

            // The whole address, the host first in medium weight: what tells two links to one site apart.
            // Cut in the middle when it runs past its lines, so both the site and the end stay. Not when it
            // would only repeat the title (a site's root with no page title shows its host there).
            if !address.isEmpty, address != text.primary {
                HighlightedText(text: address, query: searchQuery,
                                lead: (text.host.count, .system(size: metrics.captionSize, weight: .medium)))
                    .font(.system(size: metrics.captionSize))
                    .foregroundStyle(Theme.Text.t2)
                    .lineLimit(Self.addressLines)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, metrics.iconSize + metrics.iconGap)
            }
        }
        .task(id: item.text) {
            guard previews == nil else { return }
            fetched = await LinkMetadataProvider.shared.metadata(for: item.text)
            lookedUp = true
        }
    }
}

/// A link's title and site icon handed to its card instead of looked up: the component sheet's sample
/// links, so the sheet neither goes online nor reads the user's link cache.
struct LinkPreview {
    var metadata: LinkMetadata?
    var favicon: Favicon?
}

private struct LinkPreviewsKey: EnvironmentKey {
    static var defaultValue: [String: LinkPreview]? { nil }
}

extension EnvironmentValues {
    /// Set only by the component sheet: a link card under it shows the preview for its URL (none when
    /// the URL has none) and looks nothing up.
    var linkPreviews: [String: LinkPreview]? {
        get { self[LinkPreviewsKey.self] }
        set { self[LinkPreviewsKey.self] = newValue }
    }
}

/// A link's site icon, drawn as the icon calls for (`Favicon.Look`): one that brings its own background
/// as an app icon is, a dark mark on the light plate, any other mark on nothing. Without one, a link glyph
/// on `l1`, neutral like the rest of the card.
struct LinkSiteIcon: View {
    let favicon: Favicon?
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.icon(size: size), style: .continuous)
        Group {
            if let favicon {
                let image = Image(nsImage: favicon.image).resizable().interpolation(.high)
                Group {
                    switch favicon.look {
                    case .ownBackground:
                        image.scaledToFill()
                            .frame(width: size, height: size)
                            .clipShape(shape)
                            .shadow(Theme.Shadow.badge(size: size))
                    case .onPlate:
                        image.scaledToFit()
                            .padding(size * 0.10)
                            .background(Theme.Surface.faviconPlate, in: shape)
                            .shadow(Theme.Shadow.badge(size: size))
                    case .bare:
                        image.scaledToFit()
                    }
                }
                .transition(.opacity)
            } else {
                shape.fill(Theme.Line.l1)
                    .overlay {
                        Image(systemName: "link")
                            .font(.system(size: size * 0.42, weight: .bold))
                            .foregroundStyle(Theme.Text.t2)
                    }
                    .transition(.opacity)
            }
        }
        // A fetched icon fades in over the placeholder, as the fetched title does.
        .animation(Theme.Motion.ease, value: favicon.map(ObjectIdentifier.init))
        .frame(width: size, height: size)
    }
}

struct HighlightedText: View {
    let text: String
    let query: String
    /// The first `count` characters in their own font (a link's host, ahead of its path).
    var lead: (count: Int, font: Font)?

    var body: some View {
        Text(attributedText)
    }

    private var attributedText: AttributedString {
        // Card bodies are already `item.excerpt` (capped), but link titles and addresses arrive here too;
        // the same cap keeps building the attributed copy O(cap) for any input.
        let capped = String(text.prefix(Clip.excerptCap))
        var attributed = AttributedString(capped)
        if let lead, lead.count > 0 {
            let end = attributed.characters.index(attributed.startIndex, offsetBy: min(lead.count, capped.count))
            attributed[attributed.startIndex..<end].font = lead.font
        }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return attributed }

        let lowerText = capped.lowercased()
        let lowerNeedle = needle.lowercased()
        var searchRange = lowerText.startIndex..<lowerText.endIndex

        while let match = lowerText.range(of: lowerNeedle, range: searchRange) {
            if let start = AttributedString.Index(match.lowerBound, within: attributed),
               let end = AttributedString.Index(match.upperBound, within: attributed) {
                attributed[start..<end].backgroundColor = Theme.Accent.highlight
            }

            guard match.upperBound < lowerText.endIndex else { break }
            searchRange = match.upperBound..<lowerText.endIndex
        }

        return attributed
    }
}

/// The hover affordance for naming a card: a pencil on a `FloatingDisc` at the end of the meta row,
/// centered on it, where the time gives way to it (`ClipCard.showsRenameButton`). Laid over the card from
/// the top trailing corner.
struct CardRenameButton: View {
    let metrics: CardMetrics
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "square.and.pencil")
                .font(.system(size: metrics.detailSize, weight: .semibold))
                .floatingDisc()
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .help(String(localized: "Rename", bundle: .module))
        .padding(.trailing, metrics.contentInset - 4)
        .padding(.top, metrics.metaSpace + (metrics.iconSize - FloatingDisc.size) / 2)
    }
}

struct SourceIcon: View {
    let item: Clip
    let style: SourceAppStyle
    let size: CGFloat

    var body: some View {
        Group {
            if let icon = SourceAppIconProvider.icon(for: item) {
                AppIconImage(image: icon, size: size)
            } else {
                fallbackIcon
            }
        }
        .frame(width: size, height: size)
        .shadow(Theme.Shadow.badge(size: size))
    }

    private var fallbackIcon: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.icon(size: size), style: .continuous)
            .fill(style.color.opacity(Theme.Tint.fill))
            .overlay {
                Text(style.initials)
                    .font(.system(size: size * 0.30, weight: .heavy))
                    .foregroundStyle(style.color)
                    .minimumScaleFactor(0.70)
                    .lineLimit(1)
            }
    }
}
