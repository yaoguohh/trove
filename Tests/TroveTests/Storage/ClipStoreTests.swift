import Foundation
import Combine
import Testing
@testable import Trove

@MainActor
struct ClipStoreDedupTests {
    @Test func dedupesIgnoringSurroundingWhitespace() {
        let (store, _) = makeTempStore()
        store.add(text: "foo", sourceApp: "X")
        store.add(text: "  foo  ", sourceApp: "X")
        store.add(text: "foo\n", sourceApp: "X")
        #expect(store.items.count == 1)
    }

    @Test func keepsDistinctTexts() {
        let (store, _) = makeTempStore()
        store.add(text: "foo", sourceApp: "X")
        store.add(text: "bar", sourceApp: "X")
        #expect(store.items.count == 2)
    }
}

@MainActor
struct ClipStoreMutationTests {
    @Test func deleteRemovesItem() {
        let (store, _) = makeTempStore()
        store.add(text: "a", sourceApp: "X")
        let item = store.items[0]

        store.delete(item)
        #expect(store.items.isEmpty)
    }

    // Clear History leaves what is kept: pinned clips and clips in a pinboard.
    @Test func clearHistoryKeepsPinnedAndPinboardClips() {
        let (store, _) = makeTempStore()
        store.add(text: "pinned", sourceApp: "X")
        store.add(text: "filed", sourceApp: "X")
        store.add(text: "drop", sourceApp: "X")
        store.togglePin(store.items.first { $0.text == "pinned" }!)
        store.move(store.items.first { $0.text == "filed" }!, to: makePinboards(1, in: store)[0])

        store.clearHistory()
        #expect(Set(store.items.map(\.text)) == ["pinned", "filed"])
    }
}

/// Pinning and pinboards are independent (docs/adr/history-and-pinboards.md): the pin only puts
/// a clip first, a pinboard only groups it, and either keeps it in the history.
@MainActor
struct ClipStorePinAndPinboardTests {
    @Test func puttingAClipInAPinboardDoesNotPinIt() {
        let (store, _) = makeTempStore()
        store.add(text: "older", sourceApp: "X")
        store.add(text: "newer", sourceApp: "X")
        store.move(store.items.first { $0.text == "older" }!, to: makePinboards(1, in: store)[0])

        let older = store.items.first { $0.text == "older" }
        #expect(older?.isPinned == false)
        #expect(older?.isKept == true)
        // Not pinned, so it keeps its place by time.
        #expect(store.items.map(\.text) == ["newer", "older"])
    }

    @Test func unpinningLeavesTheClipInItsPinboard() {
        let (store, _) = makeTempStore()
        store.add(text: "a", sourceApp: "X")
        let board = makePinboards(1, in: store)[0]
        store.togglePin(store.items[0])
        store.move(store.items[0], to: board)

        store.togglePin(store.items[0])
        #expect(store.items[0].isPinned == false)
        #expect(store.items[0].pinboardID == board.id)
    }

    @Test func takingAClipOutOfItsPinboardKeepsItsPin() {
        let (store, _) = makeTempStore()
        store.add(text: "a", sourceApp: "X")
        store.togglePin(store.items[0])
        store.move(store.items[0], to: makePinboards(1, in: store)[0])

        store.move(store.items[0], to: nil)
        #expect(store.items[0].pinboardID == nil)
        #expect(store.items[0].isPinned)
    }

    // Kept clips never age out and don't count toward the cap: the plain history keeps the full cap,
    // and the oldest of it goes (docs/adr/history-and-pinboards.md).
    @Test func onlyClipsThatArentKeptAgeOut() {
        let store = ClipStore(files: ClipFiles(root: makeTempDirectory()), maxItems: 4)
        store.add(text: "pinned", sourceApp: "X")
        store.add(text: "filed", sourceApp: "X")
        store.togglePin(store.items.first { $0.text == "pinned" }!)
        store.move(store.items.first { $0.text == "filed" }!, to: makePinboards(1, in: store)[0])

        for index in 0..<10 { store.add(text: "filler \(index)", sourceApp: "X") }
        #expect(store.items.map(\.text) == ["pinned", "filler 9", "filler 8", "filler 7", "filler 6", "filed"])
    }

