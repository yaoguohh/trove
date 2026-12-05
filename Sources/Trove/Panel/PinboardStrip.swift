import AppKit
import SwiftUI

/// The toolbar's row of pinboard chips, with home-screen-style drag-to-reorder and a chip that turns into
/// a name editor while the pinboard is being named. Owns all of the reorder gesture state so `PanelView`
/// stays about the timeline.
struct PinboardStrip: View {
    @ObservedObject var store: ClipStore
    @ObservedObject var model: PanelViewModel
    /// The shared single focus authority (see PanelFocus); a chip's name editor is `.rename(.pinboard(id))`.
    var focus: FocusState<PanelFocus?>.Binding
    /// Gap between chips (the toolbar's spacing, so the strip reads as part of the toolbar row).
    let spacing: CGFloat
    /// Shared toolbar item height so every control shares one vertical center.
    let itemHeight: CGFloat

    @State private var draggingPinboardID: UUID?
    @State private var dragCursorX: CGFloat = 0
    @State private var dragGrabOffset: CGFloat = 0
    @State private var dragTargetIndex: Int?
    @State private var chipFrames: [UUID: CGRect] = [:]

    private static let rowSpace = "pinboardRow"

    var body: some View {
        HStack(alignment: .center, spacing: spacing) {
            ForEach(Array(store.pinboards.enumerated()), id: \.element.id) { index, pinboard in
                chip(pinboard, originalIndex: index)
            }
        }
        .coordinateSpace(name: Self.rowSpace)
        .onPreferenceChange(ChipFramePreferenceKey.self) { frames in
            // onPreferenceChange's action is @Sendable under Swift 6 but SwiftUI delivers it on
            // the main thread, so hop to the main actor to touch the view's @State.
            MainActor.assumeIsolated {
                // Freeze measurements during a drag. `frame(in:)` includes a view's own
                // `.offset`, so reading it back to compute that same offset is a positive
                // feedback loop (the chip's offset diverges — laggy, flies off screen). The
                // row layout is stable mid-drag (the array only changes on release), so the
                // slots captured just before the drag stay valid; with frozen slots the
                // dragged chip's offset reduces to a plain cursor-minus-start translation.
                guard draggingPinboardID == nil else { return }
                chipFrames = frames
            }
        }
    }

