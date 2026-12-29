import Foundation
import Testing
@testable import Trove

@MainActor
private func makeModel(itemCount: Int) -> PanelViewModel {
    let (store, _) = makeTempStore()
    for i in 0..<itemCount {
        store.add(text: "item-\(i)", sourceApp: "Test")
    }
    return PanelViewModel(store: store)
}

@MainActor
struct PanelViewModelSelectionTests {
    @Test func selectFirstPicksTheTopItem() {
        let model = makeModel(itemCount: 4)
        model.selectFirst()
        #expect(model.selectedID == model.filteredItems.first?.id)
    }

    @Test func moveSelectionAdvancesAndClampsAtEnds() {
        let model = makeModel(itemCount: 4)
        let items = model.filteredItems
        #expect(items.count == 4)
        model.selectFirst()

        model.moveSelection(by: 1)
        #expect(model.selectedID == items[1].id)

        // Clamp at the top — can't move before the first.
        model.moveSelection(by: -5)
        #expect(model.selectedID == items[0].id)

        // Clamp at the bottom — a big "page" jump (⌘→) can't overshoot the last.
        model.moveSelection(by: 99)
        #expect(model.selectedID == items.last?.id)
    }

    @Test func moveSelectionOnEmptyListIsSafe() {
        let model = makeModel(itemCount: 0)
        model.selectFirst()
        #expect(model.selectedID == nil)
        model.moveSelection(by: 1)   // must not crash or set a bogus id
        #expect(model.selectedID == nil)
    }

    @Test func filteredItemsFollowQueryAndStoreChanges() {
        let model = makeModel(itemCount: 4)   // item-0 … item-3, newest first
        #expect(model.filteredItems.count == 4)

        model.query = "item-2"
        #expect(model.filteredItems.map(\.text) == ["item-2"])

        // A new clip arriving while a query is active is filtered into the published result.
        model.store.add(text: "item-22", sourceApp: "Test")
        #expect(model.filteredItems.map(\.text) == ["item-22", "item-2"])

        model.query = ""
        #expect(model.filteredItems.count == 5)

        model.filter.kind = .image
        #expect(model.filteredItems.isEmpty)
    }

    @Test func selectionChangeHookFiresOnlyOnRealChange() {
        let model = makeModel(itemCount: 3)
        var fired = 0
        model.onSelectionChange = { fired += 1 }

        model.selectFirst()
        let afterFirst = fired
        #expect(afterFirst >= 1)

        // Re-assigning the same id is a no-op (the didSet guards on oldValue).
        model.selectedID = model.selectedID
        #expect(fired == afterFirst)

        // A genuine move fires exactly once more.
        model.moveSelection(by: 1)
        #expect(fired == afterFirst + 1)
    }
}

@MainActor
struct PanelViewModelActionTests {
    @Test func queryChangeSelectsTheTopResult() {
        let model = makeModel(itemCount: 4)
        model.moveSelection(by: 2)
        model.query = "item"
        #expect(model.selectedID == model.filteredItems.first?.id)
    }

    @Test func deleteSelectsTheNeighborAtTheSamePosition() {
        let model = makeModel(itemCount: 4)   // item-3, item-2, item-1, item-0
        model.selectedID = model.filteredItems[1].id
        model.delete(model.filteredItems[1])
        #expect(model.filteredItems.map(\.text) == ["item-3", "item-1", "item-0"])
        #expect(model.selectedItem?.text == "item-1")
    }

    @Test func undoResetsAFilterThatWouldHideTheRestoredCard() {
        let model = makeModel(itemCount: 2)
        let board = makePinboards(1, in: model.store)[0]
        model.store.move(model.filteredItems[0], to: board)
        let loose = model.filteredItems.first { $0.pinboardID == nil }!
        model.delete(loose)
        model.filter.pinboardID = board.id     // the restored card is not on this board

        model.undoDelete()

        #expect(model.filter == ClipFilter())
        #expect(model.selectedID == loose.id)
    }
}

/// A pin moves a card in the row; the row goes with it, selected. A card that leaves the row hands the
/// selection to the card now at its place.
@MainActor
struct PanelViewModelFollowTests {
    @Test func aPinSelectsTheCardAndTheRowFollowsIt() {
        let model = makeModel(itemCount: 4)   // item-3, item-2, item-1, item-0
        model.selectFirst()
        let card = model.filteredItems[2]     // item-1, pinned from its menu while item-3 is selected
        let token = model.followToken

        model.togglePin(card)

        #expect(model.filteredItems.first?.id == card.id)
        #expect(model.selectedID == card.id)
        #expect(model.followToken == token &+ 1)
    }

