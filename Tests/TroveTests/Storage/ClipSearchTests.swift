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

/// The search finds an image by the words read in it.
struct ClipSearchImageTextTests {
    private func image(_ words: String?) -> Clip {
        var clip = Clip(text: "", sourceApp: "X", imageFileName: "a.png", kind: .image)
        clip.recognizedText = words.map(ClipSearch.normalized)
        return clip
    }

    private func finds(_ query: String, in words: String?) -> Bool {
        !ClipSearch.filter([image(words)], query: query, filter: ClipFilter()).isEmpty
    }

    @Test func findsAnImageByItsWords() {
        #expect(finds("图片里的文字", in: "我以为可以搜图片里的文字"))
        #expect(finds("CONNECTION", in: "Error: connection refused"))
        #expect(!finds("别的", in: "我以为可以搜图片里的文字"))
        #expect(!finds("别的", in: nil))
    }

    // Recognition breaks lines where the image does, and spaces Chinese and Latin text its own way.
    @Test func spacesAndLineBreaksDontMatter() {
        #expect(finds("专业标准设计", in: "要找专业标准设\n计，或者方案"))
        #expect(finds("订单号 2026", in: "订单号2026"))
        #expect(finds("订单号2026", in: "订单号 2026"))
        #expect(finds("connection refused", in: "connection\nrefused"))
        #expect(finds("订单号　2026", in: "订单号 2026"))   // a full-width space, as a Chinese input method types it
        #expect(finds("Error: refused", in: "Error:refused"))
    }

    // Words run together would match across the space between them.
    @Test func aWordIsNotFoundAcrossTwoOthers() {
        #expect(!finds("cat", in: "magic attack"))
        #expect(!finds("api", in: "a pinned card"))
        #expect(!finds("cat", in: "magic\nattack"))
    }

    @Test func normalizingKeepsOneSpaceBetweenWordsOnly() {
        #expect(ClipSearch.normalized(" 会议 改到\n周四  the  server\nrefused ( 3 ) 次 ") == "会议改到周四the server refused(3)次")
        #expect(ClipSearch.normalized("クリップ ボード 클립 보드") == "クリップボード클립 보드")
        #expect(ClipSearch.normalized(" \n　") == "")
    }

    // Only an image's words are matched this way: text clips are still searched as written.
    @Test func textClipsAreMatchedAsWritten() {
        let text = Clip(text: "a b", sourceApp: "X")
        #expect(ClipSearch.filter([text], query: "ab", filter: ClipFilter()).isEmpty)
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