    @ViewBuilder
    private func chip(_ pinboard: Pinboard, originalIndex: Int) -> some View {
        let isDragging = draggingPinboardID == pinboard.id
        let isNaming = model.renaming == .pinboard(pinboard.id)
        let color = PinboardColor.color(named: pinboard.colorName)
        Group {
            if isNaming {
                PinboardNameEditor(
                    pinboard: pinboard,
                    color: color,
                    name: $model.nameDraft,
                    focus: focus,
                    commit: { model.commitRename() },
                    cancel: { model.cancelRename() }
                )
            } else {
                TopPinboardButton(
                    pinboard: pinboard,
                    color: color,
                    isSelected: model.filter.pinboardID == pinboard.id,
                    caught: model.pinboardCatch?.pinboardID == pinboard.id ? model.pinboardCatch?.serial : nil
                ) {
                    // Toggle: clicking the selected pinboard again clears the filter (all history).
                    model.filter.pinboardID = model.filter.pinboardID == pinboard.id ? nil : pinboard.id
                }
            }
        }
        .frame(height: itemHeight)
        .contextMenu {
            Button(String(localized: "Rename", bundle: .module)) {
                model.startRenaming(pinboard)
            }
            // The palette only: a retired color is shown as the palette color it looks like, and picking
            // any color stores a palette name.
            Picker(selection: Binding(
                get: { PinboardColor.shown(pinboard.colorName) },
                set: { store.recolorPinboard(pinboard, to: $0) }
            )) {
                ForEach(PinboardColor.palette, id: \.self) { name in
                    Label {
                        Text(verbatim: PinboardColor.title(named: name))
                    } icon: {
                        Image(nsImage: Self.menuDot(name))
                    }
                    .tag(name)
                }
            } label: {
                Text("Color", bundle: .module)
            }
            Divider()
            Button(String(localized: "Delete Pinboard", bundle: .module), role: .destructive) {
                // Its clips only leave it, each keeping its pin; an empty pinboard goes without asking.
                let clips = store.clips(in: pinboard)
                guard clips.isEmpty || ConfirmAlert.deletePinboard(
                    named: pinboard.name,
                    clipCount: clips.count,
                    pinnedCount: clips.count(where: \.isPinned)
                ) else { return }
                store.deletePinboard(pinboard)
                if model.filter.pinboardID == pinboard.id {
                    model.filter.pinboardID = nil
                }
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: ChipFramePreferenceKey.self,
                    value: [pinboard.id: geo.frame(in: .named(Self.rowSpace))]
                )
            }
        )
        .offset(x: chipOffsetX(pinboard.id, originalIndex: originalIndex))
        .scaleEffect(isDragging ? Theme.Motion.Drag.liftScale : 1)
        .shadow(isDragging ? Theme.Shadow.lifted : ShadowStyle(opacity: 0, radius: 0, y: 0))
        .zIndex(isDragging ? 1 : 0)
        // High priority so a real drag (≥8pt) pre-empts the button's tap; a clean click
        // never starts the drag and still toggles the filter. Off while the chip is a name editor, so a
        // drag there selects text.
        .highPriorityGesture(dragGesture(pinboard), including: isNaming ? .subviews : .all)
    }

    /// A pinboard color's dot for its menu item. Not a template image, so the menu keeps its color.
    private static func menuDot(_ name: String) -> NSImage {
        let size = TopPinboardButton.dotSize
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            NSColor(PinboardColor.color(named: name)).setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    private func dragGesture(_ pinboard: Pinboard) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named(Self.rowSpace))
            .onChanged { value in
                if draggingPinboardID != pinboard.id {
                    let midX = chipFrames[pinboard.id]?.midX ?? value.startLocation.x
                    dragGrabOffset = value.startLocation.x - midX
                    withAnimation(Theme.Motion.Drag.lift) {
                        draggingPinboardID = pinboard.id
                    }
                }
                dragCursorX = value.location.x
                let newTarget = targetIndex(draggedID: pinboard.id, cursorX: value.location.x)
                if newTarget != dragTargetIndex {
                    withAnimation(Theme.Motion.Drag.makeRoom) {
                        dragTargetIndex = newTarget
                    }
                }
            }
            .onEnded { _ in
                finishDrag()
            }
    }

    /// The dragged chip is glued to the cursor; the others slide one footprint aside to open
    /// a gap at the target slot (the iOS home-screen "make room" behavior).
    private func chipOffsetX(_ id: UUID, originalIndex: Int) -> CGFloat {
        guard let draggingID = draggingPinboardID else { return 0 }
        if draggingID == id {
            let midX = chipFrames[id]?.midX ?? dragCursorX
            return dragCursorX - dragGrabOffset - midX
        }
        guard let from = store.pinboards.firstIndex(where: { $0.id == draggingID }),
              let target = dragTargetIndex else { return 0 }
        let footprint = (chipFrames[draggingID]?.width ?? 0) + spacing
        if from < target, originalIndex > from, originalIndex <= target { return -footprint }
        if target < from, originalIndex >= target, originalIndex < from { return footprint }
        return 0
    }

    private func targetIndex(draggedID: UUID, cursorX: CGFloat) -> Int {
        let center = cursorX - dragGrabOffset
        var leftOfCenter = 0
        for other in store.pinboards where other.id != draggedID {
            if let midX = chipFrames[other.id]?.midX, midX < center { leftOfCenter += 1 }
        }
        return leftOfCenter
    }

    private func finishDrag() {
        guard let id = draggingPinboardID else { return }
        let target = dragTargetIndex
        withAnimation(Theme.Motion.Drag.drop) {
            if let target { store.movePinboard(id, toIndex: target) }
            draggingPinboardID = nil
            dragTargetIndex = nil
            dragCursorX = 0
            dragGrabOffset = 0
        }
    }
}

