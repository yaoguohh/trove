import AppKit
import SwiftUI

/// Single source of truth for Trove's look: every color, type size, radius, shadow and motion value a
/// view uses is a token here (docs/DESIGN.md has the rules and the few exceptions). The palette is
/// "anthracite", from the Tern design system: cool blue-gray neutrals with one warm ember accent,
/// expressed as ladders — surface, text, line, accent — so every state change is one step up a
/// ladder. Trove is dark-only (AppDelegate pins `.darkAqua`), so each token has exactly one value.
enum Theme {
    /// Surfaces step lighter as they rise: coal → card → raise.
    enum Surface {
        /// Ground: inspector background. Also the glass's tint (`Glass.tint`), which a dragged card's
        /// image is laid on, so the pane of glass still reads over other apps (docs/adr/cards.md).
        static let coal = Color(hex: 0x121419)
        /// Opaque panes: the peek bubble, the welcome window's permission card, the status menu's ground
        /// (docs/adr/menu-bar-and-settings.md).
        static let card = Color(hex: 0x1A1E25)
        /// A small control laid over content (`FloatingDisc`): the rename button on a card, the peek
        /// bubble's expand hint.
        static let raise = Color(hex: 0x252932)
        /// A clip card on the panel's glass, as Tern's dark cards: the text color at 6%, so the glass
        /// shows through and the card reads as a lighter pane of it rather than a dark hole.
        static let glassCard = Text.t1.opacity(0.06)
        /// A hovered or selected clip card: one step up.
        static let glassCardRaised = Text.t1.opacity(0.09)
        /// A group sunk into the status menu's `card` ground: `coal` at 60%, five steps darker, edged
        /// with an `l1` hairline (docs/adr/menu-bar-and-settings.md). The menu is opaque, so its groups can sink where a clip
        /// card on glass would read as a hole.
        static let sunken = coal.opacity(0.6)
        /// The plate behind a link's favicon. Favicons are drawn for light browser chrome, so a dark
        /// one would vanish on `card`; this is the only light surface in the app.
        static let faviconPlate = Color.white.opacity(0.92)
    }

    /// The glass behind the panel and the copied notice, as Tern's: the material blurs what is behind
    /// the window, and the ground color covers it. The material alone turns light over a light desktop
    /// (#A7A2AB over white), where the text ladder, made for a dark ground, washes out. Tern has two
    /// strengths and so does Trove; `GlassTint` draws them, opaque when the system asks for less
    /// transparency or more contrast.
    enum Glass {
        static let tint = Surface.coal
        /// The panel, summoned over other apps like Tern's windows and quick terminal. Over this
        /// material, 64% looks the same as Tern's window glass at its default settings (measured over
        /// white, gray and black: #47484C, #2F3136, #13151B).
        static let windowOpacity = 0.64
        /// The copied notice, as Tern's menus and popovers (`--pop-glass`). The status menu had it too
        /// until it turned opaque (docs/adr/menu-bar-and-settings.md): its lighter ground, with a light desktop showing through,
        /// left the update pill's ember under 4.5:1.
        static let popOpacity = 0.88
    }

    /// Three text tiers.
    enum Text {
        static let t1 = Color(hex: 0xD4D8E4)   // primary
        static let t2 = Color(hex: 0x9CA3B5)   // secondary
        static let t3 = Color(hex: 0x6B7280)   // labels / icons / footers
    }

    /// Type sizes: the macOS text styles at their default sizes, nothing in between, and nothing
    /// readable under `subheadline`. SF Symbols set by a font take these too. The card sizes pick from
    /// them (`CardMetrics`, docs/adr/cards.md).
    enum FontSize {
        static let subheadline: CGFloat = 11
        static let callout: CGFloat = 12
        static let body: CGFloat = 13
        static let title3: CGFloat = 15
        static let title2: CGFloat = 17
    }

    /// White-alpha ladder for hover fills and hairlines. A hairline is a 1pt stroke of `l2`, never a
    /// border, so it never shifts layout.
    enum Line {
        static let l1 = Color.white.opacity(0.07)   // hover fill, a button's pane
        static let l2 = Color.white.opacity(0.10)   // hairline, selected fill
        static let l3 = Color.white.opacity(0.15)   // strong hairline (active control)
        static let l4 = Color.white.opacity(0.24)   // separators / grips, selected text
        /// Top inner highlight on raised surfaces (Tern's `--glass-hi` in dark).
        static let glassHi = Color.white.opacity(0.05)
    }

    /// The alpha steps for tinting an identity hue into a fill or a line, so every tinted surface in the
    /// app reads at the same strength. Warm colors never fill (docs/DESIGN.md "强调色与着色"): `fill` is
    /// only the placeholder behind a source app that has no icon of its own (a link without a site icon
    /// gets a neutral `l1` one, docs/adr/cards.md).
    enum Tint {
        static let fill = 0.16
    }

