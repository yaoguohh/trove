import AppKit
import SwiftUI
import CoreGraphics
import Testing
@testable import Trove

/// Which cards show a number while ⌘ is held: from the left, each at least half in view, nine at most.
/// Cards 200 wide, 12 apart, after a 12pt inset: card n starts at 12 + 212n.
struct CardNumberingTests {
    private func positions(count: Int = 20, rowMinX: CGFloat = 0, viewport: CGFloat = 1000) -> [Int] {
        CardNumbering.positions(count: count, rowMinX: rowMinX, viewport: viewport, leading: 12, cardWidth: 200, spacing: 12)
    }

    @Test func atRestTheCardsInViewFromTheFirst() {
        // 1000 wide: cards 0–3 whole, card 4 (860–1060) shows 140 of 200, more than half.
        #expect(positions() == [0, 1, 2, 3, 4])
    }
    @Test func aCardMostlyOutOfViewOnTheRightIsNotNumbered() {
        // 900 wide: card 4 shows 40 of 200.
        #expect(positions(viewport: 900) == [0, 1, 2, 3])
    }
    @Test func scrolledTheHalfHiddenFirstCardIsSkipped() {
        // Scrolled 330: card 1 spans −106…94, under half in view; card 2 starts at 106.
        #expect(positions(rowMinX: -330).first == 2)
        // Scrolled 300: card 1 spans −76…124, more than half in view.
        #expect(positions(rowMinX: -300).first == 1)
    }
    @Test func neverMoreThanNine() {
        #expect(positions(count: 40, viewport: 3000) == Array(0..<9))
    }
    @Test func fewerCardsThanRoom() {
        #expect(positions(count: 2) == [0, 1])
        #expect(positions(count: 0).isEmpty)
    }
    @Test func noViewportNoNumbers() {
        #expect(positions(viewport: 0).isEmpty)
    }
}

/// ⌘ and a digit key: the card with that number, by the key whatever the layout types on it.
struct CardNumberingKeyTests {
    private func intent(_ key: KeyEquivalent, _ modifiers: EventModifiers) -> PanelKeyIntent {
        PanelKeyboard.intent(key: key, modifiers: modifiers, state: PanelInputState(
            queryIsEmpty: true, hasKindFilter: false, inPinboard: false, hasSelection: true,
            peekVisible: false, canUndoDelete: false
        ))
    }

    @Test func commandDigitPastesThatNumber() {
        #expect(intent("1", .command) == .pasteNumbered(1))
        #expect(intent("9", .command) == .pasteNumbered(9))
    }
    @Test func otherDigitsAndModifiersPassThrough() {
        #expect(intent("0", .command) == .passThrough)
        #expect(intent("1", []) == .passThrough)
        #expect(intent("1", [.command, .shift]) == .passThrough)
        #expect(intent("1", [.command, .option]) == .passThrough)
    }
    @Test func theDigitRowDecodesByKey() {
        // On AZERTY the 1 key types "&" unshifted; ⌘ and it is still ⌘1.
        let decoded = PanelKeyEvent.decode(keyCode: UInt16(18), modifierRaw: NSEvent.ModifierFlags.command.rawValue, characters: "&")
        #expect(decoded?.key == KeyEquivalent("1"))
        #expect(decoded?.modifiers == .command)
    }
}

/// The model numbers the cards in view while ⌘ is held, and follows the scroll.
@MainActor
struct PanelViewModelCardNumberTests {
    private func model(_ count: Int) -> PanelViewModel {
        let (store, _) = makeTempStore()
        for i in 0..<count { store.add(text: "item-\(i)", sourceApp: "Test") }
        let model = PanelViewModel(store: store)
        model.cardSize = .small   // 200 wide
        model.cardRowResized(viewport: 1000)
        model.cardRowMoved(minX: 0)
        return model
    }

    @Test func numbersOnlyWhileShown() {
        let model = model(6)
        #expect(model.cardNumbers.isEmpty)
        model.showCardNumbers(true)
        let items = model.filteredItems
        #expect(model.cardNumbers == [items[0].id: 1, items[1].id: 2, items[2].id: 3, items[3].id: 4, items[4].id: 5])
        model.showCardNumbers(false)
        #expect(model.cardNumbers.isEmpty)
    }
    @Test func theNumbersFollowTheScroll() {
        let model = model(10)
        model.showCardNumbers(true)
        model.cardRowMoved(minX: -330)
        #expect(model.cardNumbers[model.filteredItems[2].id] == 1)
        #expect(model.cardNumbers[model.filteredItems[0].id] == nil)
    }
    @Test func aNumberFindsItsCardShownOrNot() {
        let model = model(6)
        #expect(model.numberedItem(2)?.id == model.filteredItems[1].id)
        #expect(model.numberedItem(9) == nil)
    }
}