    // However many are kept, the plain history still keeps the cap's worth.
    @Test func keptClipsLeaveThePlainHistoryItsCap() {
        let store = ClipStore(files: ClipFiles(root: makeTempDirectory()), maxItems: 3)
        let board = makePinboards(1, in: store)[0]
        for index in 0..<5 {
            store.add(text: "filed \(index)", sourceApp: "X")
            store.move(store.items.first { $0.text == "filed \(index)" }!, to: board)
        }
        for index in 0..<10 { store.add(text: "filler \(index)", sourceApp: "X") }
        #expect(store.items.filter(\.isKept).count == 5)
        #expect(store.items.filter { !$0.isKept }.map(\.text) == ["filler 9", "filler 8", "filler 7"])
    }
}

@MainActor
struct ClipStoreUndoDeleteTests {
    @Test func deleteThenUndoRestoresItem() {
        let (store, _) = makeTempStore()
        store.add(text: "alpha", sourceApp: "X")
        let item = store.items[0]
        store.delete(item)
        #expect(store.items.contains { $0.id == item.id } == false)

        let restored = store.undoDelete()
        #expect(restored?.id == item.id)
        #expect(store.items.contains { $0.id == item.id })
    }

    @Test func undoRestoresOriginalTimeOrderNotTop() {
        let (store, _) = makeTempStore()
        store.add(text: "first", sourceApp: "X")
        store.add(text: "second", sourceApp: "X")
        store.add(text: "third", sourceApp: "X") // newest-first: third, second, first
        let middle = store.items[1]              // "second"
        store.delete(middle)
        _ = store.undoDelete()
        // It re-enters by its own createdAt (the middle), not at the top.
        #expect(store.items.map(\.text) == ["third", "second", "first"])
    }

    @Test func multiLevelUndoPopsNewestDeleteFirst() {
        let (store, _) = makeTempStore()
        store.add(text: "a", sourceApp: "X")
        store.add(text: "b", sourceApp: "X")
        let a = store.items.first { $0.text == "a" }!
        let b = store.items.first { $0.text == "b" }!
        store.delete(a)
        store.delete(b) // undo stack (oldest→newest): [a, b]
        #expect(store.undoDelete()?.id == b.id)
        #expect(store.undoDelete()?.id == a.id)
        #expect(store.undoDelete() == nil)
    }

    @Test func canUndoDeleteReflectsStack() {
        let (store, _) = makeTempStore()
        #expect(store.canUndoDelete == false)
        store.add(text: "x", sourceApp: "X")
        store.delete(store.items[0])
        #expect(store.canUndoDelete)
        _ = store.undoDelete()
        #expect(store.canUndoDelete == false)
    }

    @Test func undoOnEmptyStackReturnsNil() {
        let (store, _) = makeTempStore()
        #expect(store.undoDelete() == nil)
    }

    @Test func undoPreservesPinnedState() {
        let (store, _) = makeTempStore()
        store.add(text: "p", sourceApp: "X")
        store.togglePin(store.items[0])
        let pinned = store.items.first { $0.text == "p" }!
        #expect(pinned.isPinned)
        store.delete(pinned)
        let restored = store.undoDelete()
        #expect(restored?.isPinned == true)
        #expect(store.items.first { $0.id == pinned.id }?.isPinned == true)
    }

    @Test func undoStackIsBoundedToMaxDepth() {
        let (store, _) = makeTempStore()
        for i in 0..<30 { store.add(text: "n\(i)", sourceApp: "X") }
        for item in store.items { store.delete(item) } // 30 deletes; stack caps at 25
        var undone = 0
        while store.undoDelete() != nil { undone += 1 }
        #expect(undone == 25)
    }

    @Test func undoDoesNotDuplicateAReCopiedClip() {
        let (store, _) = makeTempStore()
        store.add(text: "hello", sourceApp: "X")
        let x = store.items[0]
        store.delete(x)
        store.add(text: "hello", sourceApp: "X") // re-copied while x sits on the undo stack
        #expect(store.items.count == 1)

        let restored = store.undoDelete()
        // No duplicate card: undo surfaces the existing live clip instead of re-inserting x.
        #expect(store.items.filter { $0.text == "hello" }.count == 1)
        #expect(restored?.text == "hello")
    }

