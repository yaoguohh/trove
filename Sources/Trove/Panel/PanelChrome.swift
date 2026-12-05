import AppKit
import SwiftUI

/// The main panel's window class and glass backdrop, kept apart from `PanelController`
/// (which is about showing, hiding and routing keys).
enum PanelChrome {
    /// A clear container holding the dense dark glass behind `content`, both pinned edge-to-edge.
    ///
    /// The glass HIDES background text the way the Dock does. The blur radius is ~constant across
    /// materials; what smears text into an unreadable wash is the material's baked-in fill density,
    /// so this uses the DENSEST dark material, `.hudWindow`, not the thin `.underWindowBackground`
    /// (which let background text read through). Full opacity is intentional: translucency must come
    /// from the material's heavy BLUR, not from alpha — lowering alpha lets the raw, un-blurred desktop
    /// bleed through and background window text becomes legible. The content draws `GlassTint` over
    /// it, which keeps the glass dark over a light desktop. The mask image clips the live blur to the
    /// rounded rect cleanly (`cornerRadius` + `masksToBounds` leaves faint fringing).
    @MainActor
    static func makeGlassContainer(content: NSView, cornerRadius: CGFloat) -> NSView {
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.clear.cgColor
        content.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor

        let glass = makeGlass()
        glass.wantsLayer = true
        glass.maskImage = .roundedMask(cornerRadius: cornerRadius)
        glass.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(glass)
        container.addSubview(content)
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            glass.topAnchor.constraint(equalTo: container.topAnchor),
            glass.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    /// The one glass material, shared by the panel and the status menu: the densest dark material,
    /// blending with what is behind the window, emphasized for extra text suppression.
    @MainActor
    static func makeGlass() -> NSVisualEffectView {
        let glass = NSVisualEffectView(frame: .zero)
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.isEmphasized = true
        return glass
    }
}

/// The glass (`PanelChrome.makeGlass`) as a SwiftUI background: the status menu's and the notice's.
struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        PanelChrome.makeGlass()
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A borderless panel that can become key, so its buttons and Esc work.
class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }

    /// Every text field in the window edits in this one field editor (SwiftUI's own subclass, so it is
    /// adjusted rather than replaced): Trove's text chrome instead of the system accent's caret and
    /// selection.
    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        let editor = super.fieldEditor(createFlag, for: object)
        (editor as? NSTextView)?.applyThemeTextChrome()
        return editor
    }
}

/// A borderless panel that can still become key so the hosted SwiftUI search field receives text;
/// navigation/action keys are intercepted by the controller's window-level event monitor.
final class PanelWindow: KeyablePanel {
    let wheelScroller = PanelWheelScroller()
    private var scrollAxis = PanelScrollAxis()

    override var canBecomeMain: Bool { true }

    // The card row scrolls only sideways. A mouse wheel over it scrolls it here (`PanelWheelScroller`);
    // a vertical trackpad swipe is turned sideways before the window hands it to the view under the
    // pointer (`PanelScrollAxis`).
    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, wheelScroller.scroll(event, in: self) {
            return
        }
        if event.type == .scrollWheel,
           scrollAxis.turnsSideways(
               deltaX: event.scrollingDeltaX,
               deltaY: event.scrollingDeltaY,
               phase: event.phase,
               momentumPhase: event.momentumPhase
           ),
           let sideways = event.turnedSideways() {
            super.sendEvent(sideways)
            return
        }
        super.sendEvent(event)
    }

    // No main-menu Edit menu (menu-bar app), so route ⌘C/⌘X/⌘V/⌘A into the search field here. Only a
    // bare ⌘+letter is taken, so ⌘←/⌘→/⌘⌫/⌘Z still reach `handleKey`'s keyboard model. ⌘C gets here only
    // with part of the search text selected; otherwise the key router copies the selected card. See
    // `EditingShortcuts`.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        EditingShortcuts.route(event) || super.performKeyEquivalent(with: event)
    }
}

extension NSImage {
    /// A black rounded-rect mask whose corners are protected by cap insets, so assigning it to
    /// `NSVisualEffectView.maskImage` (resizingMode `.stretch`) rounds the blur at any panel
    /// size without distorting the corner arcs.
    static func roundedMask(cornerRadius radius: CGFloat) -> NSImage {
        let diameter = radius * 2 + 1
        let image = NSImage(size: NSSize(width: diameter, height: diameter), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

extension NSWindow {
    /// Fade a window that was ordered in at alpha 0 up to full opacity, on the opacity curve (`ease`) and
    /// the entrance duration. Only alpha animates: a window backed by a behind-window blur must never
    /// move or resize per frame.
    func fadeIn() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Theme.Motion.Duration.appear
            context.timingFunction = Theme.Motion.easeTiming
            animator().alphaValue = 1
        }
    }
}

extension NSView {
    /// Tern's popIn — from `Motion.scale` and `nudge` points lower, on the `out` curve — played by Core
    /// Animation on this view's layer. The render server interpolates it, so its frames cost the main
    /// thread nothing; SwiftUI's `popIn` on the panel content re-rendered the whole panel every frame
    /// and halved the frame rate. Skipped under reduced motion, where the window's fade is the entrance.
    func popIn(nudge: CGFloat) {
        guard let layer, !Theme.Motion.reduce else { return }
        // A layer transform pivots on the anchor point; scale about the center instead. The superlayer
        // is unflipped (y up), so "lower" is a negative y.
        let center = CGPoint(
            x: bounds.width * (0.5 - layer.anchorPoint.x),
            y: bounds.height * (0.5 - layer.anchorPoint.y)
        )
        var from = CATransform3DMakeTranslation(center.x, center.y - nudge, 0)
        from = CATransform3DScale(from, Theme.Motion.scale, Theme.Motion.scale, 1)
        from = CATransform3DTranslate(from, -center.x, -center.y, 0)
        let animation = CABasicAnimation(keyPath: "transform")
        animation.fromValue = NSValue(caTransform3D: from)
        animation.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        animation.duration = Theme.Motion.Duration.appear
        animation.timingFunction = Theme.Motion.outTiming
        layer.add(animation, forKey: "popIn")
    }
}

extension NSScreen {
    /// `screen`, else the main screen, else any screen; nil only with no display at all.
    static func preferring(_ screen: NSScreen?) -> NSScreen? {
        screen ?? .main ?? screens.first
    }
}
