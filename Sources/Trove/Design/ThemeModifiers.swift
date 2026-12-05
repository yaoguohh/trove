import AppKit
import SwiftUI

/// Press feedback for every plain button (Tern's `:active`).
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? Theme.Motion.scale : 1)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}

/// The tint over the glass (`Theme.Glass`), between the material and the content, at one of the glass
/// strengths. Opaque under Reduce Transparency or Increase Contrast, as Tern's glass is; these two
/// accessibility settings are the only environment the design reads.
struct GlassTint: View {
    let opacity: Double
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Theme.Glass.tint.opacity(reduceTransparency || contrast == .increased ? 1 : opacity)
    }
}

/// Tern's `popIn`: `Motion.scale` + a nudge resolving on the `out` curve. Plays on
/// appear and again whenever `trigger` changes (a re-summon). `fade` adds opacity for content that
/// isn't already faded in by its window; `nudge` is the start offset (negative = from above). Under
/// reduced motion only the fade plays, on `ease`.
struct PopInModifier<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    let duration: Double
    let fade: Bool
    let nudge: CGFloat
    @State private var shown = false

    func body(content: Content) -> some View {
        let still = shown || Theme.Motion.reduce
        content
            .scaleEffect(still ? 1 : Theme.Motion.scale)
            .offset(y: still ? 0 : nudge)
            .opacity(fade && !shown ? 0 : 1)
            .onAppear(perform: play)
            .onChange(of: trigger) { play() }
    }

    private func play() {
        // Two transactions: reset without animation, then animate in on the next turn of the run
        // loop — a same-transaction false→true collapses to a no-op.
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) { shown = false }
        DispatchQueue.main.async {
            withAnimation(Theme.Motion.out(duration) ?? Theme.Motion.ease(duration)) { shown = true }
        }
    }
}

extension View {
    func popIn<Trigger: Equatable>(trigger: Trigger, duration: Double = Theme.Motion.Duration.appear, fade: Bool = false, nudge: CGFloat) -> some View {
        modifier(PopInModifier(trigger: trigger, duration: duration, fade: fade, nudge: nudge))
    }

    func popIn(duration: Double = Theme.Motion.Duration.appear, fade: Bool = false, nudge: CGFloat) -> some View {
        modifier(PopInModifier(trigger: 0, duration: duration, fade: fade, nudge: nudge))
    }

    /// Opacity only, on the `ease` curve, when the view appears: for content that arrives without moving.
    func fadeIn(duration: Double = Theme.Motion.Duration.appear) -> some View {
        modifier(FadeInModifier(duration: duration))
    }
}

/// See `fadeIn(duration:)`.
private struct FadeInModifier: ViewModifier {
    let duration: Double
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .onAppear {
                // As `PopInModifier`: animate on the next turn, or the change collapses to a no-op.
                DispatchQueue.main.async {
                    withAnimation(Theme.Motion.ease(duration)) { shown = true }
                }
            }
    }
}

/// Tern's working-state shimmer: a soft band of brighter text sweeping left→right (`Motion.Shimmer`).
/// Applied to text that is a placeholder for content still loading. It doesn't play under reduced
/// motion: the text shows its working state in `t2` there instead (`LinkCardBody`).
struct ShimmerModifier: ViewModifier {
    private typealias Shimmer = Theme.Motion.Shimmer
    @State private var phase = Shimmer.sweep.lowerBound