    // A clip restored after its pinboard was deleted comes back in no pinboard (not dangling on a board
    // that no longer exists), its pin as it was: as `deletePinboard` leaves the board's live clips.
    @Test(arguments: [true, false])
    func undoKeepsThePinAsItWasWhenTheBoardWasDeleted(pinned: Bool) {
        let (store, _) = makeTempStore()
        store.add(text: "p", sourceApp: "X")
        let board = makePinboards(1, in: store)[0]
        if pinned { store.togglePin(store.items[0]) }
        store.move(store.items[0], to: board)
        let clip = store.items[0]

        store.delete(clip)
        store.deletePinboard(board) // board gone while the clip is on the undo stack
        let restored = store.undoDelete()
        #expect(restored?.pinboardID == nil)
        #expect(restored?.isPinned == pinned)
    }
}

@MainActor
struct ClipStoreDeletePinboardTests {
    @Test func itsClipsLeaveItEachKeepingItsPin() {
        let (store, _) = makeTempStore()
        store.add(text: "pinned", sourceApp: "X")
        store.add(text: "filed", sourceApp: "X")
        let board = makePinboards(1, in: store)[0]
        store.togglePin(store.items.first { $0.text == "pinned" }!)
        for clip in store.items { store.move(clip, to: board) }

        store.deletePinboard(board)
        #expect(!store.pinboards.contains { $0.id == board.id })
        #expect(store.items.allSatisfy { $0.pinboardID == nil })
        #expect(store.items.first { $0.text == "pinned" }?.isPinned == true)
        #expect(store.items.first { $0.text == "filed" }?.isPinned == false)
    }

    @Test func otherPinboardsKeepTheirClips() {
        let (store, _) = makeTempStore()
        store.add(text: "a", sourceApp: "X")
        store.add(text: "b", sourceApp: "X")
        let boards = makePinboards(2, in: store)
        let deleted = boards[0]
        let other = boards[1]
        store.move(store.items.first { $0.text == "a" }!, to: deleted)
        store.move(store.items.first { $0.text == "b" }!, to: other)

        store.deletePinboard(deleted)
        #expect(store.items.first { $0.text == "b" }?.pinboardID == other.id)
    }

    // Out of the pinboard, an unpinned clip is history like any other and ages out in time; a pinned one
    // still never does.
    @Test func afterwardsOnlyItsPinnedClipsAreKept() {
        let store = ClipStore(files: ClipFiles(root: makeTempDirectory()), maxItems: 3)
        store.add(text: "pinned", sourceApp: "X")
        store.add(text: "filed", sourceApp: "X")
        let board = makePinboards(1, in: store)[0]
        store.togglePin(store.items.first { $0.text == "pinned" }!)
        for clip in store.items { store.move(clip, to: board) }
        store.deletePinboard(board)

        for index in 0..<10 { store.add(text: "filler \(index)", sourceApp: "X") }
        #expect(store.items.contains { $0.text == "pinned" })
        #expect(!store.items.contains { $0.text == "filed" })
    }

    @Test func pinnedBlockStillLeads() {
        let (store, _) = makeTempStore()
        store.add(text: "oldest", sourceApp: "X")
        store.add(text: "middle", sourceApp: "X")
        store.add(text: "newest", sourceApp: "X")
        let board = makePinboards(1, in: store)[0]
        let oldest = store.items.first { $0.text == "oldest" }!
        store.togglePin(oldest)
        store.move(oldest, to: board)

        store.deletePinboard(board)
        // Still pinned, so still first: `ClipSearch` relies on pinned-then-newest order.
        #expect(store.items.map(\.text) == ["oldest", "newest", "middle"])
    }

    @Test func clipsInListsOnlyThatPinboard() {
        let (store, _) = makeTempStore()
        store.add(text: "a", sourceApp: "X")
        store.add(text: "b", sourceApp: "X")
        store.add(text: "c", sourceApp: "X")
        let boards = makePinboards(2, in: store)
        let board = boards[0]
        store.move(store.items.first { $0.text == "a" }!, to: board)
        store.move(store.items.first { $0.text == "b" }!, to: board)
        store.togglePin(store.items.first { $0.text == "c" }!) // pinned, but in no pinboard

        #expect(Set(store.clips(in: board).map(\.text)) == ["a", "b"])
        #expect(store.clips(in: boards[1]).isEmpty)
    }
}

