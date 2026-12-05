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

    // One display order everywhere: in a pinboard too, its pinned clips come first, the rest by time.
    @Test func aPinboardListsItsPinnedClipsFirst() {
        let (store, _) = makeTempStore()
        store.add(text: "oldest", sourceApp: "X")
        store.add(text: "middle", sourceApp: "X")
        store.add(text: "newest", sourceApp: "X")
        let board = makePinboards(1, in: store)[0]
        for clip in store.items { store.move(clip, to: board) }
        store.togglePin(store.items.first { $0.text == "oldest" }!)

        let inBoard = ClipSearch.filter(store.items, query: "", filter: ClipFilter(pinboardID: board.id))
        #expect(inBoard.map(\.text) == ["oldest", "newest", "middle"])
    }
}

/// Which clips a filter keeps, the one rule the search and the empty panel's reason share.
@MainActor
struct ClipFilterTests {
    @Test func eachLayerKeepsItsOwnClips() throws {
        let (store, _) = makeTempStore()
        store.add(text: "plain words", sourceApp: "X")
        store.add(text: "https://example.com", sourceApp: "X")
        let board = makePinboards(1, in: store)[0]
        let link = try #require(store.items.first { $0.kind == .link })
        store.move(link, to: board)
        let text = try #require(store.items.first { $0.kind == .text })
        let moved = try #require(store.items.first { $0.id == link.id })

        // Nothing set keeps everything.
        #expect(ClipFilter().keeps(text) && ClipFilter().keeps(moved))
        // The pinboard alone, the type alone, and both.
        let inBoard = ClipFilter(pinboardID: board.id)
        #expect(inBoard.keepsPinboard(of: moved) && !inBoard.keepsPinboard(of: text))
        #expect(inBoard.keepsKind(of: text))
        let links = ClipFilter(kind: .link)
        #expect(links.keepsKind(of: moved) && !links.keepsKind(of: text))
        #expect(links.keepsPinboard(of: text))
        let both = ClipFilter(kind: .text, pinboardID: board.id)
        #expect(!both.keeps(moved) && !both.keeps(text))
    }

    // The search shows exactly what the filter keeps, before the text narrows it.
    @Test func theSearchWithoutTextIsTheFilter() {
        let (store, _) = makeTempStore()
        store.add(text: "plain words", sourceApp: "X")
        store.add(text: "https://example.com", sourceApp: "X")
        store.add(text: "func f() {}", sourceApp: "X")
        let filter = ClipFilter(kind: .code)
        #expect(ClipSearch.filter(store.items, query: "", filter: filter).map(\.id) == store.items.filter(filter.keeps).map(\.id))
    }
}
