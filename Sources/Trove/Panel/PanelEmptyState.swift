import SwiftUI

/// What the panel shows in place of cards, one for each `PanelEmptyReason`: a symbol, what is empty and
/// why, and at most one way back as a gray text button (docs/DESIGN.md "空状态"). The group is centered
/// on what is visible of it, from the symbol's top to the last line's baseline.
struct PanelEmptyState: View {
    let reason: PanelEmptyReason
    /// The selected pinboard's name, for `.emptyPinboard`.
    let pinboardName: String
    let clearSearch: () -> Void
    let showAll: () -> Void
    let showAllTypes: () -> Void
    /// For the summon shortcut the empty history names.
    @ObservedObject var settings: AppSettings = .shared

    /// The symbol's height; it is sized by its frame, so this is its visible height.
    static let symbolHeight: CGFloat = 32
    static let symbolGap: CGFloat = 12
    static let detailGap: CGFloat = 4
    /// To the button's frame; its text starts a little lower, inside its hover pane.
    static let buttonGap: CGFloat = 4

    var body: some View {
        let group = VStack(spacing: 0) {
            Image(systemName: symbol)
                .resizable()
                .scaledToFit()
                .frame(height: Self.symbolHeight)
                .foregroundStyle(Theme.Text.t3)
            title
                .font(.system(size: Theme.FontSize.body, weight: .bold))
                .foregroundStyle(Theme.Text.t1)
                .padding(.top, Self.symbolGap)
            detail
                .font(.system(size: Theme.FontSize.body))
                .foregroundStyle(Theme.Text.t2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Self.detailGap)
            if let action {
                Button(action: action.perform) {
                    Text(verbatim: action.label).inkCentered(action.label, font: TextButtonStyle.font)
                }
                    .buttonStyle(.text)
                    .padding(.top, Self.buttonGap)
            }
        }
        // Centered on its visible box: the frame below the last baseline is only the line's descent and
        // the button's hover pane, which would lift the group off center.
        .alignmentGuide(VerticalAlignment.center) { ($0[.top] + $0[.lastTextBaseline]) / 2 }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

        // Only an empty history rises into place, slowly: it is the panel's first sight. The rest change
        // with a search or a filter, and only fade in.
        if reason == .noHistory {
            group.popIn(duration: Theme.Motion.Duration.slow, fade: true, nudge: Theme.Motion.Nudge.large)
        } else {
            group.fadeIn()
        }
    }

    private var symbol: String {
        switch reason {
        case .noHistory: "doc.on.clipboard"
        case .emptyPinboard: "tray"
        case .noKind(let kind): kind.symbolName
        case .noMatches: "magnifyingglass"
        }
    }

    private var title: Text {
        switch reason {
        case .noHistory: Text("Nothing copied yet", bundle: .module)
        case .emptyPinboard: Text("“\(pinboardName)” is empty", bundle: .module)
        case .noKind(let kind): Text(kind.emptyTitle)
        case .noMatches: Text("No matches", bundle: .module)
        }
    }

    private var detail: Text {
        switch reason {
        case .noHistory:
            let keys = settings.shortcut.symbols.joined()
            return Text("Text, links and images you copy show up here. Press \(keys) in any app to open it.", bundle: .module)
        case .emptyPinboard:
            // The menu item by its own name, so the two can't drift apart.
            let menu = String(localized: "Move to Pinboard", bundle: .module)
            return Text("Right-click a card and choose \(menu) › \(pinboardName).", bundle: .module)
        case .noKind(let kind):
            return Text("Showing only the \(kind.title) type.", bundle: .module)
        case .noMatches:
            return Text("Try a different word.", bundle: .module)
        }
    }

    /// The way back: it clears the layer that emptied the panel. An empty history has none.
    private var action: (label: String, perform: () -> Void)? {
        switch reason {
        case .noHistory:
            nil
        case .emptyPinboard:
            (String(localized: "Show All", bundle: .module), showAll)
        case .noKind:
            (String(localized: "Show All Types", bundle: .module), showAllTypes)
        case .noMatches:
            // Esc clears the search too (nothing else is open with no cards to peek at).
            (String(localized: "Clear Search", bundle: .module) + " esc", clearSearch)
        }
    }
}