@MainActor
struct ClipStorePinboardReorderTests {
    @Test func movesToEnd() {
        let (store, _) = makeTempStore()
        let ids = makePinboards(3, in: store).map(\.id)
        store.movePinboard(ids[0], toIndex: 2)
        #expect(store.pinboards.map(\.id) == [ids[1], ids[2], ids[0]])
    }

    @Test func movesToStart() {
        let (store, _) = makeTempStore()
        let ids = makePinboards(3, in: store).map(\.id)
        store.movePinboard(ids[2], toIndex: 0)
        #expect(store.pinboards.map(\.id) == [ids[2], ids[0], ids[1]])
    }

    @Test func movingToSameIndexKeepsOrder() {
        let (store, _) = makeTempStore()
        let before = makePinboards(3, in: store).map(\.id)
        store.movePinboard(before[1], toIndex: 1)
        #expect(store.pinboards.map(\.id) == before)
    }

    @Test func clampsOutOfRangeIndex() {
        let (store, _) = makeTempStore()
        let ids = makePinboards(3, in: store).map(\.id)
        store.movePinboard(ids[0], toIndex: 99)
        #expect(store.pinboards.map(\.id) == [ids[1], ids[2], ids[0]])
    }
}

@MainActor
struct ClipStorePinboardEditTests {
    @Test func renameTrimsAndPersists() throws {
        let (store, url) = makeTempStore()
        let board = makePinboards(1, in: store)[0]
        store.renamePinboard(board, to: "  Work  ")
        #expect(store.pinboards[0].name == "Work")
        store.flush()
        let reloaded = ClipStore(files: ClipFiles(root: url.deletingLastPathComponent()))
        #expect(reloaded.pinboards.map(\.name) == ["Work"])
    }

    // A pinboard always has a name.
    @Test func aBlankNameChangesNothing() {
        let (store, _) = makeTempStore()
        let board = makePinboards(1, in: store)[0]
        store.renamePinboard(board, to: "   ")
        #expect(store.pinboards[0].name == board.name)
        #expect(store.createPinboard(named: " ", colorName: "red") == nil)
        #expect(store.pinboards.count == 1)
    }

    @Test func recolorKeepsEverythingElse() {
        let (store, _) = makeTempStore()
        store.add(text: "a", sourceApp: "X")
        let board = makePinboards(1, in: store)[0]
        store.move(store.items[0], to: board)
        store.recolorPinboard(board, to: "teal")
        #expect(store.pinboards == [Pinboard(id: board.id, name: board.name, colorName: "teal")])
        #expect(store.clips(in: store.pinboards[0]).count == 1)
    }
}

/// The default pinboard: one, Favorites in yellow, on a fresh install only, decided once per install.
@MainActor
struct ClipStoreDefaultPinboardTests {
    private func freshSettings() -> AppSettings {
        let suite = "TroveTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return AppSettings(defaults: defaults)
    }

    @Test func aFreshInstallGetsFavoritesInYellow() {
        let (store, _) = makeTempStore()
        let settings = freshSettings()
        store.seedDefaultPinboard(settings)
        #expect(store.pinboards.map(\.colorName) == ["yellow"])
        #expect(store.pinboards.map(\.name) == [String(localized: "Favorites", bundle: .module)])
        #expect(settings.defaultPinboardSeeded)
    }

    // Deleting it is for good: the next launch doesn't bring it back.
    @Test func itIsMadeOnlyOnce() {
        let (store, url) = makeTempStore()
        let settings = freshSettings()
        store.seedDefaultPinboard(settings)
        store.deletePinboard(store.pinboards[0])
        store.flush()

        let relaunched = ClipStore(files: ClipFiles(root: url.deletingLastPathComponent()))
        relaunched.seedDefaultPinboard(settings)
        #expect(relaunched.pinboards.isEmpty)
    }

