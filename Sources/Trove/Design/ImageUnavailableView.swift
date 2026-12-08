import SwiftUI

/// What every image surface (card, peek, inspector) shows when the clip's file is gone.
struct ImageUnavailableView: View {
    /// The symbol's visible height: a symbol this large is sized by its frame, not a font size
    /// (docs/DESIGN.md "对齐").
    let symbolHeight: CGFloat
    /// A `Theme.FontSize` step.
    let textSize: CGFloat

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "photo")
                .resizable()
                .scaledToFit()
                .fontWeight(.medium)
                .frame(height: symbolHeight)
                .foregroundStyle(Theme.Text.t3)
            // The words are t2: a glass card over a light desktop takes t3 down to 1.5:1 (docs/adr/cards.md).
            Text("Image unavailable", bundle: .module)
                .font(.system(size: textSize, weight: .semibold))
                .foregroundStyle(Theme.Text.t2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
