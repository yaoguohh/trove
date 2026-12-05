import Testing
@testable import Trove

/// What VoiceOver reads for a card: name, source app, the marks the meta row shows, then the content.
@MainActor
struct ClipCardAccessibilityTests {
    private let pinned = String(localized: "pinned", bundle: .module)

    @Test func readsNameSourceAndContent() {
        let item = Clip(text: "hello world", sourceApp: "Finder")
        #expect(ClipCard.accessibilityDescription(of: item, source: "Finder", pinboard: nil) == "\(item.name), Finder: hello world")
    }

    @Test func readsThePinAndThePinboardBeforeTheContent() {
        let board = Pinboard(name: "Work", colorName: "blue")
        let item = Clip(text: "hello world", sourceApp: "Finder", isPinned: true, pinboardID: board.id)
        let inBoard = String(localized: "in “\(board.name)”", bundle: .module)
        #expect(ClipCard.accessibilityDescription(of: item, source: "Finder", pinboard: board) == "\(item.name), Finder, \(pinned), \(inBoard): hello world")
        #expect(inBoard.contains("Work"))
    }

    @Test func anImageHasNoContentToRead() {
        let item = Clip(text: "", sourceApp: "Finder", isPinned: true, kind: .image)
        #expect(ClipCard.accessibilityDescription(of: item, source: "Finder", pinboard: nil) == "\(item.name), Finder, \(pinned)")
    }
}
