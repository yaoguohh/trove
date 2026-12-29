import Foundation

/// The panel's scope chips: an optional kind and an optional pinboard (nil = everything). The one place
/// that says which clips each keeps: the search and the empty panel's reason both ask it.
struct ClipFilter: Equatable {
    var kind: ClipKind?
    var pinboardID: UUID?

    /// In the selected pinboard, or any clip when none is selected.
    func keepsPinboard(of clip: Clip) -> Bool {
        pinboardID.map { clip.pinboardID == $0 } ?? true
    }

    /// Of the chosen type, or any clip when no type is chosen.
    func keepsKind(of clip: Clip) -> Bool {
        kind.map { clip.kind == $0 } ?? true
    }

    /// Both: what the panel shows before the search text narrows it.
    func keeps(_ clip: Clip) -> Bool {
        keepsPinboard(of: clip) && keepsKind(of: clip)
    }
}

/// Pure filtering of an already-sorted history for the panel's search box and scope chips. Lives
/// apart from `ClipStore` (persistence, dedup, undo) so the per-keystroke cost is one obvious
/// function, and so `PanelViewModel` can run it over the exact array the store just published.
enum ClipSearch {
    /// Max characters of a clip's text scanned per item per query. Bounds search to O(cap) so a huge
    /// clip can't make every keystroke walk a multi-MB string. A clip's stored `text` is itself
    /// bounded by the sidecar cap, but capping the scan independently means a future change to that
    /// cap can't silently re-introduce an unbounded per-keystroke scan. Documented limitation: a
    /// match that occurs ONLY past this prefix (in a clip's sidecar tail) won't surface.
    static let scanCap = 20_000

    /// `items` must already be in display order (pinned first, newest first) — `ClipStore`
    /// maintains that invariant on every mutation, so nothing is re-sorted here.
    static func filter(_ items: [Clip], query: String, filter: ClipFilter) -> [Clip] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = items.filter(filter.keeps)
        guard !trimmed.isEmpty else { return candidates }
        let words = normalized(trimmed)
        return candidates.filter {
            // `prefix(_:)` is O(scanCap); scanning only the bounded prefix keeps each keystroke cheap
            // regardless of clip size. (`localizedCaseInsensitiveContains` bridges the prefix to
            // NSString — a small, capped ≤scanCap copy per item, not the whole clip.)
            $0.text.prefix(scanCap).localizedCaseInsensitiveContains(trimmed) ||
            ($0.title?.localizedCaseInsensitiveContains(trimmed) ?? false) ||
            $0.sourceApp.localizedCaseInsensitiveContains(trimmed) ||
            $0.kind.title.localizedCaseInsensitiveContains(trimmed) ||
            ($0.recognizedText?.localizedCaseInsensitiveContains(words) ?? false)
        }
    }

    /// Recognized text as the search matches it, applied once when it is stored and to each query.
    /// Recognition breaks a sentence where the image wraps it, and adds or drops spaces around Chinese and
    /// punctuation, so only a space between two words of a script that separates them stays ("magic attack"
    /// has no "cat" in it), as a single one.
    static func normalized(_ recognized: String) -> String {
        var result = ""
        var pendingSpace = false
        for character in recognized {
            if character.isWhitespace {
                pendingSpace = true
                continue
            }
            if pendingSpace, let last = result.last, isSpacedWord(last), isSpacedWord(character) {
                result.append(" ")
            }
            pendingSpace = false
            result.append(character)
        }
        return result
    }

    /// A letter or digit of a script that puts spaces between words: not Chinese characters or kana.
    private static func isSpacedWord(_ character: Character) -> Bool {
        guard character.isLetter || character.isNumber, let scalar = character.unicodeScalars.first else { return false }
        return !scalar.properties.isIdeographic && !(0x3040...0x30FF).contains(scalar.value)
    }
}
