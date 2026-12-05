import SwiftUI

/// The icon buttons in the panel's toolbar (reset, new pinboard, more) and the status menu's header (show
/// the panel): one glyph size and weight in `t2`, in a square as tall as the toolbar. Under the pointer the glyph steps up to `t1` on an `l1` disc (docs/DESIGN.md
/// "悬停"); pressed, `Motion.scale`. Every use also gives `.help` and an accessibility label.
struct ToolbarIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ToolbarIconFace(configuration: configuration)
    }
}

private struct ToolbarIconFace: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let lifted = hovering && isEnabled
        configuration.label
            .font(.system(size: Theme.FontSize.title3, weight: .medium))
            .foregroundStyle(!isEnabled ? Theme.Text.t3 : lifted ? Theme.Text.t1 : Theme.Text.t2)
            .frame(width: PanelLayout.toolbarHeight, height: PanelLayout.toolbarHeight)
            .background(lifted ? Theme.Line.l1 : Color.clear, in: Circle())
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? Theme.Motion.scale : 1)
            .animation(Theme.Motion.ease(Theme.Motion.Duration.press), value: configuration.isPressed)
            .onHover { hovering = $0 }
            .animation(Theme.Motion.ease, value: hovering)
    }
}

extension ButtonStyle where Self == ToolbarIconButtonStyle {
    static var toolbarIcon: ToolbarIconButtonStyle { ToolbarIconButtonStyle() }
}
