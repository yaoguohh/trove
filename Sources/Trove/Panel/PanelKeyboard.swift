import SwiftUI

/// The single focus authority for the panel: exactly one of these can be focused at a time, so
/// binding every field to ONE `@FocusState<PanelFocus?>` makes focus atomic and mutually exclusive
/// (the canonical SwiftUI fix for focus cross-talk between the search field and a rename editor).
enum PanelFocus: Hashable {
    case search
    /// The editor naming `target` in place (`PanelViewModel.renaming`).
    case rename(RenameTarget)
}

/// What can be named in place in the panel, one at a time: a card's title, in its meta row, or a
/// pinboard's name, in its chip.
enum RenameTarget: Hashable {
    case clip(Clip.ID)
    case pinboard(Pinboard.ID)
}

/// What a keystroke should DO in the panel, decided purely from the key + modifiers + a snapshot of
/// panel state. The controller's window-level monitor routes navigation/action keys here regardless
/// of focus, while printable keys and ⌫ return `.passThrough` and edit the focused field natively (⌫
/// in an empty search takes the type token out instead). Keeping the decision pure makes this
/// regression-prone surface exhaustively unit-testable.
enum PanelKeyIntent: Equatable {
    /// Don't intercept — let the focused search field handle it (printable keys, ⌫ with text, ↑/↓, a space
    /// mid-search, the arrows and deletes that edit the search text).
    case passThrough

    case moveSelection(Int)    // ←/→ : move the card selection
    case pageSelection(Int)    // ⌘←/⌘→ : direction (-1/+1); executor scales by the page size
    case paste                 // Return / keypad Enter : paste the selected card
    case deleteSelectedCard    // ⌦ or ⌘⌫
    case undoDelete            // ⌘Z : restore the most recently deleted card
    case togglePin             // ⌘P : pin or unpin the selected card
    case copySelectedCard      // ⌘C : copy the selected card without pasting it
    case renameSelectedCard    // ⌘R : name the selected card in place
    case pasteNumbered(Int)    // ⌘1–⌘9 : paste the card showing that number (`CardNumbering`)
    case togglePeek       // Space over a selected card with an empty search, ⌘Y any time; Space closes an open peek
    // Esc steps back one layer at a time, in this order:
    case dismissPeek      // the peek bubble is open
    case clearQuery            // the search has text
    case clearKind             // a type token is in the search field (also ⌫ in an empty search)
    case leavePinboard         // a pinboard is selected
    case closePanel            // nothing left to clear
}

/// Where the caret is in the search text.
enum SearchCaret: Equatable {
    /// The search field doesn't have the keyboard (deleting a card can take it away).
    case none
    /// After the last character, where typing leaves it, with nothing selected.
    case atEnd
    /// Before some of the text, or part of the text is selected.
    case inside
}

/// The minimal panel state the keyboard decision depends on — a value type so tests construct it
/// directly without an NSEvent or a live panel.
struct PanelInputState: Equatable {
    var queryIsEmpty: Bool
    /// A type is chosen: its token sits in the search field.
    var hasKindFilter: Bool
    /// A pinboard is selected: the search runs inside it.
    var inPinboard: Bool
    var hasSelection: Bool
    var peekVisible: Bool
    /// Whether the store has a deleted card to restore. Card-undo fires on ⌘Z only when this is true
    /// AND either `queryIsEmpty` or `offersUndo` — so while the user is editing search text, ⌘Z passes
    /// through to the field's native text-undo instead of resurrecting a card.
    var canUndoDelete: Bool
    /// The panel's toast offers to undo the delete just made ("Undo ⌘Z"): then ⌘Z undoes it even with
    /// search text, as the toast says. The next edit to the search takes the offer back.
    var offersUndo = false
    /// Part of the search text is selected: ⌘C copies that, as in any text field, not the card.
    var searchHasSelection = false
    var searchCaret = SearchCaret.atEnd
    /// No card is left of the selected one, so ← has none to go to.
    var atFirstCard = false
}

