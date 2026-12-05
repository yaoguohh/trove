import AppKit
import SwiftUI

/// Press feedback for every plain button (Tern's `:active`).
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? Theme.Motion.scale : 1)
            .animation(Theme.Motion.ease(Theme.Motion.Duration.press), value: configuration.isPressed)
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

/// Tern's `popIn`: `Motion.scale` + a 3pt nudge resolving on the `out` curve. Plays on
/// appear and again whenever `trigger` changes (a re-summon). `fade` adds opacity for content that
/// isn't already faded in by its window; `nudge` is the start offset (negative = from above).
struct PopInModifier<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    let duration: Double
    let fade: Bool
    let nudge: CGFloat
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown ? 1 : Theme.Motion.scale)
            .offset(y: shown ? 0 : nudge)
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
            withAnimation(Theme.Motion.out(duration)) { shown = true }
        }
    }
}

extension View {
    func popIn<Trigger: Equatable>(trigger: Trigger, duration: Double = Theme.Motion.Duration.appear, fade: Bool = false, nudge: CGFloat = -3) -> some View {
        modifier(PopInModifier(trigger: trigger, duration: duration, fade: fade, nudge: nudge))
    }

    func popIn(duration: Double = Theme.Motion.Duration.appear, fade: Bool = false, nudge: CGFloat = -3) -> some View {
        modifier(PopInModifier(trigger: 0, duration: duration, fade: fade, nudge: nudge))
    }
}

/// Tern's working-state shimmer: a soft band of brighter text sweeping left→right every `period`
/// seconds. Applied to text that is a placeholder for content still loading. No-op under reduced motion.
struct ShimmerModifier: ViewModifier {
    private static let period = 2.0
    @State private var phase: CGFloat = -0.6

    func body(content: Content) -> some View {
        content
            .overlay {
                if !Theme.Motion.reduce {
                    GeometryReader { geo in
                        LinearGradient(
                            colors: [.clear, Theme.Text.t1.opacity(0.75), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: geo.size.width * 0.6)
                        .offset(x: phase * geo.size.width)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                }
            }
            .onAppear {
                guard !Theme.Motion.reduce else { return }
                withAnimation(.linear(duration: Self.period).repeatForever(autoreverses: false)) {
                    phase = 1.2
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
        let outline = ControlButtonOutline(shape: shape)
        configuration.label
            .font(.system(size: Theme.FontSize.callout, weight: .semibold))
            .foregroundStyle(!isEnabled ? Theme.Text.t3 : isPrimary ? Theme.Control.primaryLabel : Theme.Control.label)
            .padding(.horizontal, ControlButtonStyle.padding)
            .frame(height: ControlButtonStyle.height)
            .background(hovering && isEnabled ? Theme.Control.hoverFill : Theme.Control.fill, in: outline)
            .overlay { outline.strokeBorder(Theme.Control.hairline, lineWidth: 1) }
            .contentShape(outline)
            .scaleEffect(configuration.isPressed ? Theme.Motion.scale : 1)
            .animation(Theme.Motion.ease(Theme.Motion.Duration.press), value: configuration.isPressed)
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