    // An install from before the flag existed: it keeps what it has, and only the flag is added.
    @Test func anInstallWithHistoryGetsNoneButIsMarked() {
        let (store, _) = makeTempStore()
        store.add(text: "copied earlier", sourceApp: "X")
        let settings = freshSettings()
        store.seedDefaultPinboard(settings)
        #expect(store.pinboards.isEmpty)
        #expect(settings.defaultPinboardSeeded)
    }

    @Test func anInstallWithPinboardsGetsNoneButIsMarked() {
        let (store, _) = makeTempStore()
        let existing = makePinboards(2, in: store)
        let settings = freshSettings()
        store.seedDefaultPinboard(settings)
        #expect(store.pinboards == existing)
        #expect(settings.defaultPinboardSeeded)
    }
}

@MainActor
struct ClipStoreLoadTests {
    @Test func corruptFileIsBackedUpNotSilentlyWiped() throws {
        let dir = makeTempDirectory()
        let url = dir.appendingPathComponent("history.json")
        let corruptBytes = Data("this is not valid json".utf8)
        try corruptBytes.write(to: url)

        _ = ClipStore(files: ClipFiles(root: url.deletingLastPathComponent()))

        let siblings = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        let backups = siblings.filter { $0.contains("corrupt") }
        #expect(!backups.isEmpty)
        // The original corrupt bytes must survive somewhere (not destroyed).
        let backupURL = dir.appendingPathComponent(backups[0])
        #expect((try? Data(contentsOf: backupURL)) == corruptBytes)
    }

    @Test func missingFileLoadsEmpty() {
        let (store, _) = makeTempStore()
        #expect(store.items.isEmpty)
        // The store adds no pinboard by itself; the app seeds one on a fresh install.
        #expect(store.pinboards.isEmpty)
    }
}

// Each test store owns a temporary root, so big clips really spill to `texts/` there.
@MainActor
struct ClipStoreSidecarTests {
    @Test func subThresholdStoresVerbatimNoSidecar() {
        let (store, _) = makeTempStore()
        store.add(text: "small clip", sourceApp: "X")
        let item = store.items[0]
        #expect(item.textFileName == nil)
        #expect(item.contentHash == Clip.textIdentity("small clip"))
        #expect(store.files.fullText(of: item) == "small clip")
        #expect(item.isTruncated == false)
        #expect(item.characterCount == 10)
    }

    @Test func aboveCeilingTruncatesAndFlags() {
        let (store, _) = makeTempStore()
        let original = Clip.ultimateSidecarCeiling + 100
        store.add(text: String(repeating: "a", count: original), sourceApp: "X")
        let item = store.items[0]
        #expect(store.files.fullText(of: item).count == Clip.ultimateSidecarCeiling)
        #expect(item.isTruncated == true)
        #expect(item.originalCharacterCount == original)
        #expect(item.characterCount == original) // footer shows the TRUE source length
    }

    @Test func dedupBigClipByContent() {
        let (store, _) = makeTempStore()
        let big = String(repeating: "z", count: Clip.sidecarThreshold + 500)
        store.add(text: big, sourceApp: "X")
        store.add(text: big, sourceApp: "Y")
        #expect(store.items.count == 1)
        #expect(store.items[0].contentHash == Clip.textIdentity(big))
    }

    @Test func bigClipDedupsAcrossSurroundingWhitespace() {
        // The P1 fix: dedup key is the hash of the NORMALIZED form, so a re-copy that differs only by
        // surrounding whitespace (a toggled trailing newline) dedups instead of writing a 2nd entry.
        let (store, _) = makeTempStore()
        let big = String(repeating: "q", count: Clip.sidecarThreshold + 500)
        store.add(text: big, sourceApp: "X")
        store.add(text: "  " + big + "\n", sourceApp: "Y")
        #expect(store.items.count == 1)
    }

    @Test func dedupKeepsDistinctBigClips() {
        let (store, _) = makeTempStore()
        let base = String(repeating: "z", count: Clip.sidecarThreshold + 500)
        store.add(text: base + "ONE", sourceApp: "X")
        store.add(text: base + "TWO", sourceApp: "X")
        #expect(store.items.count == 2)
    }

