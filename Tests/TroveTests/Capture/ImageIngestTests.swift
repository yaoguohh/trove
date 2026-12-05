import AppKit
import Foundation
import Testing
@testable import Trove

@MainActor
struct ImageIngestTests {
    @Test func pngPayloadPassesThroughUntouched() {
        let original = makePNG(width: 40, height: 30)
        #expect(ImageIngest.pngData(from: PasteboardImagePayload(data: original, type: .png)) == original)
    }

    @Test func tiffPayloadIsConvertedToPNG() throws {
        let tiff = makeBitmap(width: 40, height: 30).tiffRepresentation!
        let converted = try #require(ImageIngest.pngData(from: PasteboardImagePayload(data: tiff, type: .tiff)))
        #expect(converted != tiff)
        let decoded = try #require(NSBitmapImageRep(data: converted))
        #expect(decoded.pixelsWide == 40)
        #expect(decoded.pixelsHigh == 30)
        // PNG magic bytes.
        #expect(converted.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
    }

    /// A Retina screenshot has twice as many pixels as points (144 dpi). Converted without its
    /// resolution, it came back as many points as pixels and the peek drew it twice as large.
    @Test func tiffPayloadKeepsItsSizeInPoints() throws {
        let rep = makeBitmap(width: 40, height: 30)
        rep.size = NSSize(width: 20, height: 15)
        let tiff = try #require(rep.tiffRepresentation)
        let converted = try #require(ImageIngest.pngData(from: PasteboardImagePayload(data: tiff, type: .tiff)))
        let image = try #require(NSImage(data: converted))
        #expect(image.size == NSSize(width: 20, height: 15))
        #expect(image.representations.first?.pixelsWide == 40)
    }
}
