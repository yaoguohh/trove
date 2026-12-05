import SwiftUI

struct HistorySearchField: View {
    @Binding var query: String
    /// The chosen type, shown as a token before the text (nil: every type). Its × clears it.
    var kind: ClipKind?
    /// The selected pinboard's name (nil: the whole history). The search runs inside it, and the
    /// placeholder says so.
    var pinboardName: String?
    /// Drives the active vs dim look.
    var isActive: Bool
    /// The shared single focus authority (see PanelFocus). This field is `.search`.
    var focus: FocusState<PanelFocus?>.Binding
    let clearKind: () -> Void

    private var prompt: Text {
        if let pinboardName {
            Text("Search in “\(pinboardName)”", bundle: .module)
        } else {
            Text("Clipboard history", bundle: .module)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            // Icons align on their center line (docs/DESIGN.md "对齐"): the magnifier's center sits on
            // the text's cap-height middle. Baseline alignment put it 0.7pt low.
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: Theme.FontSize.body, weight: .semibold))
                    .foregroundStyle(Theme.Text.t3)

                if let kind {
                    KindToken(kind: kind, clear: clearKind)
                }

                // Placeholder always shows when empty; the field is always the text first
                // responder so typing never loses its first character.
                TextField("", text: $query, prompt: prompt)
                    .textFieldStyle(.plain)
                    .font(.system(size: Theme.FontSize.body, weight: .semibold))
                    .foregroundStyle(Theme.Text.t1)
                    // Fixed width: animating it shifted the pinboards and made clicks miss. A pinboard's
                    // placeholder doesn't widen it either: the chip just clicked would slide away.
                    .frame(width: 150)
                    .focused(focus, equals: .search)
                    // Navigation/action keys are intercepted at the window level (the controller's
                    // keyDown monitor → PanelKeyboard), so they work even if this field loses focus;
                    // this field just edits the search text for the printable keys that fall through.
            }

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: Theme.FontSize.callout, weight: .semibold))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .foregroundStyle(Theme.Text.t3)
                .help(String(localized: "Clear Search", bundle: .module))
                .accessibilityLabel(Text("Clear Search", bundle: .module))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: PanelLayout.toolbarHeight)
        // Flat fill + hairline from the line ladder (no Material, so the glass vibrancy can't tint
        // it). Active = one step up the ladder; no accent ring — Tern drops the ring on text inputs,
        // and this field is focused nearly all the time.
        .background(isActive ? Theme.Line.l2 : Theme.Line.l1, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(isActive ? Theme.Line.l3 : Theme.Line.l2, lineWidth: 1)
        }
        .animation(Theme.Motion.ease, value: isActive)
        .contentShape(Capsule())
        .onTapGesture {
            focus.wrappedValue = .search
        }
    }
}

/// The chosen type inside the search field: its name and a × that clears it (sizes in `PanelLayout`).
struct KindToken: View {
    let kind: ClipKind
    let clear: () -> Void
    @State private var hovering = false

    static let nameFont = NSFont.systemFont(ofSize: Theme.FontSize.callout, weight: .semibold)

    var body: some View {
        let disc = PanelLayout.tokenHeight - 2 * PanelLayout.tokenClearInset
        HStack(spacing: 2) {
            Text(kind.title)
                .font(Font(Self.nameFont))
                .foregroundStyle(Theme.Text.t1)
                .inkCentered(kind.title, font: Self.nameFont)
            Button(action: clear) {
                // No fill of its own, so under the pointer it gets an l1 disc and steps up to t1
                // (docs/DESIGN.md "悬停").
                Image(systemName: "xmark")
                    .font(.system(size: Theme.FontSize.subheadline, weight: .semibold))
                    .foregroundStyle(hovering ? Theme.Text.t1 : Theme.Text.t2)
                    .frame(width: disc, height: disc)
                    .background(hovering ? Theme.Line.l1 : Color.clear, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.pressable)
            .onHover { hovering = $0 }
            .animation(Theme.Motion.ease, value: hovering)
            .help(String(localized: "Clear Type Filter", bundle: .module))
            .accessibilityLabel(Text("Clear Type Filter", bundle: .module))
        }
        .padding(.leading, 8)
        .padding(.trailing, PanelLayout.tokenClearInset)
        .frame(height: PanelLayout.tokenHeight)
        // Selected, one step up the line ladder from the field it sits in (docs/DESIGN.md "强调色与着色").
        .background(Theme.Line.l2, in: Capsule())
    }
}
