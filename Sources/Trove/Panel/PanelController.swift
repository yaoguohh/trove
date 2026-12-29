import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class PanelController {
    private let store: ClipStore
    private let pasteboard: ClipPasteboard
    private var panel: PanelWindow?
    private var hostingController: NSHostingController<PanelView>?
    // App-lifetime observer (the controller is held by AppDelegate for the whole run), so it never
    // needs explicit removal; the [weak self] closure keeps it from retaining the controller.
    private var appActivationObserver: NSObjectProtocol?
    // Global mouse monitor, installed only while the panel is up — the click-away escape hatch for
    // when the panel never became key.
    private var clickAwayMonitor: Any?
    // Local keyDown monitor (app-lifetime) — the window-level key router, so navigation/action keys
    // (and dismissal) never depend on the search field still holding SwiftUI focus.
    private var keyMonitor: Any?
    // Local flagsChanged monitor (app-lifetime): ⌘ held alone shows the cards' numbers for ⌘1–⌘9.
    private var modifierMonitor: Any?
    /// Waits out `numbersDelay` after ⌘ goes down alone; cancelled when it comes up first.
    private var numbersTask: Task<Void, Never>?
    /// How long ⌘ is held alone before the cards show their numbers: a ⌘ shortcut typed straight through
    /// doesn't flash them.
    static let numbersDelay: Duration = .milliseconds(200)
    /// The panel's search, filters and selection. Internal so tests and the layout audit can set up a
    /// state (a type token, a pinboard) the way a click would.
    let model: PanelViewModel
    private lazy var inspector = InspectorController(files: store.files)
    private lazy var noticeWindow = NoticeWindow()
    /// Readable for the layout audit, which shows the peek's expand hint.
    private(set) lazy var peek = PeekController(files: store.files)
    /// True while the animated fade-out is in flight, so a second dismissal can't re-arm its
    /// completion and order out a panel the user just re-summoned.
    private var isHiding = false
    private var visibilityGeneration = 0
    /// Whether the panel hides itself when another app becomes active or the mouse goes down outside
    /// Trove's windows (the Spotlight-style auto-dismiss). Always on in the app. The layout audit turns
    /// it off: it shows the panel on the real desktop, where the person at it may be switching apps or
    /// clicking, and that must not take the panel away mid-measurement.
    private let dismissesOnOutsideActivity: Bool

    /// The smallest the panel ever gets; `position` never lays it out narrower or shorter.
    static let minimumSize = NSSize(width: 720, height: panelHeight(for: .small))

    /// The toolbar, one row of cards and the insets around them.
    private static func panelHeight(for size: CardMetrics.Size) -> CGFloat {
        PanelLayout.chromeHeight + CardMetrics(size: size).height
    }

    /// Panel non-card width (toolbar + side insets around the card strip). Used to derive the
    /// ⌘←/⌘→ page size in `visibleCardCount()`.
    private static let chromeWidth: CGFloat = 96

    var isVisible: Bool {
        panel?.isVisible == true
    }

    var isPeekVisible: Bool {
        peek.isVisible
    }

    /// Starts the Accessibility guide: the toolbar's "Copy Only" leads there. Set by `AppDelegate`.
    var onGrantAccessibility: (() -> Void)?
    /// Called at the end of every show, with the content reset for it. Set by `AppDelegate`, which points
    /// out a fresh install's first card there and ticks the welcome's "press ⇧⌘V" step.
    var onShow: (() -> Void)?

    init(store: ClipStore, pasteboard: ClipPasteboard, dismissesOnOutsideActivity: Bool = true) {
        self.store = store
        self.pasteboard = pasteboard
        self.dismissesOnOutsideActivity = dismissesOnOutsideActivity
        self.model = PanelViewModel(store: store)
        // The Space peek is one-shot: it shows the card selected at the moment Space was pressed.
        // ANY later selection change (←/→ navigation or hover) dismisses it instead of letting the
        // bubble follow — a bubble that tracks fast navigation is disorienting.
        self.model.onSelectionChange = { [weak self] in self?.peek.hide() }
    }

    /// Build the panel and lay its content out once while it is still hidden, so the first summon after
    /// launch doesn't pay for SwiftUI's first build of it.
    func prewarm() {
        if panel == nil {
            createPanel()
        }
        guard let panel else { return }
        position(panel, on: targetScreen())
        panel.contentView?.layoutSubtreeIfNeeded()
        model.didHide()
    }

    /// - Parameter screen: the display to show on; the one under the mouse when nil. The layout audit
    ///   passes a 2x display, where nothing is rounded to whole points.
    func show(on screen: NSScreen? = nil) {
        if panel == nil {
            createPanel()
        }
        guard let panel else { return }
        visibilityGeneration += 1
        isHiding = false   // a re-summon cancels any in-flight collapse
        // Start transparent; the fade-in below replaces any pending hide fade for the same property.
        panel.alphaValue = 0
        position(panel, on: screen ?? targetScreen())
        // The panel is a `.nonactivatingPanel`, so it becomes the KEY window and receives keyboard
        // WITHOUT activating Trove or stealing the frontmost app's active status — the idiomatic
        // launcher pattern (the same one our peek bubble uses). We deliberately do NOT call
        // `NSApp.activate`: on macOS 14+ activation is only a cooperative request, and NOT stealing
        // activation means the app the user was in (the paste target) stays frontmost, so dismissing
        // the panel returns the user there cleanly. A key
        // nonactivating panel routes typing into the search field on its own. `orderFrontRegardless`
        // shows it even though our accessory app is inactive; `makeKey` makes it the keyboard target.
        //
        // The one case this cannot beat is a focused password field: its app holds macOS secure event
        // input, which withholds the keyboard from every other process (true for Spotlight/Alfred/Raycast
        // too). There the panel is operated by mouse (click a card to paste) and dismissed via the
        // click-away monitor or the hotkey — pasting itself never depended on the panel being key.
        panel.orderFrontRegardless()
        panel.makeKey()
        installClickAwayMonitor()
        // The content pops in on top of the fading window, on its layer (see `NSView.popIn`).
        panel.fadeIn()
        hostingController?.view.popIn(nudge: Theme.Motion.Nudge.medium)
        // Fresh state on every (re)show. The SwiftUI view focuses the search field (on showToken) so
        // typing filters immediately; navigation/action keys route through the window-level monitor.
        model.pasteDestination = pasteboard.destination
        model.prepareForShow()
        onShow?()
    }

    /// Points out the first card once (`CardEcho`); false when the panel shows none.
    func echoFirstCard() -> Bool {
        model.echoFirstCard()
    }

    /// `animated: false` (default) hides instantly — required during a drag (the
    /// event-tracking run loop defers display updates) and for paste (must be snappy).
    /// `animated: true` plays a quick opacity fade for plain dismissals (Esc / hotkey).
    func hide(animated: Bool = false) {
        // Any panel dismissal (paste, Esc, hotkey, focus loss, drag) also dismisses the peek bubble
        // — a single chokepoint so the bubble can never outlive the panel — and the cards' numbers.
        peek.hide()
        hideCardNumbers()
        removeClickAwayMonitor()
        // The content stays mounted while hidden, so the next show doesn't rebuild it (docs/adr/panel.md); the
        // model stops following history until then.
        model.didHide()
        guard let panel, panel.isVisible, animated else {
            visibilityGeneration += 1
            isHiding = false
            panel?.alphaValue = 0
            panel?.orderOut(nil)
            ImageCache.purgeFullImages()
            // Drag tracking may defer the normal display pass; flush ordering, not layout.
            CATransaction.flush()
            return
        }
        // Re-entrancy guard: a second dismissal mid-fade would re-arm the completion and could order
        // out a panel the user just re-summoned.
        guard !isHiding else { return }
        isHiding = true
        visibilityGeneration += 1
        let generation = visibilityGeneration

        // A plain opacity fade — NOT a window-frame slide. Moving a panel backed by a `.behindWindow`
        // NSVisualEffectView forces the window server to recompute the desktop blur for the new
        // position on EVERY frame, which makes the dismissal stutter. With the window stationary the
        // backdrop blur is cached and only the alpha animates, so the fade holds 60fps.
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Theme.Motion.Duration.fade
            context.timingFunction = Theme.Motion.easeTiming
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            // NSAnimationContext completion runs on the main thread.
            MainActor.assumeIsolated {
                guard let self, self.visibilityGeneration == generation,
                      let panel = self.panel else { return }
                self.isHiding = false
                panel.orderOut(nil)
                // Full-size decodes (peek / inspect / drag) are only needed while the panel is up.
                ImageCache.purgeFullImages()
                panel.alphaValue = 1
            }
        })
    }

    private func makeContent() -> PanelView {
        PanelView(
            store: store,
            model: model,
            actions: PanelActions(
                paste: { [weak self] item in self?.paste(item) },
                copy: { [weak self] item in self?.copy(item) },
                inspect: { [weak self] item in self?.showInspector(item) },
                close: { [weak self] in self?.hide() },
                reopen: { [weak self] in self?.show() },
                grantAccessibility: { [weak self] in
                    // Out of the way of System Settings and the guide's panel beside it.
                    self?.hide()
                    self?.onGrantAccessibility?()
                }
            )
        )
    }

    private func createPanel() {
        let hosting = ClickThroughHostingController(rootView: makeContent())
        hostingController = hosting
        let panel = PanelWindow(
            // `.nonactivatingPanel` lets the borderless panel become key and take keyboard input without
            // activating Trove (a background accessory) or stealing the frontmost app's active status —
            // the launcher-standard summon. The flag is only honored at init, so it must be set here.
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 450),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let containerView = PanelChrome.makeGlassContainer(content: hosting.view, cornerRadius: Theme.Radius.panel)

        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        // Suppress any implicit order-in/out animation so hide() applies synchronously
        // even inside the drag's event-tracking run loop.
        panel.animationBehavior = .none
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        // Window state restoration (default on) can silently override makeFirstResponder and
        // leave focus unstable across show/hide; this panel is transient, so opt out.
        panel.isRestorable = false
        panel.hidesOnDeactivate = false
        panel.minSize = Self.minimumSize
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.contentView = containerView
        self.panel = panel

        installActivationObserver()

        // Route all panel keys here. Churning the timeline (e.g. deleting several cards) can silently
        // drop the search field's SwiftUI focus; catching keyDown at the window level keeps navigation,
        // actions, and dismissal routed through the same pure `handleKey` model regardless of focus.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Extract Sendable primitives before the actor hop (NSEvent isn't Sendable); assumeIsolated
            // returns a Bool, and the event is consumed (handled) or passed through here based on it.
            let keyCode = event.keyCode
            let modifierRaw = event.modifierFlags.rawValue
            let characters = event.charactersIgnoringModifiers
            let handled = MainActor.assumeIsolated { () -> Bool in
                self?.routeKeyDown(keyCode: keyCode, modifierRaw: modifierRaw, characters: characters) ?? false
            }
            return handled ? nil : event
        }
        modifierMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let modifierRaw = event.modifierFlags.rawValue
            MainActor.assumeIsolated { self?.modifiersChanged(modifierRaw) }
            return event
        }
    }

    /// ⌘ held alone, with the panel key and nothing being named, shows the numbers of the cards in view
    /// after `numbersDelay`; any other change of the modifiers takes them away.
    private func modifiersChanged(_ modifierRaw: UInt) {
        guard PanelKeyEvent.modifiers(modifierRaw) == .command,
              let panel, panel.isVisible, panel.isKeyWindow, !model.isRenaming else {
            hideCardNumbers()
            return
        }
        guard numbersTask == nil else { return }
        numbersTask = Task { [weak self] in
            try? await Task.sleep(for: Self.numbersDelay)
            guard !Task.isCancelled else { return }
            self?.model.showCardNumbers(true)
        }
    }

    private func hideCardNumbers() {
        numbersTask?.cancel()
        numbersTask = nil
        model.showCardNumbers(false)
    }

    /// Spotlight-style auto-dismiss. The panel is a `.nonactivatingPanel`, so summoning it does NOT make
    /// Trove the active app — so a `didResignActive` observer would never fire (Trove was never active)
    /// and the panel would linger when the user Cmd-Tabs / Spotlights / opens another app. Instead, watch
    /// for ANOTHER app becoming active: didActivateApplication covers Cmd-Tab, Spotlight, app launches,
    /// and clicking another app. We IGNORE activations of Trove itself, so opening our own inspector
    /// (which calls NSApp.activate) keeps the panel open beneath it for side-by-side comparison.
    /// `hidesOnDeactivate` stays false on purpose so this animated, monitor-cleaning hide() runs instead
    /// of AppKit's abrupt orderOut.
    private func installActivationObserver() {
        guard dismissesOnOutsideActivity, appActivationObserver == nil else { return }
        appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            // Extract the Sendable pid here (the closure runs on the main queue); only it crosses into
            // the MainActor-isolated block, so `note` never risks a cross-actor data race. Using the pid
            // (always present) rather than the bundle id avoids dismissing on a process with a nil
            // bundleIdentifier, and the guard-let means an activation we can't identify leaves the panel
            // up (the click-away monitor / hotkey are still available) rather than spuriously closing it.
            let activatedPID = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated {
                guard let self, self.isVisible, let activatedPID,
                      activatedPID != ProcessInfo.processInfo.processIdentifier else { return }
                self.hide(animated: true)
            }
        }
    }

    /// Mouse-down escape hatch for the one case the activation observer misses: clicking back into the
    /// app that is ALREADY active (no re-activation, so no didActivate) or the desktop. Mouse events
    /// aren't suppressed by secure event input, so this also dismisses the panel when it was summoned
    /// over a password field and never became key. Clicks inside Trove's own windows are local events
    /// and don't reach this global monitor, so clicking a card still selects/pastes.
    private func installClickAwayMonitor() {
        guard dismissesOnOutsideActivity, clickAwayMonitor == nil else { return }
        clickAwayMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isVisible else { return }
                self.hide(animated: true)
            }
        }
    }

    private func removeClickAwayMonitor() {
        guard let clickAwayMonitor else { return }
        NSEvent.removeMonitor(clickAwayMonitor)
        self.clickAwayMonitor = nil
    }

    /// Window-level keyboard router. Intercepts navigation/action keys (←/→, ⌘←/⌘→, ⌦, ⌘⌫, Return,
    /// Space, Esc, ⌘Z, ⌘P, ⌘C, ⌘R, ⌘Y, ⌘1–⌘9) via the pure `PanelKeyboard.intent` model and returns true to
    /// consume them, so they keep working even if SwiftUI has dropped the search field's focus. Steps
    /// aside (returns false → event falls through to the focused field) while a card or a pinboard is
    /// being renamed — that editor owns its keys — or when the main panel isn't key. Printable keys /
    /// plain ⌫ decode to `passThrough`, so they fall through to the field's native text editing; IME
    /// composition is handled inside `handleKey` (false while marked text exists, so candidates aren't
    /// hijacked).
    @MainActor
    private func routeKeyDown(keyCode: UInt16, modifierRaw: UInt, characters: String?) -> Bool {
        guard let panel, panel.isKeyWindow, !model.isRenaming else { return false }
        guard let decoded = PanelKeyEvent.decode(keyCode: keyCode, modifierRaw: modifierRaw, characters: characters) else {
            return false
        }
        return handleKey(decoded.key, decoded.modifiers)
    }

    /// The display under the mouse, recomputed each show (the global hotkey can summon the
    /// panel onto whichever screen the user is looking at). `NSScreen.main` follows the key
    /// window, which on a background-app hotkey summon is the wrong monitor (or nil).
    private func targetScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.preferring(NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) })
    }

    private func position(_ panel: PanelWindow, on screen: NSScreen?) {
        // No display (headless / all displays asleep / screen-sharing teardown) → leave the panel
        // as is rather than crash; it isn't visible in that state anyway. (NSScreen.screens can be
        // empty, so don't force-index it.)
        guard let vis = screen?.visibleFrame else { return }
        let bottomMargin = max(12, min(28, vis.height * 0.020))

        // Every display fills the width edge-to-edge; a hair of side margin keeps the rounded
        // corners + shadow readable. (When there are few clips the cards left-align and the strip's
        // trailing space stays empty — the same look the panel has always had on wide displays.)
        // Never below the minimum width, or AppKit would clamp the width while the origin below stays
        // centered on the smaller value, mis-centering / overflowing the panel on a very narrow display.
        let width = max(Self.minimumSize.width, vis.width - 16)
        // Exactly the toolbar and one row of cards, in the card size for this display (docs/adr/cards.md).
        let cardSize = CardMetrics.Size(screenHeight: screen?.frame.height ?? vis.height)
        model.cardSize = cardSize
        panel.wheelScroller.cardPitch = cardPitch
        let height = Self.panelHeight(for: cardSize)

        // Center horizontally, but never let the left edge fall off-screen: on a display narrower than
        // the minimum width the centered origin would be negative, hiding the leading cards. Pinning to
        // vis.minX keeps the content (which left-aligns) visible even if the right edge then overflows.
        let origin = NSPoint(
            x: (max(vis.minX, vis.midX - width / 2)).rounded(),
            y: (vis.minY + bottomMargin).rounded()
        )
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: true)
    }

    /// Keyboard routing. Called from `routeKeyDown` (the window-level keyDown monitor), so it runs
    /// regardless of whether the search field still holds SwiftUI focus. Returns true to intercept the
    /// key (the monitor then consumes it), false to let it fall through to the focused field's native
    /// text editing. The decision is the pure, unit-tested `PanelKeyboard.intent`; this only applies the
    /// side effects.
    func handleKey(_ key: KeyEquivalent, _ modifiers: EventModifiers) -> Bool {
        guard let panel, panel.isVisible else { return false }
        // While an input method is composing (Chinese/Japanese/…), Space/Return/arrows/Esc belong to
        // the candidate window — never intercept them, or e.g. Space (commit candidate) would toggle
        // the peek. Returning false lets the key fall through to the IME.
        if isComposingText() { return false }
        switch PanelKeyboard.intent(
            key: key,
            modifiers: modifiers,
            state: PanelInputState(
                queryIsEmpty: model.query.isEmpty,
                hasKindFilter: model.filter.kind != nil,
                inPinboard: model.filter.pinboardID != nil,
                hasSelection: model.selectedItem != nil,
                peekVisible: peek.isVisible,
                canUndoDelete: store.canUndoDelete,
                offersUndo: model.offersUndo,
                searchHasSelection: searchHasSelection(),
                searchCaret: Self.searchCaret(in: panel.firstResponder as? NSTextView),
                atFirstCard: model.selectedID == model.filteredItems.first?.id
            )
        ) {
        case .passThrough:
            return false
        case .dismissPeek:
            peek.hide()
        case .closePanel:
            hide(animated: true)
        case .clearQuery:
            model.query = ""
        case .clearKind:
            model.filter.kind = nil
        case .leavePinboard:
            model.filter.pinboardID = nil
        case .paste:
            if let item = model.selectedItem { paste(item) }
        case .moveSelection(let delta):
            model.moveSelection(by: delta)
        case .pageSelection(let direction):
            model.moveSelection(by: direction * visibleCardCount())
        case .deleteSelectedCard:
            if let item = model.selectedItem { model.delete(item) }
        case .undoDelete:
            model.undoDelete()
        case .togglePin:
            if let item = model.selectedItem { model.togglePin(item) }
        case .copySelectedCard:
            if let item = model.selectedItem { copy(item) }
        case .renameSelectedCard:
            if let item = model.selectedItem { model.startRenaming(item) }
        case .pasteNumbered(let number):
            if let item = model.numberedItem(number) { paste(item) }
        case .togglePeek:
            // Clicking the bubble hands off to the inspector.
            peek.onExpand = { [weak self] item in self?.showInspector(item) }
            peek.toggle(model: model, over: panel)
        }
        return true
    }

    /// True while an input method has uncommitted (marked) text in the search field, so the
    /// candidate window — not our shortcuts — owns Space/Return/arrows. Checks both the panel's first
    /// responder and its shared field editor, since SwiftUI may route input through either.
    private func isComposingText() -> Bool {
        if let textView = panel?.firstResponder as? NSTextView, textView.hasMarkedText() { return true }
        if let editor = panel?.fieldEditor(false, for: nil) as? NSTextView, editor.hasMarkedText() { return true }
        return false
    }

    /// Whether part of the search text is selected, in the field editor the search field edits through.
    private func searchHasSelection() -> Bool {
        guard let editor = panel?.firstResponder as? NSTextView else { return false }
        return editor.selectedRange().length > 0
    }

    /// Where the caret is in the field editor the search field edits through; nil when another view, or none,
    /// has the keyboard.
    static func searchCaret(in editor: NSTextView?) -> SearchCaret {
        guard let editor else { return .none }
        let selected = editor.selectedRange()
        return selected.length == 0 && selected.location == (editor.string as NSString).length ? .atEnd : .inside
    }

    /// Hide first (instantly), then paste into the remembered target.
    private func paste(_ item: Clip) {
        hide()
        pasteboard.paste(item)
    }

    private func copy(_ item: Clip) {
        pasteboard.copy(item)
        hide()
        showNotice(.copied)
    }

    /// Says what a copy did, once the panel has gone: centered where the panel was.
    func showNotice(_ notice: CopiedNotice) {
        guard let panel else { return }
        noticeWindow.show(notice.message, centeredIn: panel.frame)
    }

    /// Roughly how many cards are visible across the panel — the page size for ⌘←/⌘→.
    private func visibleCardCount() -> Int {
        guard let panel else { return 3 }
        return max(1, Int((panel.frame.width - Self.chromeWidth) / cardPitch))
    }

    /// A card's width plus the gap after it, in the current card size.
    private var cardPitch: CGFloat {
        CardMetrics(size: model.cardSize).width + PanelLayout.inset
    }

    /// Expand the item. A single bare URL opens in the default browser (a native card just duplicates
    /// the browser); everything else opens a standalone, content-adaptive inspector. The panel
    /// stays open (floating beneath the inspector) so the user can keep comparing items.
    private func showInspector(_ item: Clip) {
        switch InspectorRenderer.expandAction(for: item.text, kind: item.kind) {
        case .openURL(let url):
            NSWorkspace.shared.open(url)
        case .inspectWindow:
            inspector.show(item, near: panel?.screen)
        }
    }
}
