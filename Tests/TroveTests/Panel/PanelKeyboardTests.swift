import SwiftUI
import Testing
@testable import Trove

/// Pins the panel keyboard model (PanelKeyboard.intent) — the most regression-prone surface — as a
/// pure decision table. The search field is always focused; these are the keys it intercepts.
private func decide(
    _ key: KeyEquivalent,
    _ modifiers: EventModifiers = [],
    queryEmpty: Bool = true,
    kind: Bool = false,
    pinboard: Bool = false,
    hasSelection: Bool = true,
    peek: Bool = false,
    canUndo: Bool = false,
    offersUndo: Bool = false,
    searchSelection: Bool = false,
    caret: SearchCaret = .atEnd,
    atFirstCard: Bool = false
) -> PanelKeyIntent {
    PanelKeyboard.intent(
        key: key,
        modifiers: modifiers,
        state: PanelInputState(
            queryIsEmpty: queryEmpty,
            hasKindFilter: kind,
            inPinboard: pinboard,
            hasSelection: hasSelection,
            peekVisible: peek,
            canUndoDelete: canUndo,
            offersUndo: offersUndo,
            searchHasSelection: searchSelection,
            searchCaret: caret,
            atFirstCard: atFirstCard
        )
    )
}

/// Esc takes away one layer per press: the peek, the search text, the type token, the pinboard, and
/// only then the panel.
struct PanelKeyboardEscapeTests {
    @Test func dismissesPeekFirst() {
        #expect(decide(.escape, queryEmpty: false, kind: true, pinboard: true, peek: true) == .dismissPeek)
    }
    @Test func clearsTheSearchTextBeforeTheFilters() {
        #expect(decide(.escape, queryEmpty: false, kind: true, pinboard: true) == .clearQuery)
        #expect(decide(.escape, queryEmpty: false) == .clearQuery)
    }
    @Test func clearsTheTypeTokenBeforeLeavingThePinboard() {
        #expect(decide(.escape, kind: true, pinboard: true) == .clearKind)
        #expect(decide(.escape, kind: true) == .clearKind)
    }
    @Test func leavesThePinboardBeforeClosing() {
        #expect(decide(.escape, pinboard: true) == .leavePinboard)
    }
    @Test func closesWithNothingLeftToClear() {
        #expect(decide(.escape) == .closePanel)
    }
    @Test func escapeWithAModifierPassesThrough() {
        #expect(decide(.escape, [.command], kind: true) == .passThrough)
    }
}

struct PanelKeyboardReturnTests {
    @Test func returnPastes() {
        #expect(decide(.return) == .paste)
    }
    @Test func keypadEnterAlsoPastes() {
        // The numeric-keypad Enter key arrives as the ETX character, not .return.
        #expect(decide(KeyEquivalent("\u{0003}")) == .paste)
    }
    @Test func optionReturnPassesThrough() {
        #expect(decide(.return, [.option]) == .passThrough)
    }
    @Test func returnWithUnhandledModifierPassesThrough() {
        #expect(decide(.return, [.command]) == .passThrough)
    }
}

struct PanelKeyboardNavigationTests {
    @Test func arrowsMoveSelection() {
        #expect(decide(.leftArrow) == .moveSelection(-1))
        #expect(decide(.rightArrow) == .moveSelection(1))
    }
    @Test func verticalArrowsPassThrough() {
        // Horizontal strip — ↑/↓ aren't intercepted; they fall through to the search field.
        #expect(decide(.upArrow) == .passThrough)
        #expect(decide(.downArrow) == .passThrough)
    }
    @Test func commandArrowsPage() {
        #expect(decide(.leftArrow, [.command]) == .pageSelection(-1))
        #expect(decide(.rightArrow, [.command]) == .pageSelection(1))
    }
    @Test func shiftDoesNotBlockArrowNavigation() {
        #expect(decide(.leftArrow, [.shift]) == .moveSelection(-1))
    }
}

