import Combine
import SwiftUI

/// Selection/search state for the clipboard panel, owned by the controller so its keyboard
/// monitor can drive it (move selection, paste the highlighted card) and the SwiftUI view
/// can render it. Keeping this in an ObservableObject — rather than the View's `@State` — is
/// what lets the app-level NSEvent monitor read/mutate selection without focus-timing hacks.
@MainActor
final class PanelViewModel: ObservableObject {
    /// A new query or filter always re-selects the top result, so Return pastes what is shown first, and
    /// takes back the offer to undo a delete: the person has moved on.
    @Published var query = "" {
        didSet { if query != oldValue { offersUndo = false; refilter(); selectFirst() } }
    }
    @Published var filter = ClipFilter() {
        didSet { if filter != oldValue { offersUndo = false; refilter(); selectFirst() } }
    }
    @Published var selectedID: Clip.ID? {
        didSet {
            guard selectedID != oldValue else { return }
            onSelectionChange?()
        }
    }
    /// The search result, recomputed exactly once per change of query / filter / history — never
    /// inside a view body. The panel reads it several times per render, and `ClipSearch` scans up to
    /// 20k characters per item, so a computed property here cost ~50ms × reads per keystroke at a
    /// full history.
    @Published private(set) var filteredItems: [Clip] = []
    /// Why `filteredItems` is empty, worked out with it; nil while there are cards to show.
    @Published private(set) var emptyReason: PanelEmptyReason?
    /// Called (on the main actor) whenever the selection changes from any source — keyboard, hover,
    /// or programmatic. The controller uses it to close the peek bubble, which never follows a change.
    var onSelectionChange: (() -> Void)?
    /// Bumped on every panel (re)show to re-focus search and bring the row back to the first card;
    /// the view stays mounted between shows, so `onAppear` does not run again.
    @Published private(set) var showToken = 0
    /// When the panel was last shown: what every card's "5 min ago" is measured against.
    @Published private(set) var shownAt = Date()
    /// Bumped to re-assert search-field focus WITHOUT a full prepareForShow (which would also clear
    /// the query). Deleting a card can make SwiftUI drop focus; re-claiming it keeps printable input
    /// editing the query. Navigation/action keys are independently handled by the window monitor.
    @Published private(set) var refocusToken = 0
    /// Bumped when the selected card moves in the row while staying selected (a pin or an unpin): the
    /// view scrolls to it, as it does whenever the selection moves.
    @Published private(set) var followToken = 0
    /// The card being pointed out once (`CardEcho`), until its echo has played.
    @Published private(set) var echo: CardEcho?
    private var echoSerial = 0
    /// The pinboard that last received a card from a card's menu, for its chip to show it caught it.
    @Published private(set) var pinboardCatch: PinboardCatch?
    private var catchSerial = 0
    /// Whether the panel offers to undo the last delete, in the toolbar's toast ("Deleted · Undo ⌘Z").
    /// A delete sets it; the undo, a new search or filter, and the next show take it back. While it is
    /// offered, ⌘Z undoes the delete even with search text, as the toast says (`PanelKeyboard`).
    @Published private(set) var offersUndo = false
    /// What is being named in place (nil = nothing), and the text in its editor. A card and a pinboard
    /// are named the same way: `startRenaming` opens the editor, Return or the focus leaving it saves
    /// (`commitRename`), Esc cancels. The view moves the keyboard focus to the editor a turn after this
    /// is set, and back to search when it clears.
    @Published private(set) var renaming: RenameTarget?
    @Published var nameDraft = ""
    /// The card size for the display the panel is on; the controller sets it each time it places the
    /// panel, before showing it.
    @Published var cardSize: CardMetrics.Size = .medium {
        didSet { renumber() }
    }
    /// Where Return sends the selected card, as the toolbar says; the controller reads it at each show.
    @Published var pasteDestination: PasteDestination = .clipboard
    /// While ⌘ is held: the number each card in view shows, for ⌘1–⌘9 (`CardNumbering`). Empty otherwise.
    @Published private(set) var cardNumbers: [Clip.ID: Int] = [:]