enum PanelKeyboard {
    /// Pure mapping from a key press (SwiftUI `KeyEquivalent` + `EventModifiers`) to an intent.
    static func intent(key: KeyEquivalent, modifiers: EventModifiers, state: PanelInputState) -> PanelKeyIntent {
        let mods = modifiers.intersection([.command, .control, .option, .shift])

        // Esc takes away one layer per press, the most passing first: the peek, the search text, the type
        // token, the pinboard. Only with none of them left does it close the panel.
        if key == .escape, mods.isEmpty {
            if state.peekVisible { return .dismissPeek }
            if !state.queryIsEmpty { return .clearQuery }
            if state.hasKindFilter { return .clearKind }
            if state.inPinboard { return .leavePinboard }
            return .closePanel
        }

        if editsSearchText(key: key, mods: mods, state: state) { return .passThrough }

        // ⌫ in an empty search takes the type token out, as it would a character before the caret.
        if key == .delete, mods.isEmpty, state.queryIsEmpty, state.hasKindFilter {
            return .clearKind
        }

        // Return / numeric-keypad Enter (the keypad/Enter key arrives as the ETX character) pastes
        // the selection.
        if key == .return || key == KeyEquivalent("\u{0003}") {
            return mods.isEmpty ? .paste : .passThrough
        }

        // ⌘←/⌘→ page the selection; ⌘⌫ deletes the card; ⌘Z restores the last delete. ⇧⌘Z (redo) has
        // a non-`.command` mods set, so it never reaches here — it passes through below. The "z"/"Z"
        // pair covers a caps-lock-on keystroke (caps lock isn't tracked in `mods`). Card-undo requires
        // an EMPTY query: while the user is editing search text, ⌘Z must reach the field's native
        // text-undo, so it only resurrects a card in the browse (empty-search) state — or right after a
        // delete, while the toast offers "Undo ⌘Z". ⌘P, ⌘C and ⌘R act on the selected card, the ones its
        // context menu lists them for; ⌘C leaves selected search text to the field. ⌘Y peeks, as it
        // Quick Looks in Finder: the one way to peek while the search has text, where Space types.
        // ⌘1–⌘9 paste a numbered card without moving the selection.
        if mods == .command {
            switch key {
            case .leftArrow: return .pageSelection(-1)
            case .rightArrow: return .pageSelection(1)
            case .delete: return .deleteSelectedCard
            case "z", "Z": return state.canUndoDelete && (state.queryIsEmpty || state.offersUndo) ? .undoDelete : .passThrough
            case "p", "P": return state.hasSelection ? .togglePin : .passThrough
            case "c", "C": return state.hasSelection && !state.searchHasSelection ? .copySelectedCard : .passThrough
            case "r", "R": return state.hasSelection ? .renameSelectedCard : .passThrough
            case "y", "Y": return state.hasSelection || state.peekVisible ? .togglePeek : .passThrough
            default:
                if let number = key.character.wholeNumberValue, (1...CardNumbering.limit).contains(number) {
                    return .pasteNumbered(number)
                }
                return .passThrough
            }
        }

        // Other modifier combos (⌃/⌥/⌘ mixes) — let the field/system have them. Shift is allowed
        // through below so shifted symbols/arrows still work.
        guard mods.subtracting(.shift).isEmpty else { return .passThrough }

        switch key {
        case .leftArrow: return .moveSelection(-1)
        case .rightArrow: return .moveSelection(1)
        case .deleteForward: return .deleteSelectedCard       // ⌦ deletes a card; plain ⌫ does not
        case .space:
            // Peek the selected card while the search is empty. Once it has text, a space is part of the
            // query ("claude code"), and ⌘Y peeks instead. An open peek closes on Space either way, as
            // Quick Look does. IME composition is handled UPSTREAM (the controller bails on marked text),
            // so a Space that commits a candidate never reaches here.
            if state.peekVisible { return .togglePeek }
            return state.hasSelection && state.queryIsEmpty ? .togglePeek : .passThrough
        default:
            return .passThrough                               // printable keys, ⌫ with text, etc. edit the search
        }
    }

    /// Whether an arrow or a delete belongs to the search text rather than the cards. With the caret at the
    /// end of the text they stay with the cards, so typing, then → and Return, still picks a result; there
    /// only ← goes into the text, once it has no card to go to, and ⇧←, which selects text. With the caret
    /// inside the text they all edit it (docs/adr/panel.md).
    private static func editsSearchText(key: KeyEquivalent, mods: EventModifiers, state: PanelInputState) -> Bool {
        guard !state.queryIsEmpty, state.searchCaret != .none else { return false }
        switch key {
        case .leftArrow:
            return state.searchCaret == .inside || state.atFirstCard || mods.contains(.shift)
        case .rightArrow, .deleteForward, .delete:
            return state.searchCaret == .inside
        default:
            return false
        }
    }
}
