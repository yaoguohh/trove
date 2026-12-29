import AppKit
import Foundation
import Testing
@testable import Trove

struct ImageTextTilesTests {
    @Test func anImageReadWellWholeHasNoTiles() {
        #expect(ImageTextRecognizer.tiles(width: 900, height: 600).isEmpty)
        #expect(ImageTextRecognizer.tiles(width: 1200, height: 1200).isEmpty)
    }

    @Test(arguments: [(1920, 1080), (2880, 1800), (1201, 40), (900, 9000), (5600, 3600)])
    func tilesCoverTheImageAndShareTheirSeams(width: Int, height: Int) {
        let tiles = ImageTextRecognizer.tiles(width: width, height: height)
        let image = CGRect(x: 0, y: 0, width: width, height: height)
        #expect(tiles.allSatisfy { image.contains($0) })
        #expect(tiles.reduce(CGRect.null) { $0.union($1) } == image)

        let columns = Set(tiles.map(\.minX)).sorted(), rows = Set(tiles.map(\.minY)).sorted()
        #expect(tiles.count == columns.count * rows.count)
        let side = CGFloat(ImageTextRecognizer.tileSide)
        #expect(zip(columns, columns.dropFirst()).allSatisfy { $0 + side - $1 == CGFloat(ImageTextRecognizer.tileOverlap.x) })
        #expect(zip(rows, rows.dropFirst()).allSatisfy { $0 + side - $1 == CGFloat(ImageTextRecognizer.tileOverlap.y) })
    }
}

/// Runs the system's text recognition on images drawn here. Opt-in, with `TROVE_TEXT_RECOGNITION=1`: the
/// system takes about half a minute to prepare its model for each new build of the tests.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["TROVE_TEXT_RECOGNITION"] != nil))
struct ImageTextRecognitionTests {
    private static let filler = "会议改到周四下午三点 the connection was refused 请确认图标和配色 "

    /// An image full of `filler`, with each phrase of `marks` in place of it at a point of its own: only
    /// reading that very part of the image finds it. Points are from the top left, as parts of the image.
    private func makeScreenshot(
        width: Int, height: Int, fontSize: CGFloat, marks: [(phrase: String, x: CGFloat, y: CGFloat)]
    ) throws -> Data {
        let rep = makeBitmap(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        let font: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: NSColor.black]
        let row = String(repeating: Self.filler, count: 12) as NSString
        let pitch = fontSize * 1.7
        for index in 0..<Int((CGFloat(height) - fontSize) / pitch) {
            row.draw(at: NSPoint(x: fontSize, y: CGFloat(height) - CGFloat(index + 1) * pitch), withAttributes: font)
        }
        for mark in marks {
            let index = (mark.y * CGFloat(height) / pitch).rounded(.down)
            let size = (mark.phrase as NSString).size(withAttributes: font)
            let origin = NSPoint(x: mark.x * CGFloat(width), y: CGFloat(height) - (index + 1) * pitch)
            NSColor.white.setFill()   // drawing text left its own color set
            NSRect(x: origin.x - fontSize, y: origin.y, width: size.width + fontSize * 2, height: size.height).fill()
            (mark.phrase as NSString).draw(at: origin, withAttributes: font)
        }
        NSGraphicsContext.restoreGraphicsState()
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    // From the copy to the search. The larger two are full screens of small text, a 1x and a Retina one, and
    // the marks are at their top left, across the first seam between tiles, and at their bottom right.
    @Test(arguments: [(900, 400, 20.0), (1920, 1080, 16.0), (2880, 1800, 26.0)])
    func aCopiedScreenshotIsFoundByItsWordsAnywhere(width: Int, height: Int, fontSize: CGFloat) async throws {
        let (store, url) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let marks: [(phrase: String, x: CGFloat, y: CGFloat)] = [
            ("合同编号", 0.05, 0.02), ("剪贴板历史", 920 / CGFloat(max(width, 1840)), 0.5), ("invoice total", 0.8, 0.93)
        ]
        let indexer = ImageTextIndexer(store: store)
        indexer.start()
        store.addImage(data: try makeScreenshot(width: width, height: height, fontSize: fontSize, marks: marks), sourceApp: "X")

        for _ in 0..<600 where store.items.first?.recognizedText == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        for mark in marks {
            #expect(ClipSearch.filter(store.items, query: mark.phrase, filter: ClipFilter()).count == 1, "\(mark.phrase)")
        }
    }

    // Vision takes transparent pixels for black: dark text on them is only found on another ground.
    @Test(arguments: [NSColor.black, .white])
    func readsTextOnATransparentGround(color: NSColor) throws {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 120, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        ("剪贴板历史 invoice" as NSString).draw(
            at: NSPoint(x: 40, y: 40), withAttributes: [.font: NSFont.systemFont(ofSize: 28), .foregroundColor: color]
        )
        NSGraphicsContext.restoreGraphicsState()
        let url = makeTempDirectory().appendingPathComponent("image.png")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)

        #expect(try #require(ImageTextRecognizer.text(inImageAt: url)).contains("剪贴板历史"))
    }

    @Test func anImageWithoutWordsGivesEmptyText() throws {
        let url = makeTempDirectory().appendingPathComponent("image.png")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try makePNG(width: 200, height: 100).write(to: url)
        #expect(ImageTextRecognizer.text(inImageAt: url) == "")
    }
}

struct ImageTextUnreadableTests {
    @Test func aMissingFileGivesNil() {
        #expect(ImageTextRecognizer.text(inImageAt: URL(fileURLWithPath: "/nonexistent/image.png")) == nil)
    }
}