    let store: ClipStore
    private var itemsSubscription: AnyCancellable?
    /// While the panel is hidden a history change only marks the result stale; it is recomputed on the
    /// next show, so a copy made while the panel is away costs the hidden view nothing.
    private var isHidden = false
    private var resultIsStale = false
    /// Set when a show moves the selection, so the view jumps to it instead of scrolling there.
    private var jumpsToSelection = false
    /// Where the card row is scrolled: where it starts in its viewport, and the viewport's width. Kept for
    /// numbering the cards in view, and not published, so scrolling doesn't redraw the panel.
    private var cardRow = (minX: CGFloat(0), viewport: CGFloat(0))
    private var showsCardNumbers = false

    init(store: ClipStore) {
        self.store = store
        refilter()
        // `$items` emits the NEW array (willSet semantics), so filter the published value rather than
        // `store.items`, which still holds the old one at that moment.
        itemsSubscription = store.$items.sink { [weak self] items in
            guard let self else { return }
            if isHidden {
                resultIsStale = true
            } else {
                // Cards coming to an empty row (an image just copied is found once its words are read):
                // the first is what Return pastes, so it is selected.
                let wasEmpty = filteredItems.isEmpty
                refilter(items: items)
                if wasEmpty, selectedID == nil { selectFirst() }
            }
        }
    }

    private func refilter(items: [Clip]? = nil) {
        let items = items ?? store.items
        let shown = filteredItems
        filteredItems = ClipSearch.filter(items, query: query, filter: filter)
        emptyReason = filteredItems.isEmpty ? PanelEmptyReason(items: items, filter: filter) : nil
        keepSelectionShown(previous: shown)
        renumber()
    }

    /// The selection never points at a card the row no longer shows (moved out of the pinboard being
    /// shown, cleared, evicted): the card now at its place is selected, as after a delete, so the ring
    /// and what Return pastes stay the same card.
    private func keepSelectionShown(previous: [Clip]) {
        guard let selectedID, !filteredItems.contains(where: { $0.id == selectedID }),
              let index = previous.firstIndex(where: { $0.id == selectedID }) else { return }
        self.selectedID = filteredItems.isEmpty ? nil : filteredItems[min(index, filteredItems.count - 1)].id
    }

    // MARK: ⌘1–⌘9

    /// The cards that show a number while ⌘ is held, numbered 1, 2, … from the left.
    var numberedItems: [Clip] {
        let metrics = CardMetrics(size: cardSize)
        return CardNumbering.positions(
            count: filteredItems.count, rowMinX: cardRow.minX, viewport: cardRow.viewport,
            leading: PanelLayout.inset, cardWidth: metrics.width, spacing: PanelLayout.inset
        ).map { filteredItems[$0] }
    }

    /// The card ⌘ and `number` pastes, if one shows it.
    func numberedItem(_ number: Int) -> Clip? {
        let items = numberedItems
        return items.indices.contains(number - 1) ? items[number - 1] : nil
    }

    /// ⌘ held alone (true) or let go (false): the cards in view show their numbers while it is held.
    func showCardNumbers(_ show: Bool) {
        showsCardNumbers = show
        renumber()
    }

    /// The card row scrolled or was laid out again: `minX` is where it starts in its viewport.
    func cardRowMoved(minX: CGFloat) {
        cardRow.minX = minX
        renumber()
    }

    /// The card row's viewport changed width.
    func cardRowResized(viewport: CGFloat) {
        cardRow.viewport = viewport
        renumber()
    }

    /// Follows the scroll, a filter or a delete while the numbers show; publishes only a real change.
    private func renumber() {
        guard showsCardNumbers || !cardNumbers.isEmpty else { return }
        var numbers: [Clip.ID: Int] = [:]
        if showsCardNumbers {
            for (offset, item) in numberedItems.enumerated() { numbers[item.id] = offset + 1 }
        }
        if numbers != cardNumbers { cardNumbers = numbers }
    }

