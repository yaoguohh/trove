import Foundation
import Testing
@testable import Trove

/// Stands in for the system's text recognition: "words of <file>", or nil for the files told to fail.
private actor FakeRecognizer {
    private(set) var read: [String] = []
    private let failing: Set<String>
    private var reading = 0
    private(set) var mostAtOnce = 0

    init(failing: Set<String> = []) {
        self.failing = failing
    }

    func recognize(_ url: URL) async -> String? {
        let name = url.lastPathComponent
        reading += 1
        mostAtOnce = max(mostAtOnce, reading)
        await Task.yield()
        reading -= 1
        read.append(name)
        return failing.contains(name) ? nil : "words of \(name)"
    }
}

@MainActor
private func addImage(_ name: String, at seconds: TimeInterval, to store: ClipStore) {
    store.addPreparedImage(
        id: UUID(), files: ImageFiles.StoredFiles(imageFileName: name, thumbnailFileName: nil), contentHash: name,
        sourceApp: "X", sourceBundleIdentifier: nil, sourceAppPath: nil, createdAt: Date(timeIntervalSince1970: seconds)
    )
}

@MainActor
private func words(of name: String, in store: ClipStore) -> String? {
    store.items.first { $0.imageFileName == name }?.recognizedText
}

/// Waits, up to 2 seconds, for `condition` to hold.
@MainActor
private func eventually(_ condition: () async -> Bool) async throws -> Bool {
    for _ in 0..<200 {
        if await condition() { return true }
        try await Task.sleep(for: .milliseconds(10))
    }
    return false
}

@MainActor
struct ImageTextIndexerTests {
    @Test func readsStoredImagesOneAtATimeLatestFirst() async throws {
        let (store, _) = makeTempStore()
        addImage("old.png", at: 1, to: store)
        addImage("new.png", at: 3, to: store)
        addImage("middle.png", at: 2, to: store)
        store.add(text: "not an image", sourceApp: "X")
        // A pinned clip comes first in the row, not in the reading.
        store.togglePin(try #require(store.items.first { $0.imageFileName == "old.png" }))
        let fake = FakeRecognizer()
        let indexer = ImageTextIndexer(store: store) { await fake.recognize($0) }

        indexer.start()

        #expect(try await eventually { store.items.allSatisfy { $0.kind != .image || $0.recognizedText != nil } })
        #expect(await fake.read == ["new.png", "middle.png", "old.png"])
        #expect(await fake.mostAtOnce == 1)
        #expect(words(of: "old.png", in: store) == "words of old.png")
        #expect(store.items.first { $0.kind == .text }?.recognizedText == nil)
    }

    @Test func readsAnImageCopiedLater() async throws {
        let (store, _) = makeTempStore()
        let fake = FakeRecognizer()
        let indexer = ImageTextIndexer(store: store) { await fake.recognize($0) }
        indexer.start()

        addImage("shot.png", at: 1, to: store)

        #expect(try await eventually { words(of: "shot.png", in: store) == "words of shot.png" })
    }

    // One that can't be read doesn't hold up the rest, and isn't tried over and over.
    @Test func anUnreadableImageIsTriedOnce() async throws {
        let (store, _) = makeTempStore()
        addImage("good.png", at: 1, to: store)
        addImage("broken.png", at: 2, to: store)
        let fake = FakeRecognizer(failing: ["broken.png"])
        let indexer = ImageTextIndexer(store: store) { await fake.recognize($0) }

        indexer.start()
        #expect(try await eventually { words(of: "good.png", in: store) != nil })
        store.add(text: "another change", sourceApp: "X")
        addImage("later.png", at: 3, to: store)
        #expect(try await eventually { words(of: "later.png", in: store) != nil })

        #expect(await fake.read == ["broken.png", "good.png", "later.png"])
        #expect(words(of: "broken.png", in: store) == nil)
    }

    @Test func anImageAlreadyReadIsNotReadAgain() {
        var read = Clip(text: "", sourceApp: "X", imageFileName: "a.png", kind: .image)
        read.recognizedText = ""
        #expect(ImageTextIndexer.next(in: [read], tried: []) == nil)

        let unread = Clip(text: "", sourceApp: "X", imageFileName: "b.png", kind: .image)
        #expect(ImageTextIndexer.next(in: [read, unread], tried: [])?.id == unread.id)
        #expect(ImageTextIndexer.next(in: [read, unread], tried: [unread.id]) == nil)
    }
}