    @Test func dedupBoundaryCrossingThreshold() {
        let (store, _) = makeTempStore()
        store.add(text: "short", sourceApp: "X")
        store.add(text: String(repeating: "z", count: Clip.sidecarThreshold + 500), sourceApp: "X")
        // A small and a big clip have different identities and never false-match.
        #expect(store.items.count == 2)
    }

    @Test func smallClipWhitespaceDedupStillPasses() {
        let (store, _) = makeTempStore()
        store.add(text: "foo", sourceApp: "X")
        store.add(text: "  foo  ", sourceApp: "X")
        #expect(store.items.count == 1)
    }
}

@MainActor
struct ClipStoreFileLifecycleTests {
    @Test func launchSweepRemovesOrphanedFiles() throws {
        let (store, url) = makeTempStore()
        store.add(text: String(repeating: "k", count: Clip.sidecarThreshold + 1), sourceApp: "X")
        store.flush()
        let kept = try #require(store.files.textURL(for: store.items[0]))
        let orphan = store.files.textDirectory.appendingPathComponent("orphan.txt")
        try Data("x".utf8).write(to: orphan)

        let reloaded = ClipStore(files: ClipFiles(root: url.deletingLastPathComponent()))

        #expect(FileManager.default.fileExists(atPath: kept.path))
        #expect(!FileManager.default.fileExists(atPath: orphan.path))
        #expect(reloaded.items.count == 1)
    }

    @Test func deleteKeepsFilesUntilUndoIsNoLongerPossible() throws {
        let (store, _) = makeTempStore()
        store.addImage(data: Data("first png".utf8), sourceApp: "X")
        let first = store.items[0]
        let image = try #require(store.files.imageURL(for: first))
        store.delete(first)
        #expect(FileManager.default.fileExists(atPath: image.path))   // undo can still restore it

        // Push the deleted clip past the undo depth.
        for index in 0..<30 {
            store.add(text: "filler \(index)", sourceApp: "X")
            store.delete(store.items[0])
        }
        #expect(!FileManager.default.fileExists(atPath: image.path))
    }

    @Test func clearHistoryRemovesTheirFiles() throws {
        let (store, _) = makeTempStore()
        store.addImage(data: Data("png".utf8), sourceApp: "X")
        let image = try #require(store.files.imageURL(for: store.items[0]))
        store.clearHistory()
        #expect(!FileManager.default.fileExists(atPath: image.path))
    }

    @Test func unreadableHistoryIsNeverOverwritten() throws {
        let dir = makeTempDirectory()
        // A directory where the file should be: it "exists" but can't be read as data.
        let historyPath = dir.appendingPathComponent("history.json", isDirectory: true)
        try FileManager.default.createDirectory(at: historyPath, withIntermediateDirectories: true)

        let store = ClipStore(files: ClipFiles(root: dir))
        store.add(text: "new", sourceApp: "X")
        store.flush()

        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: historyPath.path, isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)
    }
}

@MainActor
struct ClipStoreOrderInvariantTests {
    @Test func addPublishesItemsExactlyOnce() {
        let (store, _) = makeTempStore()
        var emissions = 0
        let subscription = store.$items.sink { _ in emissions += 1 }
        defer { subscription.cancel() }
        #expect(emissions == 1)   // the current value on subscribe

        store.add(text: "one publish, not three", sourceApp: "X")
        #expect(emissions == 2)

        store.addPreparedImage(
            id: UUID(),
            files: ImageFiles.StoredFiles(imageFileName: "x.png", thumbnailFileName: nil),
            contentHash: "x",
            sourceApp: "X", sourceBundleIdentifier: nil, sourceAppPath: nil, createdAt: Date()
        )
        #expect(emissions == 3)
    }

    @Test func preparedImageSortsByCaptureTime() {
        let (store, _) = makeTempStore()
        let captured = Date()
        store.add(text: "copied after the screenshot", sourceApp: "X")
        // The image finished encoding after the text arrived, but was captured before it.
        store.addPreparedImage(
            id: UUID(),
            files: ImageFiles.StoredFiles(imageFileName: "shot.png", thumbnailFileName: "shot.thumb.png"),
            contentHash: "shot",
            sourceApp: "X", sourceBundleIdentifier: nil, sourceAppPath: nil, createdAt: captured
        )
        #expect(store.items.map(\.kind) == [.text, .image])
        #expect(store.items[1].thumbnailFileName == "shot.thumb.png")
    }