    /// The card a paste/Return acts on: the explicit selection, else the top result.
    var selectedItem: Clip? {
        if let selectedID, let item = filteredItems.first(where: { $0.id == selectedID }) {
            return item
        }
        return filteredItems.first
    }

    /// Fresh state for a new presentation: empty search, full history, the top item
    /// pre-highlighted (so the ring always shows what Return will paste).
    func prepareForShow() {
        isHidden = false
        // A fresh presentation, not a change to watch: no reflow or scroll animation.
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
            query = ""
            filter = ClipFilter()
            if resultIsStale {
                refilter()
                resultIsStale = false
            }
            renaming = nil
            offersUndo = false
            if selectedID != filteredItems.first?.id { jumpsToSelection = true }
            selectFirst()
            shownAt = Date()
            showToken &+= 1
        }
    }

    func didHide() {
        isHidden = true
    }

    /// Whether the latest selection change came from a show (and should be jumped to, not animated).
    /// Reading it clears it.
    func consumeJumpToSelection() -> Bool {
        defer { jumpsToSelection = false }
        return jumpsToSelection
    }

    /// Pre-select the leading card on summon (and on each search) so it's always the fully-visible
    /// first card the auto-scroll keeps at the leading edge.
    func selectFirst() {
        selectedID = filteredItems.first?.id
    }

    /// Ask the view to re-focus the search field (see `refocusToken`).
    func requestSearchFocus() {
        refocusToken &+= 1
    }

    func moveSelection(by offset: Int) {
        let items = filteredItems
        guard !items.isEmpty else { return }
        let current = selectedID.flatMap { id in items.firstIndex { $0.id == id } } ?? 0
        let next = min(max(current + offset, 0), items.count - 1)
        selectedID = items[next].id
    }

    /// Whether a card's or a pinboard's name is being edited: its editor owns the keys meanwhile.
    var isRenaming: Bool {
        renaming != nil
    }

    /// A new pinboard, named in place as a rename is: it gets a default name and the next free color,
    /// `item` (the card whose menu made it) goes straight in, and its chip opens for naming.
    @discardableResult
    func createPinboard(holding item: Clip? = nil) -> Pinboard? {
        let name = String(localized: "Pinboard \(store.pinboards.count + 1)", bundle: .module)
        let color = PinboardColor.nextColorName(after: store.pinboards.map(\.colorName))
        guard let pinboard = store.createPinboard(named: name, colorName: color) else { return nil }
        if let item { store.move(item, to: pinboard) }
        startRenaming(pinboard)
        return pinboard
    }

    /// Opens the card's title for editing, holding its name (empty when it has none: the editor then
    /// shows the source app's name, which an empty name leaves).
    func startRenaming(_ item: Clip) {
        startRenaming(.clip(item.id), draft: item.title ?? "")
    }

    /// Opens the pinboard's chip for naming, holding its current name.
    func startRenaming(_ pinboard: Pinboard) {
        startRenaming(.pinboard(pinboard.id), draft: pinboard.name)
    }

    private func startRenaming(_ target: RenameTarget, draft: String) {
        // One editor at a time: one still open is saved first, as leaving it would.
        if renaming != target { commitRename() }
        nameDraft = draft
        renaming = target
    }

    /// Return, or the focus leaving the editor: saves the name. A card's blank name clears it (the card
    /// shows its source app again); a pinboard's blank name keeps the old one.
    func commitRename() {
        guard let target = renaming else { return }
        renaming = nil
        switch target {
        case .clip(let id):
            guard let item = store.items.first(where: { $0.id == id }) else { return }
            let name = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            store.rename(item, to: name.isEmpty ? nil : name)
        case .pinboard(let id):
            guard let pinboard = store.pinboards.first(where: { $0.id == id }) else { return }
            store.renamePinboard(pinboard, to: nameDraft)
        }
    }

    /// Esc: the name stays as it was (a new pinboard keeps its default name).
    func cancelRename() {
        renaming = nil
    }

    /// Back to the full, unfiltered history.
    func resetFilters() {
        query = ""
        filter = ClipFilter()
    }

    /// Pin or unpin a card (⌘P, its menu). The pin moves it, to the front or back among the rest by time;
    /// it becomes the selection and the row follows it there, so it never just leaves the view.
    func togglePin(_ item: Clip) {
        store.togglePin(item)
        selectedID = item.id
        followToken &+= 1
    }

    /// Puts a card in a pinboard, or in none ("Move to Pinboard"). The card keeps its place; a pinboard it
    /// newly arrives in catches it (`pinboardCatch`), so the toolbar shows where it went. In a pinboard's
    /// own view the card may leave the row, and the selection then falls to the card at its place.
    func move(_ item: Clip, to pinboard: Pinboard?) {
        let arrives = pinboard.map { $0.id != item.pinboardID } ?? false
        store.move(item, to: pinboard)
        if let pinboard, arrives {
            catchSerial &+= 1
            pinboardCatch = PinboardCatch(pinboardID: pinboard.id, serial: catchSerial)
        }
    }

    /// Delete a card, select the neighbor now at the same position so repeated deletes keep the user's
    /// place, and offer the undo. Deleting can make SwiftUI drop the search field's focus, so it is
    /// re-claimed.
    func delete(_ item: Clip) {
        let index = filteredItems.firstIndex { $0.id == item.id } ?? 0
        store.delete(item)
        let remaining = filteredItems
        selectedID = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
        offersUndo = true
        requestSearchFocus()
    }

    /// Restore the most recently deleted card (⌘Z, or the toast) and select it so the recovery is
    /// visible; the toast goes. If the active filter hides the restored card, fall back to the full
    /// history — otherwise the selection would point off-screen and the next paste would act on a
    /// different card.
    func undoDelete() {
        offersUndo = false
        guard let restored = store.undoDelete() else { return }
        if !filteredItems.contains(where: { $0.id == restored.id }) {
            resetFilters()
        }
        selectedID = restored.id
        // After the row has scrolled to it.
        point(at: restored.id, after: Theme.Motion.Duration.slow)
    }

    /// At a show: points out the first card, the one selected, after the panel's entrance. False when
    /// there is no card to point at, so the caller can try again at a later show.
    func echoFirstCard() -> Bool {
        guard let first = filteredItems.first else { return false }
        point(at: first.id, after: Theme.Motion.Duration.appear)
        return true
    }

    private func point(at id: Clip.ID, after delay: Double) {
        echoSerial &+= 1
        let echo = CardEcho(clipID: id, serial: echoSerial, delay: delay)
        self.echo = echo
        // Taken back once it has played, so a card leaving the lazy row and coming back doesn't echo again.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay + Theme.Motion.Duration.linger))
            if self?.echo == echo { self?.echo = nil }
        }
    }
}