/// Once the search has text, the arrows and deletes edit it while the caret is inside it, and act on the cards
/// while the caret is at its end.
struct PanelKeyboardSearchTextTests {
    @Test func atTheEndOfTheTextTheArrowsStillPickAResult() {
        #expect(decide(.rightArrow, queryEmpty: false, atFirstCard: true) == .moveSelection(1))
        #expect(decide(.leftArrow, queryEmpty: false) == .moveSelection(-1))
        #expect(decide(.rightArrow, [.command], queryEmpty: false) == .pageSelection(1))
        #expect(decide(.leftArrow, [.command], queryEmpty: false) == .pageSelection(-1))
    }
    @Test func leftGoesIntoTheTextWithNoCardToGoTo() {
        #expect(decide(.leftArrow, queryEmpty: false, atFirstCard: true) == .passThrough)
        #expect(decide(.leftArrow, [.command], queryEmpty: false, atFirstCard: true) == .passThrough)
    }
    @Test func shiftLeftSelectsText() {
        #expect(decide(.leftArrow, [.shift], queryEmpty: false) == .passThrough)
    }
    @Test func insideTheTextTheArrowsMoveTheCaret() {
        for modifiers in [EventModifiers(), .shift, .command] {
            #expect(decide(.leftArrow, modifiers, queryEmpty: false, caret: .inside) == .passThrough)
            #expect(decide(.rightArrow, modifiers, queryEmpty: false, caret: .inside) == .passThrough)
        }
    }
    @Test func insideTheTextTheDeletesTakeTextNotACard() {
        #expect(decide(.deleteForward, queryEmpty: false, caret: .inside) == .passThrough)
        #expect(decide(.delete, [.command], queryEmpty: false, caret: .inside) == .passThrough)
        // At its end there is nothing after the caret to delete: the card goes, as the menu says.
        #expect(decide(.deleteForward, queryEmpty: false) == .deleteSelectedCard)
        #expect(decide(.delete, [.command], queryEmpty: false) == .deleteSelectedCard)
    }
    @Test func withoutTheKeyboardInTheFieldTheyActOnTheCards() {
        #expect(decide(.leftArrow, queryEmpty: false, caret: .none, atFirstCard: true) == .moveSelection(-1))
        #expect(decide(.deleteForward, queryEmpty: false, caret: .none) == .deleteSelectedCard)
    }

    @MainActor
    @Test func theCaretIsReadFromTheFieldEditor() {
        let editor = NSTextView()
        editor.string = "搜索 a👍"
        let end = (editor.string as NSString).length
        editor.setSelectedRange(NSRange(location: end, length: 0))
        #expect(PanelController.searchCaret(in: editor) == .atEnd)
        editor.setSelectedRange(NSRange(location: 1, length: 0))
        #expect(PanelController.searchCaret(in: editor) == .inside)
        editor.setSelectedRange(NSRange(location: 0, length: end))
        #expect(PanelController.searchCaret(in: editor) == .inside)
        #expect(PanelController.searchCaret(in: nil) == .none)
    }
}

struct PanelKeyboardDeleteTests {
    @Test func forwardDeleteDeletesCard() {
        #expect(decide(.deleteForward) == .deleteSelectedCard)
    }
    @Test func commandBackspaceDeletesCard() {
        #expect(decide(.delete, [.command]) == .deleteSelectedCard)
    }
    @Test func plainBackspacePassesThroughToEditTheQuery() {
        #expect(decide(.delete) == .passThrough)
        #expect(decide(.delete, queryEmpty: false) == .passThrough)
    }
}

/// Space peeks in the browse state; once the search has text it types (a query can have spaces), and ⌘Y
/// peeks, as in Finder. An open peek closes on Space either way. IME composition is filtered out upstream.
struct PanelKeyboardSpaceTests {
    @Test func spacePeeksWhileTheSearchIsEmpty() {
        #expect(decide(.space, queryEmpty: true, hasSelection: true) == .togglePeek)
    }
    @Test func spaceTypesOnceTheSearchHasText() {
        #expect(decide(.space, queryEmpty: false, hasSelection: true) == .passThrough)
    }
    @Test func spaceTypesWhenNothingSelected() {
        #expect(decide(.space, hasSelection: false) == .passThrough)
    }
    @Test func spaceClosesAnOpenPeekEvenMidSearch() {
        #expect(decide(.space, queryEmpty: false, peek: true) == .togglePeek)
    }
    @Test func commandYPeeksWhateverTheSearchHolds() {
        #expect(decide("y", [.command], queryEmpty: true) == .togglePeek)
        #expect(decide("y", [.command], queryEmpty: false) == .togglePeek)
        #expect(decide("Y", [.command], queryEmpty: false) == .togglePeek)
    }
    @Test func commandYClosesAnOpenPeekAndPassesThroughWithNothingSelected() {
        #expect(decide("y", [.command], hasSelection: false, peek: true) == .togglePeek)
        #expect(decide("y", [.command], hasSelection: false) == .passThrough)
    }
}