    @Test func anUnpinFollowsTheCardBackToItsTime() {
        let model = makeModel(itemCount: 4)
        let card = model.filteredItems[3]     // item-0, the oldest
        model.togglePin(card)
        let token = model.followToken

        model.togglePin(card)

        #expect(model.filteredItems.last?.id == card.id)
        #expect(model.selectedID == card.id)
        #expect(model.followToken == token &+ 1)
    }

    @Test func theSelectedCardLeavingThePinboardSelectsTheCardAtItsPlace() throws {
        let model = makeModel(itemCount: 4)
        let board = try #require(makePinboards(1, in: model.store).first)
        for item in model.store.items { model.store.move(item, to: board) }
        model.filter.pinboardID = board.id
        let shown = model.filteredItems.map(\.text)  // item-3, item-2, item-1, item-0
        model.selectedID = model.filteredItems[1].id

        model.store.move(model.filteredItems[1], to: nil)

        #expect(model.filteredItems.map(\.text) == shown.filter { $0 != "item-2" })
        #expect(model.selectedItem?.text == "item-1")
        #expect(model.selectedID == model.selectedItem?.id)
    }

    @Test func anotherCardLeavingKeepsTheSelection() throws {
        let model = makeModel(itemCount: 3)
        let board = try #require(makePinboards(1, in: model.store).first)
        for item in model.store.items { model.store.move(item, to: board) }
        model.filter.pinboardID = board.id
        let selected = model.filteredItems[2].id
        model.selectedID = selected

        model.store.move(model.filteredItems[0], to: nil)

        #expect(model.selectedID == selected)
    }

    @Test func theLastCardLeavingClearsTheSelection() throws {
        let model = makeModel(itemCount: 1)
        let board = try #require(makePinboards(1, in: model.store).first)
        model.store.move(model.store.items[0], to: board)
        model.filter.pinboardID = board.id
        model.selectFirst()

        model.store.move(model.filteredItems[0], to: nil)

        #expect(model.filteredItems.isEmpty)
        #expect(model.selectedID == nil)
    }
}

/// An image copied just before the search is found only once its words are read: the card that then comes
/// to the empty row is the one Return pastes, so it is selected.
@MainActor
struct PanelViewModelLateMatchTests {
    @Test func theFirstCardToMatchIsSelected() throws {
        let (store, _) = makeTempStore()
        store.addImage(data: Data("png".utf8), sourceApp: "X")
        let image = try #require(store.items.first)
        let model = PanelViewModel(store: store)
        model.prepareForShow()
        model.query = "invoice"
        #expect(model.filteredItems.isEmpty)
        #expect(model.selectedID == nil)

        store.setRecognizedText("Invoice 2026", for: image.id)

        #expect(model.filteredItems.map(\.id) == [image.id])
        #expect(model.selectedID == image.id)
        #expect(model.emptyReason == nil)
    }

    @Test func aLaterMatchLeavesTheSelectionAlone() throws {
        let (store, _) = makeTempStore()
        store.add(text: "invoice draft", sourceApp: "X")
        store.addImage(data: Data("png".utf8), sourceApp: "X")
        let image = try #require(store.items.first { $0.kind == .image })
        let model = PanelViewModel(store: store)
        model.prepareForShow()
        model.query = "invoice"
        let selected = model.selectedID

        store.setRecognizedText("Invoice 2026", for: image.id)

        #expect(model.filteredItems.count == 2)
        #expect(model.selectedID == selected)
    }
}

/// "Move to Pinboard" from a card's menu: the pinboard the card arrives in catches it, so its chip can show
/// where the card went.
@MainActor
struct PanelViewModelPinboardCatchTests {
    @Test func thePinboardACardArrivesInCatchesIt() throws {
        let model = makeModel(itemCount: 2)
        let boards = makePinboards(2, in: model.store)

        model.move(model.filteredItems[0], to: boards[1])
        let first = try #require(model.pinboardCatch)
        #expect(first.pinboardID == boards[1].id)

        model.move(model.filteredItems[1], to: boards[1])
        #expect(model.pinboardCatch?.pinboardID == boards[1].id)
        #expect(model.pinboardCatch != first)
    }

    @Test func leavingOrStayingCatchesNothing() throws {
        let model = makeModel(itemCount: 1)
        let board = try #require(makePinboards(1, in: model.store).first)
        model.move(model.filteredItems[0], to: board)
        let caught = model.pinboardCatch

        model.move(model.filteredItems[0], to: board)     // already in it
        #expect(model.pinboardCatch == caught)
        model.move(model.filteredItems[0], to: nil)       // out of any pinboard
        #expect(model.pinboardCatch == caught)
        #expect(model.filteredItems[0].pinboardID == nil)
    }
}

