import SwiftUI

/// A compact rounded key-cap badge, e.g. ⌘1: the panel's quick-paste numbers, in place of a card's time.
struct KeyCapView: View {
    let symbol: String

    var body: some View {
        Text(symbol)
            .font(.system(size: Theme.FontSize.subheadline, weight: .medium, design: .rounded))
            .frame(minWidth: 15, minHeight: 19)
            .padding(.horizontal, 3)
            .foregroundStyle(Theme.Text.t1)
            .background(Theme.Line.l1, in: RoundedRectangle(cornerRadius: Theme.Radius.keycap, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.keycap, style: .continuous)
                    .strokeBorder(Theme.Line.l2, lineWidth: 1)
            }
    }
}