struct PanelKeyboardUndoTests {
    @Test func commandZUndoesWhenSomethingToUndo() {
        #expect(decide("z", [.command], canUndo: true) == .undoDelete)
        #expect(decide("Z", [.command], canUndo: true) == .undoDelete) // caps-lock variant
    }
    @Test func commandZWhileTypingSearchDoesTextUndoNotCardUndo() {
        // Non-empty query ⇒ the user is editing search text; ⌘Z must reach the field's native text
        // undo, never resurrect a card — even when a deleted card is available.
        #expect(decide("z", [.command], queryEmpty: false, canUndo: true) == .passThrough)
    }
    @Test func commandZUndoesDuringASearchWhileTheToastOffersIt() {
        // Right after a delete the toast says "Undo ⌘Z": it holds with search text too.
        #expect(decide("z", [.command], queryEmpty: false, canUndo: true, offersUndo: true) == .undoDelete)
        #expect(decide("z", [.command], queryEmpty: false, canUndo: false, offersUndo: true) == .passThrough)
    }
    @Test func commandZPassesThroughWhenNothingToUndo() {
        // No card-deletes to undo → ⌘Z falls through to the search field's own text undo.
        #expect(decide("z", [.command], canUndo: false) == .passThrough)
    }
    @Test func shiftCommandZIsNotUndo() {
        // ⇧⌘Z (redo) is intentionally unsupported — it must never be read as undo.
        #expect(decide("z", [.command, .shift], canUndo: true) == .passThrough)
    }
    @Test func plainZTypesIntoTheQuery() {
        #expect(decide("z", canUndo: true) == .passThrough)
    }
}

struct PanelKeyboardPrintableTests {
    @Test func lettersFallThroughToTheSearchField() {
        #expect(decide("a") == .passThrough)
        #expect(decide("N", [.shift]) == .passThrough)
    }
}

/// ⌘P, ⌘C and ⌘R act on the selected card, as its context menu says.
struct PanelKeyboardCardShortcutTests {
    @Test func commandPTogglesThePin() {
        #expect(decide("p", [.command]) == .togglePin)
        #expect(decide("P", [.command]) == .togglePin)
    }
    @Test func commandCCopiesTheCard() {
        #expect(decide("c", [.command]) == .copySelectedCard)
        #expect(decide("c", [.command], queryEmpty: false) == .copySelectedCard)
    }
    @Test func commandCLeavesSelectedSearchTextToTheField() {
        #expect(decide("c", [.command], queryEmpty: false, searchSelection: true) == .passThrough)
    }
    @Test func commandRRenamesTheCard() {
        #expect(decide("r", [.command]) == .renameSelectedCard)
    }
    @Test func withNothingSelectedTheyPassThrough() {
        for key: KeyEquivalent in ["p", "c", "r"] {
            #expect(decide(key, [.command], hasSelection: false) == .passThrough)
        }
    }
    @Test func withAnotherModifierTheyPassThrough() {
        #expect(decide("p", [.command, .shift]) == .passThrough)
        #expect(decide("c", [.command, .option]) == .passThrough)
    }
    @Test func plainLettersStillType() {
        #expect(decide("p") == .passThrough)
        #expect(decide("c") == .passThrough)
        #expect(decide("r") == .passThrough)
    }
}

/// ⌫ in an empty search takes the type token out; with text it edits the text.
struct PanelKeyboardBackspaceTokenTests {
    @Test func backspaceClearsTheTokenInAnEmptySearch() {
        #expect(decide(.delete, kind: true) == .clearKind)
    }
    @Test func backspaceEditsTheTextWhenThereIsSome() {
        #expect(decide(.delete, queryEmpty: false, kind: true) == .passThrough)
    }
    @Test func backspaceWithNoTokenPassesThrough() {
        #expect(decide(.delete, pinboard: true) == .passThrough)
    }
    @Test func commandBackspaceStillDeletesTheCard() {
        #expect(decide(.delete, [.command], kind: true) == .deleteSelectedCard)
    }
}
