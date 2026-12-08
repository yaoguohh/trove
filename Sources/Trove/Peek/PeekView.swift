import SwiftUI

/// The bubble's presentation state, kept by the controller: a counter it bumps on each show so the
/// bubble view replays its entrance, and whether the pointer is over the bubble, which it clears on
/// each show because a window ordered out gets no hover exit.
@MainActor
final class PeekPopState: ObservableObject {
    @Published var generation = 0
    @Published var hovering = false
}

/// The bubble's SwiftUI content: the selected clip in a rounded card with a tail. The controller
/// closes the bubble on any selection change, so it only ever shows the card it was opened on.
struct PeekView: View {
    @Environment(\.clipFiles) private var files
    @ObservedObject var model: PanelViewModel
    @ObservedObject var pop: PeekPopState
    let expand: (Clip) -> Void

    var body: some View {
        Group {
            if let item = model.selectedItem {
                bubble(for: item)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Clear gutter around the bubble so the drop shadow has room (window is borderless/clear).
        .padding(PeekController.shadowMargin)
    }

    private func bubble(for item: Clip) -> some View {
        let tail = PeekController.tailHeight
        return ZStack {
            BubbleTailShape(tailHeight: tail).fill(Theme.Surface.card)
            BubbleTailShape(tailHeight: tail).stroke(Theme.Line.l2, lineWidth: 1)
            content(for: item)
                .padding(PeekController.contentInset)
                .padding(.bottom, tail) // keep content clear of the tail notch
        }
        // Over the content's top-right corner, only while the pointer is over the bubble: at rest the
        // content has the bubble's whole width (docs/adr/panel.md).
        .overlay(alignment: .topTrailing) {
            expandHint(item)
                .opacity(pop.hovering ? 1 : 0)
                .animation(Theme.Motion.ease, value: pop.hovering)
        }
        .compositingGroup()
        .shadow(Theme.Shadow.floating)
        .popIn(trigger: pop.generation, nudge: Theme.Motion.Nudge.small)
        // The WHOLE bubble is the expand affordance: a clear overlay button (the proven click path in
        // this non-activating panel) so a tap anywhere opens the inspector, with no bulky control.
        .overlay {
            Button { expand(item) } label: { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .help(String(localized: "Open Full Preview", bundle: .module))
        }
        .onHover { pop.hovering = $0 }
    }

    /// A small ↗/⤢ glyph hinting the peek is clickable-to-expand. ↗ for a single URL (opens the
    /// browser), the in-place expand glyph otherwise (opens the inspector) — mirroring what the
    /// tap will actually do via `PanelController.showInspector`. On a `FloatingDisc` concentric with
    /// the bubble's top-right corner; the click itself goes to the bubble.
    private func expandHint(_ item: Clip) -> some View {
        let opensInBrowser: Bool
        if case .openURL = InspectorRenderer.expandAction(for: item.text, kind: item.kind) {
            opensInBrowser = true
        } else {
            opensInBrowser = false
        }
        return Image(systemName: opensInBrowser ? "arrow.up.right" : "arrow.up.left.and.arrow.down.right")
            .font(.system(size: Theme.FontSize.subheadline, weight: .semibold))
            .floatingDisc()
            .padding([.top, .trailing], PeekController.hintInset)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private func content(for item: Clip) -> some View {
        if item.kind == .image, let image = ImageCache.image(for: item, in: files) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if item.kind == .image {
            ImageUnavailableView(symbolHeight: 24, textSize: Theme.FontSize.callout)
        } else {
            PeekController.bubbleText(for: item)
                .foregroundStyle(Theme.Text.t1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        }
    }

}

/// A rounded-rectangle bubble with a Dock-tooltip-style tail at its bottom-center, as ONE outline. The
/// macOS Dock label tail is drawn privately (no public API; NSPopover is the only system "bubble with
/// arrow" but it steals key focus, which would break the panel's keyboard model) — so we replicate the
/// look: the bottom edge flows into the tail through a smooth ogee (the base junctions are tangent to the
/// bottom edge → a soft concave fillet, not a hard triangle), narrowing to a soft point. The body has
/// continuous corners like every other rounded surface (`style: .continuous`), and the tail is unioned
/// onto it, so fill and stroke share one seamless silhouette.
struct BubbleTailShape: Shape {
    var cornerRadius: CGFloat = Theme.Radius.panel
    var tailWidth: CGFloat = 26
    var tailHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        let bottom = rect.maxY - tailHeight   // the body's bottom edge = the tail's base
        let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: bottom - rect.minY)
        let radius = min(cornerRadius, min(body.width, body.height) / 2)
        let tip = rect.maxY
        let midX = rect.midX
        let half = tailWidth / 2

        // From the base on the bottom edge to the soft point and back. control1 sits ON the bottom edge
        // so the curve leaves the base horizontally (a tangent fillet that merges into the body);
        // control2 partway down the side gives a soft, non-blunt tip. The tail closes 1pt inside the
        // body, so the union leaves no sliver along the shared edge.
        var tail = Path()
        tail.move(to: CGPoint(x: midX + half, y: bottom))
        tail.addCurve(
            to: CGPoint(x: midX, y: tip),
            control1: CGPoint(x: midX + half * 0.45, y: bottom),
            control2: CGPoint(x: midX + half * 0.22, y: bottom + tailHeight * 0.55)
        )
        tail.addCurve(
            to: CGPoint(x: midX - half, y: bottom),
            control1: CGPoint(x: midX - half * 0.22, y: bottom + tailHeight * 0.55),
            control2: CGPoint(x: midX - half * 0.45, y: bottom)
        )
        tail.addLine(to: CGPoint(x: midX - half, y: bottom - 1))
        tail.addLine(to: CGPoint(x: midX + half, y: bottom - 1))
        tail.closeSubpath()

        return Path(roundedRect: body, cornerRadius: radius, style: .continuous).union(tail)
    }
}
