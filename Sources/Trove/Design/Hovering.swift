import SwiftUI

/// Whether the pointer is over a view: set from the view's `.onHover`. Every control that changes under
/// the pointer keeps that in one of these, so the component sheet can draw it hovered: there the
/// environment's `drawsHovered` is on and the value is true throughout (docs/DESIGN.md "组件样张").
@propertyWrapper
struct Hovering: DynamicProperty {
    @State private var pointerOver = false
    @Environment(\.drawsHovered) private var drawsHovered

    init() {}

    var wrappedValue: Bool {
        get { pointerOver || drawsHovered }
        nonmutating set { pointerOver = newValue }
    }
}

private struct DrawsHoveredKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Draws every control below as under the pointer. Only the component sheet sets it.
    var drawsHovered: Bool {
        get { self[DrawsHoveredKey.self] }
        set { self[DrawsHoveredKey.self] = newValue }
    }
}