/// The panel points a card out once: the first card at a fresh install's first show with one, and a card
/// ⌘Z (or the toast) brought back.
@MainActor
struct PanelViewModelEchoTests {
    @Test func theFirstCardIsPointedOutAfterTheEntrance() {
        let model = makeModel(itemCount: 3)
        model.prepareForShow()

        #expect(model.echoFirstCard())
        #expect(model.echo?.clipID == model.filteredItems.first?.id)
        #expect(model.echo?.clipID == model.selectedID)
        #expect(model.echo?.delay == Theme.Motion.Duration.appear)
    }

    // Nothing to point at yet: the caller keeps its flag for a later show.
    @Test func anEmptyPanelPointsAtNothing() {
        let model = makeModel(itemCount: 0)
        model.prepareForShow()

        #expect(!model.echoFirstCard())
        #expect(model.echo == nil)
    }

    @Test func anUndoPointsOutTheRestoredCardAfterTheScroll() {
        let model = makeModel(itemCount: 3)
        let deleted = model.filteredItems[1]
        model.delete(deleted)

        model.undoDelete()

        #expect(model.echo?.clipID == deleted.id)
        #expect(model.echo?.delay == Theme.Motion.Duration.slow)
    }

    @Test func eachEchoIsANewOne() {
        let model = makeModel(itemCount: 3)
        model.delete(model.filteredItems[0])
        model.undoDelete()
        let first = model.echo
        model.delete(model.filteredItems[0])
        model.undoDelete()

        #expect(model.echo != first)
        #expect(model.echo?.clipID == first?.clipID)
    }

    // Once it has played, it is taken back: a card leaving the lazy row and coming back doesn't echo again.
    @Test func anEchoIsTakenBackOnceItHasPlayed() async throws {
        let model = makeModel(itemCount: 2)
        #expect(model.echoFirstCard())
        #expect(model.echo != nil)
        // Polled rather than slept once: other tests share the main actor and can hold it up.
        let played = Theme.Motion.Duration.appear + Theme.Motion.Duration.linger
        let deadline = ContinuousClock.now + .seconds(played + 3)
        while model.echo != nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(model.echo == nil)
    }
}

/// A delete offers its undo in the toolbar's toast until the undo, a new search or filter, or the next
/// show; moving around the cards keeps it.
@MainActor
struct PanelViewModelUndoOfferTests {
    @Test func aDeleteOffersTheUndoAndTheUndoTakesItBack() {
        let model = makeModel(itemCount: 3)
        #expect(!model.offersUndo)
        let deleted = model.filteredItems[1]
        model.delete(deleted)
        #expect(model.offersUndo)
        model.moveSelection(by: 1)
        #expect(model.offersUndo)

        model.undoDelete()
        #expect(!model.offersUndo)
        #expect(model.selectedID == deleted.id)
    }

    @Test func aNewSearchOrFilterTakesTheOfferBack() {
        let model = makeModel(itemCount: 3)
        model.delete(model.filteredItems[0])
        model.query = "item"
        #expect(!model.offersUndo)

        model.delete(model.filteredItems[0])
        #expect(model.offersUndo)
        model.filter.kind = .text
        #expect(!model.offersUndo)
    }

    @Test func theNextShowTakesTheOfferBack() {
        let model = makeModel(itemCount: 2)
        model.delete(model.filteredItems[0])
        model.didHide()
        model.prepareForShow()
        #expect(!model.offersUndo)
    }

    // Deleting from a search result keeps the search; the undo then brings the card back into it.
    @Test func undoInsideASearchRestoresIntoIt() {
        let model = makeModel(itemCount: 3)
        model.query = "item-1"
        let deleted = model.filteredItems[0]
        model.delete(deleted)
        #expect(model.filteredItems.isEmpty)
        #expect(model.offersUndo)

        model.undoDelete()
        #expect(model.query == "item-1")
        #expect(model.filteredItems.map(\.id) == [deleted.id])
    }
}

@MainActor
struct PanelViewModelPresentationTests {
    // While the panel is hidden a copy only marks the result stale; the next show brings it in and
    // selects it.
    @Test func historyChangesWhileHiddenArriveOnTheNextShow() {
        let model = makeModel(itemCount: 2)
        model.prepareForShow()
        model.didHide()

        model.store.add(text: "copied-while-hidden", sourceApp: "Test")
        #expect(model.filteredItems.count == 2)

        model.prepareForShow()
        #expect(model.filteredItems.count == 3)
        #expect(model.filteredItems.first?.text == "copied-while-hidden")
        #expect(model.selectedID == model.filteredItems.first?.id)
    }