    @Test func thumbnailFileNameRoundTripsThroughHistoryJSON() throws {
        let (store, url) = makeTempStore()
        store.addPreparedImage(
            id: UUID(),
            files: ImageFiles.StoredFiles(imageFileName: "a.png", thumbnailFileName: "a.thumb.png"),
            contentHash: "a",
            sourceApp: "X", sourceBundleIdentifier: nil, sourceAppPath: nil, createdAt: Date()
        )
        store.flush()
        let reloaded = ClipStore(files: ClipFiles(root: url.deletingLastPathComponent()))
        #expect(reloaded.items.first?.thumbnailFileName == "a.thumb.png")
    }
}

@MainActor
struct ClipStoreContentIdentityTests {
    private func addImage(_ store: ClipStore, bytes: String) {
        store.addImage(data: Data(bytes.utf8), sourceApp: "X")
    }

    @Test func undoRestoresTheDeletedImageNotAnother() throws {
        let (store, _) = makeTempStore()
        addImage(store, bytes: "png A")
        addImage(store, bytes: "png B")
        let imageA = try #require(store.items.first { $0.contentHash == Clip.hash(Data("png A".utf8)) })

        store.delete(imageA)
        let restored = store.undoDelete()

        #expect(restored?.id == imageA.id)
        #expect(store.items.count == 2)
        #expect(store.items.contains { $0.id == imageA.id })
    }

    @Test func textReadingImageCoexistsWithAnImage() {
        let (store, _) = makeTempStore()
        addImage(store, bytes: "png")
        store.add(text: "Image", sourceApp: "X")

        #expect(store.items.count == 2)
        #expect(store.items.map(\.kind) == [.text, .image])
    }

    @Test func recopyingTheSameImageMovesItsCardUp() {
        let (store, _) = makeTempStore()
        addImage(store, bytes: "same png")
        store.add(text: "later text", sourceApp: "X")
        addImage(store, bytes: "same png")

        #expect(store.items.count == 2)
        #expect(store.items.first?.kind == .image)
    }

    @Test func imageClipsStoreNoPlaceholderText() {
        let (store, _) = makeTempStore()
        addImage(store, bytes: "png")
        #expect(store.items[0].text.isEmpty)
        #expect(store.items[0].title == nil)
        #expect(store.items[0].displayTitle == ClipKind.image.title)
    }

    @Test func versionOneDocumentMigrates() throws {
        let dir = makeTempDirectory()
        let url = dir.appendingPathComponent("history.json")
        let legacy = """
        {"items":[\
        {"id":"\(UUID().uuidString)","text":"Image","title":"Image","sourceApp":"X","createdAt":700000002,"isPinned":false,"kind":"image","imageFileName":"a.png","characterCount":0,"isTruncated":false,"originalCharacterCount":0},\
        {"id":"\(UUID().uuidString)","text":" hi ","sourceApp":"X","createdAt":700000001,"isPinned":false,"kind":"text","characterCount":4,"isTruncated":false,"originalCharacterCount":4},\
        {"id":"\(UUID().uuidString)","text":"big prefix","sourceApp":"X","createdAt":700000000,"isPinned":false,"kind":"text","characterCount":30000,"textFileName":"b.txt","fullTextHash":"legacyhash","isTruncated":false,"originalCharacterCount":30000}\
        ],"pinboards":[]}
        """
        try Data(legacy.utf8).write(to: url)

        let store = ClipStore(files: ClipFiles(root: url.deletingLastPathComponent()))
        let image = try #require(store.items.first { $0.kind == .image })
        #expect(image.text.isEmpty)
        #expect(image.title == nil)
        #expect(image.contentHash == nil)
        #expect(store.items[1].contentHash == Clip.textIdentity("hi"))
        #expect(store.items[2].contentHash == "legacyhash")

        store.flush()
        let written = try String(contentsOf: url, encoding: .utf8)
        #expect(written.contains("\"version\" : \(StoreDocument.currentVersion)"))
        #expect(!written.contains("fullTextHash"))
    }
}