    func body(content: Content) -> some View {
        content
            .overlay {
                if !Theme.Motion.reduce {
                    GeometryReader { geo in
                        LinearGradient(
                            colors: [.clear, Theme.Text.t1.opacity(Shimmer.highlight), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: geo.size.width * Shimmer.band)
                        .offset(x: phase * geo.size.width)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
            }
            .onAppear {
                guard !Theme.Motion.reduce else { return }
                withAnimation(.linear(duration: Shimmer.period).repeatForever(autoreverses: false)) {
                    phase = Shimmer.sweep.upperBound
                }
            }
    }
}

extension View {
    @ViewBuilder
    func shimmer(_ active: Bool) -> some View {
        if active {
            modifier(ShimmerModifier())
        } else {
            self
        }
    }
}

/// Every text button: a neutral pane of the line ladder (`Theme.Control`) with a hairline, one step up
/// under the pointer, pressed to `Motion.scale`. `isPrimary` — the window's one primary action — colors
/// the label and its icon ember (`Accent.label`); nothing else changes. `shape` only changes the
/// pane's outline.
struct ControlButtonStyle: ButtonStyle {
    static let height: CGFloat = 28
    static let padding: CGFloat = 12
    /// Its label's type; what the label's words are centered by (`inkCentered`).
    static let font = NSFont.systemFont(ofSize: Theme.FontSize.callout, weight: .semibold)

    let isPrimary: Bool
    var shape: ControlButtonShape = .roundedRectangle

    func makeBody(configuration: Configuration) -> some View {
        ControlButtonFace(configuration: configuration, isPrimary: isPrimary, shape: shape)
    }
}

/// The outline of a `ControlButtonStyle` pane.
enum ControlButtonShape {
    /// `Radius.control`: buttons in a window's content.
    case roundedRectangle
    /// A button that stands alone among icon buttons: the status menu's update pill.
    case capsule
}

private struct ControlButtonFace: View {
    let configuration: ButtonStyleConfiguration
    let isPrimary: Bool
    let shape: ControlButtonShape
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(Font(ControlButtonStyle.font))
            .foregroundStyle(!isEnabled ? Theme.Text.t3 : isPrimary ? Theme.Control.primaryLabel : Theme.Control.label)
            .controlPane(shape, lifted: hovering && isEnabled)
            .scaleEffect(configuration.isPressed ? Theme.Motion.scale : 1)
            .animation(Theme.Motion.press, value: configuration.isPressed)
            .onHover { hovering = $0 }
            .animation(Theme.Motion.ease, value: hovering)
    }
}

/// A `ControlButtonShape` as a shape the hairline can be stroked inside of.
private struct ControlButtonOutline: InsettableShape {
    let shape: ControlButtonShape
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        switch shape {
        case .roundedRectangle:
            return RoundedRectangle(cornerRadius: max(Theme.Radius.control - inset, 0), style: .continuous).path(in: rect)
        case .capsule:
            return Capsule().path(in: rect)
        }
    }

    func inset(by amount: CGFloat) -> ControlButtonOutline {
        var outline = self
        outline.inset += amount
        return outline
    }
}

extension ButtonStyle where Self == ControlButtonStyle {
    static func control(isPrimary: Bool = false, shape: ControlButtonShape = .roundedRectangle) -> ControlButtonStyle {
        ControlButtonStyle(isPrimary: isPrimary, shape: shape)
    }
}

extension View {
    /// A `ControlButtonStyle` pane around the content: its padding and height, the `Control.fill` pane
    /// (`hoverFill` when `lifted`) and the hairline. For things that sit on the same pane as a button,
    /// such as a toast.
    func controlPane(_ shape: ControlButtonShape, lifted: Bool) -> some View {
        let outline = ControlButtonOutline(shape: shape)
        return padding(.horizontal, ControlButtonStyle.padding)
            .frame(height: ControlButtonStyle.height)
            .background(lifted ? Theme.Control.hoverFill : Theme.Control.fill, in: outline)
            .overlay { outline.strokeBorder(Theme.Control.hairline, lineWidth: 1) }
            .contentShape(outline)
    }
}

/// The disc a small control floats on over content, shown while the pointer is over that content: a
/// card's rename button and the peek bubble's expand hint. `Surface.raise` with a hairline, under a
/// `t2` glyph.
enum FloatingDisc {
    static let size: CGFloat = 22
}

extension View {
    /// Sets the glyph on a `FloatingDisc`.
    func floatingDisc() -> some View {
        foregroundStyle(Theme.Text.t2)
            .frame(width: FloatingDisc.size, height: FloatingDisc.size)
            .background(Theme.Surface.raise, in: Circle())
            .overlay { Circle().strokeBorder(Theme.Line.l2, lineWidth: 1) }
    }
}

/// A text button with no pane: gray `callout` text that steps up to `t1` on an `l1` pane under the
/// pointer (docs/DESIGN.md "悬停"), pressed to `Motion.scale`. The status menu's footer and the empty
/// panel's way back.
struct TextButtonStyle: ButtonStyle {
    /// The hover pane reaches this far past the text on each side: lay out the text, not the pane, on a
    /// content edge.
    static let padding: CGFloat = 6
    static let height: CGFloat = 24
    /// Its type, before the figures are made tabular (`TextButtonText`); what its words are centered by
    /// (`inkCentered`).
    static let font = NSFont.systemFont(ofSize: Theme.FontSize.callout)

    func makeBody(configuration: Configuration) -> some View {
        TextButtonFace(configuration: configuration)
    }
}

private struct TextButtonFace: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false

    var body: some View {
        configuration.label
            .modifier(TextButtonText(hovering: hovering))
            .background(hovering ? Theme.Line.l1 : Color.clear,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? Theme.Motion.scale : 1)
            .animation(Theme.Motion.press, value: configuration.isPressed)
            .onHover { hovering = $0 }
            .animation(Theme.Motion.ease, value: hovering)
    }
}

/// A text button's type and the room for its hover pane; also for the same text where it can't be
/// clicked (the status menu's version number in a development build).
struct TextButtonText: ViewModifier {
    let hovering: Bool

    func body(content: Content) -> some View {
        content
            .font(Font(TextButtonStyle.font).monospacedDigit())
            .foregroundStyle(hovering ? Theme.Text.t1 : Theme.Text.t2)
            .padding(.horizontal, TextButtonStyle.padding)
            .frame(height: TextButtonStyle.height)
    }
}

extension ButtonStyle where Self == TextButtonStyle {
    static var text: TextButtonStyle { TextButtonStyle() }
}

extension NSTextView {
    /// Trove's text chrome in place of the system accent: a `t1` insertion point and an `l4` selection
    /// under `t1` text. Every text view takes it: the field editor of Trove's panels (`KeyablePanel`)
    /// and the inspector's text.
    func applyThemeTextChrome() {
        insertionPointColor = NSColor(Theme.Text.t1)
        selectedTextAttributes = [
            .backgroundColor: NSColor(Theme.Line.l4),
            .foregroundColor: NSColor(Theme.Text.t1)
        ]
    }
}