/// A pinboard receiving a card from a card's menu. `serial` tells one catch from the next.
struct PinboardCatch: Equatable {
    let pinboardID: Pinboard.ID
    let serial: Int
}

/// Why the panel shows no cards. The panel narrows the history in layers, from the outside in: the
/// pinboard, then the type, then the search text. The reason is the outermost layer that leaves nothing
/// on its own, since clearing any layer inside it would still show nothing (docs/DESIGN.md "空状态").
enum PanelEmptyReason: Hashable {
    /// Nothing copied yet, or everything cleared.
    case noHistory
    /// The selected pinboard holds no cards.
    case emptyPinboard(Pinboard.ID)
    /// No card of the chosen type, in the selected pinboard if there is one.
    case noKind(ClipKind)
    /// There are cards, and none of them matches the search text.
    case noMatches

    /// Why `filter` and a search leave nothing of `items`, the whole history.
    init(items: [Clip], filter: ClipFilter) {
        guard !items.isEmpty else {
            self = .noHistory
            return
        }
        // The filter's own rules (`ClipFilter`), one layer at a time.
        let scope = items.filter(filter.keepsPinboard)
        if let pinboardID = filter.pinboardID, scope.isEmpty {
            self = .emptyPinboard(pinboardID)
            return
        }
        if let kind = filter.kind, !scope.contains(where: filter.keepsKind) {
            self = .noKind(kind)
            return
        }
        self = .noMatches
    }
}