    // A show that moves the selection asks the view to jump (once); one that doesn't, doesn't.
    @Test func showJumpsOnlyWhenItMovesTheSelection() {
        let model = makeModel(itemCount: 3)
        model.prepareForShow()
        #expect(model.consumeJumpToSelection())
        #expect(!model.consumeJumpToSelection())

        model.moveSelection(by: 2)
        model.prepareForShow()
        #expect(model.consumeJumpToSelection())

        model.prepareForShow()
        #expect(!model.consumeJumpToSelection())
    }

    @Test func eachShowAdvancesTheTimeReference() async throws {
        let model = makeModel(itemCount: 1)
        model.prepareForShow()
        let first = model.shownAt
        try await Task.sleep(for: .milliseconds(5))
        model.prepareForShow()
        #expect(model.shownAt > first)
    }
}

/// A new pinboard is named in place, as a rename is: it is made at once with a default name and the next
/// free color, and its chip opens for naming.
@MainActor
struct PanelViewModelNewPinboardTests {
    @Test func aNewPinboardOpensForNamingWithItsDefaultName() throws {
        let model = makeModel(itemCount: 1)
        makePinboards(1, in: model.store)            // its color is red
        let board = try #require(model.createPinboard())
        #expect(model.store.pinboards.last == board)
        #expect(board.name == String(localized: "Pinboard \(2)", bundle: .module))
        #expect(board.colorName == "yellow")
        #expect(model.renaming == .pinboard(board.id))
        #expect(model.nameDraft == board.name)
        #expect(model.isRenaming)
    }

    // From a card's "Move to Pinboard" menu: the card goes straight in.
    @Test func aNewPinboardFromACardHoldsIt() throws {
        let model = makeModel(itemCount: 2)
        let card = model.filteredItems[1]
        let board = try #require(model.createPinboard(holding: card))
        let moved = try #require(model.store.items.first { $0.id == card.id })
        #expect(moved.pinboardID == board.id)
        #expect(!moved.isPinned) // filed, not pinned (docs/adr/history-and-pinboards.md)
    }

    @Test func committingSavesTheTypedName() throws {
        let model = makeModel(itemCount: 0)
        let board = try #require(model.createPinboard())
        model.nameDraft = " Work "
        model.commitRename()
        #expect(model.store.pinboards.first { $0.id == board.id }?.name == "Work")
        #expect(model.renaming == nil)
    }

    // Esc, or a blank name: the pinboard keeps the name it had.
    @Test func cancellingOrABlankNameKeepsTheName() throws {
        let model = makeModel(itemCount: 0)
        let board = try #require(model.createPinboard())
        model.nameDraft = "Draft"
        model.cancelRename()
        model.startRenaming(board)
        model.nameDraft = "  "
        model.commitRename()
        #expect(model.store.pinboards.map(\.name) == [board.name])
        #expect(!model.isRenaming)
    }

    @Test func aShowEndsNaming() throws {
        let model = makeModel(itemCount: 0)
        _ = try #require(model.createPinboard())
        model.prepareForShow()
        #expect(model.renaming == nil)
    }
}

/// A card's title is named in place the same way a pinboard is (`PanelViewModel.renaming`).
@MainActor
struct PanelViewModelRenameCardTests {
    @Test func renamingACardHoldsItsNameAndSavesTheTypedOne() throws {
        let model = makeModel(itemCount: 2)
        let card = model.filteredItems[0]
        model.startRenaming(card)
        #expect(model.renaming == .clip(card.id))
        #expect(model.nameDraft.isEmpty)
        #expect(model.isRenaming)
        model.nameDraft = " Notes "
        model.commitRename()
        #expect(model.store.items.first { $0.id == card.id }?.title == "Notes")
        #expect(model.renaming == nil)

        model.startRenaming(try #require(model.store.items.first { $0.id == card.id }))
        #expect(model.nameDraft == "Notes")
    }

    // A blank name clears the card's name: it shows its source app again. Esc keeps the name it had.
    @Test func aBlankNameClearsItAndCancellingKeepsIt() throws {
        let model = makeModel(itemCount: 1)
        let card = model.filteredItems[0]
        model.store.rename(card, to: "Notes")
        model.startRenaming(card)
        model.nameDraft = "Draft"
        model.cancelRename()
        #expect(model.store.items[0].title == "Notes")
        model.startRenaming(model.store.items[0])
        model.nameDraft = "   "
        model.commitRename()
        #expect(model.store.items[0].title == nil)
        #expect(!model.store.items[0].isRenamed)
    }

    // One editor at a time: opening another saves the one still open, as the focus leaving it would.
    @Test func namingSomethingElseSavesTheOpenName() throws {
        let model = makeModel(itemCount: 1)
        let card = model.filteredItems[0]
        model.startRenaming(card)
        model.nameDraft = "Notes"
        let board = try #require(model.createPinboard())
        #expect(model.store.items[0].title == "Notes")
        #expect(model.renaming == .pinboard(board.id))
        #expect(model.nameDraft == board.name)
    }
}

/// Why the panel is empty: the outermost layer (history, then pinboard, then type, then search text)
/// that leaves nothing on its own.
@MainActor
struct PanelEmptyReasonTests {
    /// Two texts and a link, and an empty pinboard plus one holding the link.
    private func makeModel() -> (PanelViewModel, empty: Pinboard, links: Pinboard) {
        let (store, _) = makeTempStore()
        store.add(text: "alpha", sourceApp: "Test")
        store.add(text: "beta", sourceApp: "Test")
        store.add(text: "https://example.com", sourceApp: "Test")
        let boards = makePinboards(2, in: store)
        store.move(store.items.first { $0.kind == .link }!, to: boards[1])
        return (PanelViewModel(store: store), boards[0], boards[1])
    }