    /// The one accent, ember, and only for "now": the selection, a new version, the one primary action,
    /// a search match, a shortcut being recorded. Never a second brand hue, and never a fill: ember is a line, a
    /// label or an icon (docs/adr/visual.md).
    static let accent = Color(hex: 0xE8734A)        // ember: lines and icons — the selected card, recording
    /// The accent ladder.
    enum Accent {
        /// Ember one step lighter on the same hue, for a primary button's label. Plain ember on the
        /// button's neutral pane (`Control.fill`) fell to 4.1:1 on the status menu's glass, back when it was
        /// glass; this one's worst case now is the pane hovered on `card`, 5.3:1. Only for button labels.
        static let label = Color(hex: 0xFC8A62)
        static let highlight = Theme.accent.opacity(0.28)          // search-match highlight
    }

    /// Semantic colors are independent of the accent and only color icons.
    enum Semantic {
        /// Amber, toward yellow so it can't pass for ember (OKLCH hue 78 against ember's 40).
        static let warn = Color(hex: 0xEFB146)
    }

    /// The identity hues: anthracite's bright terminal hues with their chroma raised to 0.125–0.16 in
    /// OKLCH (docs/adr/visual.md). As the terminal set, blue, teal and purple were half as vivid as red and read
    /// as gray on an 11pt dot. Pinboards pick one by name; a source app without a readable icon gets
    /// one by its name's hash.
    /// Never used for chrome or state — that is the accent's job. There is no orange: it was the
    /// accent itself, so an orange pinboard read as selected (pinboards stored as "orange" show yellow).
    enum Hue {
        static let red = Color(hex: 0xF27169)
        static let yellow = Color(hex: 0xF3CE4B)
        static let green = Color(hex: 0x82C764)
        static let teal = Color(hex: 0x38CBB4)
        static let blue = Color(hex: 0x50A4F1)
        static let purple = Color(hex: 0xCA85E2)
        /// Only for pinboards created before v1.2.0, whose stored color name is "pink".
        static let pink = Color(hex: 0xF080B8)

        static let all = [red, yellow, green, teal, blue, purple]
    }

    /// Fixed radii, smallest to largest. App-style icons are the one exception: they use the macOS
    /// icon squircle, whose radius is a fraction of the icon's size (`icon(size:)`).
    enum Radius {
        static let keycap: CGFloat = 4
        static let chip: CGFloat = 6
        static let control: CGFloat = 8
        static let media: CGFloat = 10      // an image inset in a card
        static let card: CGFloat = 14
        static let panel: CGFloat = 16

        static func icon(size: CGFloat) -> CGFloat { size * 0.22 }
    }

    /// Buttons (`ControlButtonStyle`): a neutral pane from the line ladder whatever the action, so warm
    /// colors never fill. The window's one primary action colors only its label, ember.
    enum Control {
        static let fill = Line.l1
        /// One step up the ladder under the pointer (docs/DESIGN.md "悬停").
        static let hoverFill = Line.l2
        static let hairline = Line.l2
        static let label = Text.t1
        static let primaryLabel = Accent.label
    }

    /// Shadows by elevation. Everything that casts one uses one of these.
    enum Shadow {
        static let lifted = ShadowStyle(opacity: 0.26, radius: 18, y: 8)     // a dragged pinboard chip
        static let floating = ShadowStyle(opacity: 0.55, radius: 16, y: 6)   // the peek bubble

        /// A small app-style badge (source icon, favicon), proportional to its size.
        static func badge(size: CGFloat) -> ShadowStyle {
            ShadowStyle(opacity: 0.12, radius: size * 0.13, y: size * 0.06)
        }
    }

    /// Two curves only. `ease` moves color/opacity; `out` moves position/scale/size. Entrances are
    /// `scale` + a `Nudge`; presses are `scale`. When the system asks for reduced motion, what moves or
    /// scales doesn't animate (the `out` helpers, `press`, `spring` return nil or 0, and the entrances
    /// keep only their fade), while color and opacity still ease: a fade is not motion
    /// (docs/adr/visual.md).
    enum Motion {
        static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

        /// The only durations in the app, in seconds.
        enum Duration {
            static let press = 0.12
            static let fade = 0.15      // color / opacity; a window fading out
            static let appear = 0.18    // entrances: a window fading in, popIn
            static let move = 0.2       // position / scale / size
            static let reflow = 0.22    // cards entering / leaving a list
            static let slow = 0.3       // long travel: scroll-to, the empty history rising in
            static let linger = 0.6     // a mark that shows for a moment and goes: a card's echo
            static let dwell = 1.2      // a notice after the panel has gone, before it fades
        }