/// The words read in an image clip: saved with it, and there for as long as it is.
@MainActor
struct ClipStoreRecognizedTextTests {
    private func makeStoreWithImage() throws -> (ClipStore, URL, Clip) {
        let (store, url) = makeTempStore()
        store.addImage(data: Data("png".utf8), sourceApp: "X")
        return (store, url, try #require(store.items.first))
    }

    @Test func itIsSavedWithTheClip() throws {
        let (store, url, image) = try makeStoreWithImage()
        store.setRecognizedText("two\nwords", for: image.id)
        store.flush()
        let reloaded = ClipStore(files: ClipFiles(root: url.deletingLastPathComponent()))
        #expect(reloaded.items.first?.recognizedText == "two words")
        // Nothing shows it, and the clip is still an image without text.
        #expect(reloaded.items.first?.text == "")
        #expect(reloaded.items.first?.displayTitle == ClipKind.image.title)
    }

    @Test func itIsCapped() throws {
        let (store, _, image) = try makeStoreWithImage()
        store.setRecognizedText(String(repeating: "字", count: Clip.recognizedTextCap + 1), for: image.id)
        #expect(store.items.first?.recognizedText?.count == Clip.recognizedTextCap)
    }

    @Test func aClipDeletedWhileBeingReadComesBackWithIt() throws {
        let (store, _, image) = try makeStoreWithImage()
        store.delete(image)
        store.setRecognizedText("words", for: image.id)
        #expect(store.items.isEmpty)
        #expect(store.undoDelete()?.recognizedText == "words")
    }

    @Test func copyingTheImageAgainKeepsIt() throws {
        let (store, _, image) = try makeStoreWithImage()
        store.setRecognizedText("words", for: image.id)
        store.addImage(data: Data("png".utf8), sourceApp: "Y")
        #expect(store.items.map(\.recognizedText) == ["words"])
    }

    // An image saved by version 3 has never been read, which is not the same as having no words.
    @Test func versionThreeDocumentMigrates() throws {
        let url = makeTempDirectory().appendingPathComponent("history.json")
        let old = """
        {"version":3,"items":[{"id":"\(UUID().uuidString)","text":"","sourceApp":"X","createdAt":700000000,"isPinned":false,"kind":"image","imageFileName":"a.png","contentHash":"a","characterCount":0,"isTruncated":false,"originalCharacterCount":0}],"pinboards":[]}
        """
        try Data(old.utf8).write(to: url)

        let store = ClipStore(files: ClipFiles(root: url.deletingLastPathComponent()))
        let image = try #require(store.items.first)
        #expect(image.recognizedText == nil)
        #expect(image.contentHash == "a")

        store.flush()
        let written = try String(contentsOf: url, encoding: .utf8)
        #expect(written.contains("\"version\" : \(StoreDocument.currentVersion)"))
    }
}

/// Loading `history.json`: a clip that names a pinboard the document doesn't have goes back to the
/// plain history, and the cleaned document is written back. Only a temporary directory is read.
@MainActor
struct ClipStoreStrayPinboardTests {
    @Test func loadingClearsAPinboardThatIsGone() async throws {
        let dir = makeTempDirectory()
        let files = ClipFiles(root: dir)
        let board = Pinboard(name: "Work", colorName: "blue")
        let kept = Clip(text: "in a pinboard", sourceApp: "X", pinboardID: board.id)
        let stray = Clip(text: "in a deleted pinboard", sourceApp: "X", isPinned: true, pinboardID: UUID())
        HistoryPersistence.write(StoreDocument(items: [kept, stray], pinboards: [board]), to: files.historyFile)

        let store = ClipStore(files: files)
        #expect(store.items.first { $0.id == kept.id }?.pinboardID == board.id)
        let cleared = try #require(store.items.first { $0.id == stray.id })
        #expect(cleared.pinboardID == nil)
        #expect(cleared.isPinned)   // its pin is its own

        // Written back once, without waiting for another change.
        var onDisk: StoreDocument?
        for _ in 0..<40 {
            if case .document(let document) = HistoryPersistence(fileURL: files.historyFile).load(),
               document.items.first(where: { $0.id == stray.id })?.pinboardID == nil {
                onDisk = document
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(onDisk != nil)
    }
}