    @Test func cardsToShowHaveNoReason() {
        let (model, _, links) = makeModel()
        #expect(model.emptyReason == nil)
        model.query = "alp"
        #expect(model.emptyReason == nil)
        model.filter = ClipFilter(kind: .link, pinboardID: links.id)
        model.query = "example"
        #expect(model.emptyReason == nil)
    }

    // Nothing copied: that is the reason whatever else is set.
    @Test func anEmptyHistoryOutranksEverything() {
        let (store, _) = makeTempStore()
        let board = makePinboards(1, in: store)[0]
        let model = PanelViewModel(store: store)
        #expect(model.emptyReason == .noHistory)
        model.filter = ClipFilter(kind: .image, pinboardID: board.id)
        model.query = "anything"
        #expect(model.emptyReason == .noHistory)
    }

    @Test func aSearchWithNoMatch() {
        let (model, _, _) = makeModel()
        model.query = "zzz"
        #expect(model.emptyReason == .noMatches)
    }

    @Test func anEmptyPinboard() {
        let (model, empty, _) = makeModel()
        model.filter.pinboardID = empty.id
        #expect(model.emptyReason == .emptyPinboard(empty.id))
    }

    // Searching or choosing a type inside an empty pinboard: the pinboard is what's empty.
    @Test func anEmptyPinboardOutranksTheTypeAndTheSearch() {
        let (model, empty, _) = makeModel()
        model.filter = ClipFilter(kind: .link, pinboardID: empty.id)
        model.query = "zzz"
        #expect(model.emptyReason == .emptyPinboard(empty.id))
    }

    @Test func aTypeWithNoCards() {
        let (model, _, _) = makeModel()
        model.filter.kind = .image
        #expect(model.emptyReason == .noKind(.image))
    }

    // The type is looked for in the pinboard: links exist, just not on a board holding only texts.
    @Test func aTypeWithNoCardsInThePinboard() {
        let (model, _, links) = makeModel()
        model.filter = ClipFilter(kind: .text, pinboardID: links.id)
        #expect(model.emptyReason == .noKind(.text))
    }

    @Test func aTypeWithNoCardsOutranksTheSearch() {
        let (model, _, _) = makeModel()
        model.filter.kind = .code
        model.query = "zzz"
        #expect(model.emptyReason == .noKind(.code))
    }

    // Cards of the type are in the pinboard, and the search text matches none of them.
    @Test func aSearchWithNoMatchInsideATypeAndAPinboard() {
        let (model, _, links) = makeModel()
        model.filter = ClipFilter(kind: .link, pinboardID: links.id)
        model.query = "alpha"
        #expect(model.emptyReason == .noMatches)
    }

    // The reason follows the history: a card arriving, or moving into the pinboard, ends it.
    @Test func theReasonFollowsTheHistory() {
        let (store, _) = makeTempStore()
        let model = PanelViewModel(store: store)
        #expect(model.emptyReason == .noHistory)
        store.add(text: "first", sourceApp: "Test")
        #expect(model.emptyReason == nil)

        let board = makePinboards(1, in: store)[0]
        model.filter.pinboardID = board.id
        #expect(model.emptyReason == .emptyPinboard(board.id))
        store.move(store.items[0], to: board)
        #expect(model.emptyReason == nil)
    }
}