        /// Color and opacity, under reduced motion too.
        static var ease: Animation { ease(Duration.fade) }
        static func ease(_ duration: Double) -> Animation {
            .timingCurve(0.2, 0.7, 0.2, 1, duration: duration)
        }
        /// Position, scale and size; nil (the change lands at once) under reduced motion.
        static func out(_ duration: Double = Duration.move) -> Animation? {
            out(duration, reduce: reduce)
        }
        static func out(_ duration: Double, reduce: Bool) -> Animation? {
            reduce ? nil : .timingCurve(0.16, 1, 0.3, 1, duration: duration)
        }
        /// A press scaling to `scale`; under reduced motion the button goes down at once.
        static var press: Animation? { press(reduce: reduce) }
        static func press(reduce: Bool) -> Animation? {
            reduce ? nil : ease(Duration.press)
        }
        /// Gesture-driven motion (`Drag`) keeps a physical spring.
        private static func spring(response: Double, dampingFraction: Double) -> Animation? {
            reduce ? nil : .spring(response: response, dampingFraction: dampingFraction)
        }
        /// An `NSAnimationContext` duration for movement (scrolling) on `outTiming`: 0 under reduced
        /// motion. A window's alpha fade takes its `Duration` as it is, as `ease` does.
        static func outSeconds(_ duration: Double, reduce: Bool = Motion.reduce) -> Double {
            reduce ? 0 : duration
        }
        static var easeTiming: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.2, 0.7, 0.2, 1) }
        static var outTiming: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1) }

        /// Pressed buttons and arriving content start at this scale.
        static let scale: CGFloat = 0.97
        /// How far a card's echo spreads out from its edge (`CardEchoRing`).
        static let echoSpread: CGFloat = 8
        /// How big a pinboard chip's dot grows for a moment when the chip receives a card.
        static let pulse: CGFloat = 1.35

        /// The shortcut recorder shaking its head at a key it can't take: `swings` swings left and
        /// right, from `distance` points dying out to none.
        enum Shake {
            static let distance: CGFloat = 5
            static let swings: CGFloat = 3
        }

        /// A card entering or leaving the row: from `scale` and `Nudge.medium` lower on the way in, to
        /// `scale` on the way out, timed by the row's `out` animation. Under reduced motion it only fades,
        /// on its own `ease`, since the row's change then has no animation: the neighbors land at once
        /// and the card's slot dissolves.
        static var cardTransition: AnyTransition { cardTransition(reduce: reduce) }
        static func cardTransition(reduce: Bool) -> AnyTransition {
            if reduce { return .opacity.animation(ease(Duration.reflow)) }
            return .asymmetric(
                insertion: .opacity.combined(with: .scale(scale: scale)).combined(with: .offset(y: Nudge.medium)),
                removal: .opacity.combined(with: .scale(scale: scale))
            )
        }

        /// A toast arriving in the panel's toolbar from `scale`, and fading away; timed by the toolbar's
        /// `out` animation. Under reduced motion it only fades, on its own `ease`.
        static var toastTransition: AnyTransition { toastTransition(reduce: reduce) }
        static func toastTransition(reduce: Bool) -> AnyTransition {
            if reduce { return .opacity.animation(ease(Duration.appear)) }
            return .asymmetric(insertion: .opacity.combined(with: .scale(scale: scale)), removal: .opacity)
        }

        /// How far arriving content starts from where it lands.
        enum Nudge {
            /// The status menu dropping from the menu bar; the peek bubble.
            static let small: CGFloat = 3
            /// The panel's content and a card entering the row, rising.
            static let medium: CGFloat = 4
            /// The empty history, rising in on `slow`.
            static let large: CGFloat = 6
        }

        /// Dragging a pinboard chip to reorder it, the one gesture-driven motion: the chip lifts (to
        /// `liftScale`), the others make room, and it drops into its slot.
        enum Drag {
            static let liftScale: CGFloat = 1.05
            static var lift: Animation? { Motion.spring(response: 0.25, dampingFraction: 0.72) }
            static var makeRoom: Animation? { Motion.spring(response: 0.3, dampingFraction: 0.78) }
            static var drop: Animation? { Motion.spring(response: 0.3, dampingFraction: 0.8) }
        }

        /// The working-state shimmer over a link title still loading: a band `band` of the text's width,
        /// `t1` at `highlight` in its middle, sweeping across `sweep` (in text widths) every `period`
        /// seconds.
        enum Shimmer {
            static let period = 2.0
            static let band: CGFloat = 0.6
            static let highlight = 0.75
            static let sweep: ClosedRange<CGFloat> = -0.6...1.2
            /// One sweep at an even pace, over and over.
            static var cycle: Animation { .linear(duration: period).repeatForever(autoreverses: false) }
        }
    }
}

struct ShadowStyle {
    let opacity: Double
    let radius: CGFloat
    let y: CGFloat
}

extension View {
    func shadow(_ style: ShadowStyle) -> some View {
        shadow(color: .black.opacity(style.opacity), radius: style.radius, x: 0, y: style.y)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