/// Collects each pinboard chip's laid-out frame (in the strip's coordinate space) so the
/// gesture reorder can tell which slot the dragged chip is over. The frames include a chip's own
/// `.offset`, which is why the strip stops reading them while a drag is in progress.
private struct ChipFramePreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] { [:] }
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct TopPinboardButton: View {
    let pinboard: Pinboard
    let color: Color
    let isSelected: Bool
    /// Bumped each time the chip receives a card from a card's menu (`PinboardCatch`); nil otherwise.
    var caught: Int?
    let action: () -> Void

    static let dotSize: CGFloat = 11
    static let dotGap: CGFloat = 8
    /// The name's type; `PinboardNameEditor` measures its text with it.
    static let nameFont = NSFont.systemFont(ofSize: Theme.FontSize.body, weight: .semibold)

    @State private var hovering = false
    /// The catch: the dot grown to `Motion.pulse`, and the chip lit up the ladder.
    @State private var dotGrown = false
    @State private var lit = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Self.dotGap) {
                Circle()
                    .fill(color)
                    .frame(width: Self.dotSize, height: Self.dotSize)
                    .scaleEffect(dotGrown ? Theme.Motion.pulse : 1)
                Text(pinboard.name)
                    .font(Font(Self.nameFont))
                    .foregroundStyle(isSelected || hovering ? Theme.Text.t1 : Theme.Text.t2)
                    .inkCentered(pinboard.name, font: Self.nameFont)
            }
            .padding(.horizontal, PanelLayout.chipPadding)
            .frame(maxHeight: .infinity)
            // Up the line ladder, never the pinboard's color (its dot carries that): hovered l1,
            // selected l2.
            .background(isSelected ? Theme.Line.l2 : hovering || lit ? Theme.Line.l1 : Color.clear, in: Capsule())
            // Without this the padding around the label isn't tappable (.plain buttons
            // only hit the text/icon), which made the pill feel unclickable at its edges.
            .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { hovering = $0 }
        .animation(Theme.Motion.ease, value: hovering)
        .animation(Theme.Motion.ease, value: isSelected)
        .onChange(of: caught) { if caught != nil { playCatch() } }
    }

    /// The chip catching a card: the dot grows and settles back (`press` out, `appear` back: `slow` in
    /// all), and the chip lights one step up the ladder and dims back over `linger`. Under reduced motion
    /// the dot stays put and only the light plays. Its own color stays in the dot: warm colors never
    /// fill (docs/DESIGN.md "强调色与着色").
    private func playCatch() {
        let motion = Theme.Motion.self
        withAnimation(motion.ease) { lit = true }
        if let grow = motion.out(motion.Duration.press) {
            withAnimation(grow) { dotGrown = true }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + motion.Duration.press) {
            withAnimation(motion.out(motion.Duration.appear)) { dotGrown = false }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + motion.Duration.fade) {
            withAnimation(motion.ease(motion.Duration.linger)) { lit = false }
        }
    }
}

/// A pinboard's chip while it is being named: the same dot and type, the name in an editor that grows with
/// it, on the active search field's look (`l2` fill, `l3` hairline). Return saves, Esc cancels, and the
/// focus leaving it saves (`PanelView`).
private struct PinboardNameEditor: View {
    let pinboard: Pinboard
    let color: Color
    @Binding var name: String
    var focus: FocusState<PanelFocus?>.Binding
    let commit: () -> Void
    let cancel: () -> Void

    /// As wide as the text it holds (the current name while it is empty), so the chip grows as one types;
    /// the extra room is for the insertion point after the last letter.
    private var width: CGFloat {
        let text = (name.isEmpty ? pinboard.name : name) as NSString
        return (text.size(withAttributes: [.font: TopPinboardButton.nameFont]).width + 2).rounded(.up)
    }

    var body: some View {
        HStack(spacing: TopPinboardButton.dotGap) {
            Circle()
                .fill(color)
                .frame(width: TopPinboardButton.dotSize, height: TopPinboardButton.dotSize)
            TextField("", text: $name, prompt: Text(verbatim: pinboard.name))
                .textFieldStyle(.plain)
                .font(Font(TopPinboardButton.nameFont))
                .foregroundStyle(Theme.Text.t1)
                .frame(width: width)
                .focused(focus, equals: .rename(.pinboard(pinboard.id)))
                .onSubmit(commit)
                .onExitCommand(perform: cancel) // Esc cancels
        }
        .padding(.horizontal, PanelLayout.chipPadding)
        .frame(maxHeight: .infinity)
        .background(Theme.Line.l2, in: Capsule())
        .overlay {
            Capsule().strokeBorder(Theme.Line.l3, lineWidth: 1)
        }
    }
}
