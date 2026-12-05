import SwiftUI

/// A card the panel points out once: the first card at the first show after a fresh install, and a card
/// ⌘Z brought back (docs/DESIGN.md "动效"). `serial` tells one echo from the next; `delay` waits out what
/// comes first, the panel's entrance or the scroll to the card.
struct CardEcho: Equatable {
    let clipID: Clip.ID
    let serial: Int
    let delay: Double
}

/// The echo drawn around a selected card: its ember line, copied, spreading `Motion.echoSpread` out from
/// the card's edge as it fades, once (`linger`, `out`). Under reduced motion it doesn't spread: the copy
/// sits just outside the line, so the line reads thicker for a moment, and fades (`ease`).
struct CardEchoRing: View {
    let echo: CardEcho?
    let cornerRadius: CGFloat
    let lineWidth: CGFloat
    /// 0: on the card's edge, fully there; 1: spread and gone, which is also where it rests.
    @State private var phase: CGFloat = 1

    var body: some View {
        let spread = Theme.Motion.reduce ? lineWidth : Theme.Motion.echoSpread * phase
        RoundedRectangle(cornerRadius: cornerRadius + spread, style: .continuous)
            .strokeBorder(Theme.accent, lineWidth: lineWidth)
            .padding(-spread)
            .opacity(1 - phase)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            // A restored card arrives with its echo set; the first card is already there when it is set.
            .onAppear(perform: play)
            .onChange(of: echo) { play() }
    }

    private func play() {
        guard let echo else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + echo.delay) {
            // As `popIn`: back to the edge without animation, then out on the next turn of the run loop.
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) { phase = 0 }
            DispatchQueue.main.async {
                let linger = Theme.Motion.Duration.linger
                withAnimation(Theme.Motion.out(linger) ?? Theme.Motion.ease(linger)) { phase = 1 }
            }
        }
    }
}
