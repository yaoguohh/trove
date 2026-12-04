import Foundation
import Combine
import Testing
@testable import Trove

@MainActor
struct ContentSearchCapTests {
    @Test func matchesScansOnlyCappedPrefix() {
        let (store, _) = makeTempStore()
        // "FINDME" sits at the very start; "TAILONLY" sits well past the 20k search-scan cap.
        let filler = String(repeating: "x", count: 20_000 + 200)
        store.add(text: "FINDME" + filler + "TAILONLY", sourceApp: "X")

        let filter = ClipFilter()
        #expect(!ClipSearch.filter(store.items, query: "FINDME", filter: filter).isEmpty)  // in the scanned prefix → found
        #expect(ClipSearch.filter(store.items, query: "TAILONLY", filter: filter).isEmpty) // past the cap → not surfaced
    }
}

/// The search runs inside whatever the filters leave: in a pinboard it finds only that pinboard's
/// clips, and a type token narrows it further.
@MainActor
struct ClipSearchScopeTests {
    @Test func aQueryInAPinboardFindsOnlyItsClips() throws {
        let (store, _) = makeTempStore()
        store.add(text: "report draft", sourceApp: "X")
        store.add(text: "report final", sourceApp: "X")
        store.add(text: "https://example.com/report", sourceApp: "X")
        let board = makePinboards(1, in: store)[0]
        store.move(store.items.first { $0.text == "report final" }!, to: board)
        store.move(store.items.first { $0.text.hasPrefix("https") }!, to: board)

        let inBoard = ClipSearch.filter(store.items, query: "report", filter: ClipFilter(pinboardID: board.id))
        #expect(Set(inBoard.map(\.text)) == ["report final", "https://example.com/report"])

        let links = ClipSearch.filter(store.items, query: "report", filter: ClipFilter(kind: .link, pinboardID: board.id))
        #expect(links.map(\.text) == ["https://example.com/report"])
    }
}
