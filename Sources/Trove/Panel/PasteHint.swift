import SwiftUI

/// What Return does with the selected card, at the toolbar's right end, read when the panel shows
/// (`PasteDestination`): "Paste to [icon] Safari ↩"; "Copy Only ↩" while Trove may not paste, a gray text
/// button into the Accessibility guide; "Copy ↩" with no app to paste into. All three in a gray text
/// button's type (`TextButtonText`), its parts the toast's spacing apart (docs/DESIGN.md "间距"); the text
/// stays on the same edges whether it is a button or not, the button's hover pane reaching past it.
struct PasteHint: View {
    let destination: PasteDestination
    let grantAccessibility: () -> Void

    /// The longest an app's name gets before it is cut short at its end.
    static let nameWidth: CGFloat = 160
    /// The target app's icon, its visible rounded square.
    static let iconSize: CGFloat = 16

    var body: some View {
        switch destination {
        case .app(let target):
            HStack(spacing: Toast.spacing) {
                Text("Paste to", bundle: .module)
                AppIconImage(image: target.application.icon ?? NSImage(), size: Self.iconSize)
                Text(verbatim: target.localizedName)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: Self.nameWidth)
                    .fixedSize()
                returnKey
            }
            .modifier(HintText())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Paste to", bundle: .module) + Text(verbatim: " \(target.localizedName)"))
        case .clipboardOnly:
            Button(action: grantAccessibility) {
                HStack(spacing: Toast.spacing) {
                    // As in the status menu's row for the same permission; only the icon carries warn.
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(Theme.Semantic.warn)
                    Text("Copy Only", bundle: .module)
                    returnKey
                }
            }
            .buttonStyle(.text)
            .fixedSize()
            .padding(.horizontal, -TextButtonStyle.padding)
            .help(String(localized: "Turn On Auto-Paste", bundle: .module))
            .accessibilityLabel(Text("Copy Only", bundle: .module))
        case .clipboard:
            HStack(spacing: Toast.spacing) {
                Text("Copy", bundle: .module)
                returnKey
            }
            .modifier(HintText())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Copy", bundle: .module))
        }
    }

    private var returnKey: some View {
        Text(verbatim: KeyCodeNames.returnKey)
    }
}

/// The hint's type where it isn't a button: a text button's, on the same edges as the button's text.
private struct HintText: ViewModifier {
    func body(content: Content) -> some View {
        content
            .modifier(TextButtonText(hovering: false))
            .fixedSize()
            .padding(.horizontal, -TextButtonStyle.padding)
    }
}
