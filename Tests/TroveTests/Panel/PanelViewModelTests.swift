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
        #expect(model.renamingPinboardID == board.id)
        #expect(model.pinboardNameDraft == board.name)
        #expect(model.isRenaming)
    }

    // From a card's "Move to Pinboard" menu: the card goes straight in.
    @Test func aNewPinboardFromACardHoldsIt() throws {
        let model = makeModel(itemCount: 2)
        let card = model.filteredItems[1]
        let board = try #require(model.createPinboard(holding: card))
        let moved = try #require(model.store.items.first { $0.id == card.id })
        #expect(moved.pinboardID == board.id)
        #expect(moved.isPinned)
    }

    @Test func committingSavesTheTypedName() throws {
        let model = makeModel(itemCount: 0)
        let board = try #require(model.createPinboard())
        model.pinboardNameDraft = " Work "
        model.commitPinboardRename()
        #expect(model.store.pinboards.first { $0.id == board.id }?.name == "Work")
        #expect(model.renamingPinboardID == nil)
    }

    // Esc, or a blank name: the pinboard keeps the name it had.
    @Test func cancellingOrABlankNameKeepsTheName() throws {
        let model = makeModel(itemCount: 0)
        let board = try #require(model.createPinboard())
        model.pinboardNameDraft = "Draft"
        model.cancelPinboardRename()
        model.startRenaming(board)
        model.pinboardNameDraft = "  "
        model.commitPinboardRename()
        #expect(model.store.pinboards.map(\.name) == [board.name])
        #expect(!model.isRenaming)
    }

    @Test func aShowEndsNaming() throws {
        let model = makeModel(itemCount: 0)
        _ = try #require(model.createPinboard())
        model.prepareForShow()
        #expect(model.renamingPinboardID == nil)
    }
}
