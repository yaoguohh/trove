import CoreGraphics
import Foundation
import ImageIO
import Vision

/// The words in an image, read on this Mac by the system's text recognition (Vision): no network, no
/// model of Trove's own. Blocking and slow, so only `ImageTextIndexer` calls it, on its own queue.
enum ImageTextRecognizer {
    /// Vision loses much or all of the text when one image holds a lot of it in small type: of the phrases
    /// in a 2560×1440 screenshot full of 14px text it found 4% read whole and 93% in tiles. An image longer
    /// than this on either side is read in tiles.
    static let maxWholeSide = 1_200
    static let tileSide = 1_000
    /// How much neighboring tiles share, so that words on a seam are whole in one of them: a phrase
    /// across, a line down.
    static let tileOverlap = (x: 300, y: 120)
    /// Type this tall, in pixels, runs past the overlap within a few characters, so a tiled image is also
    /// read whole for it. Smaller type is left to the tiles, which keeps it from being stored twice.
    static let largeTypeHeight: CGFloat = 40

    private struct Line {
        let text: String
        /// In pixels.
        let height: CGFloat
    }

    /// The text found in the image, one line each; empty when there is none, nil when the image can't be
    /// read or recognition failed.
    static func text(inImageAt url: URL) -> String? {
        guard let image = uprightImage(at: url) else { return nil }
        do {
            let whole = try recognizeLines(in: image)
            let tiles = tiles(width: image.width, height: image.height)
            guard !tiles.isEmpty else { return whole.map(\.text).joined(separator: "\n") }
            var parts = [whole.filter { $0.height >= largeTypeHeight }.map(\.text).joined(separator: "\n")]
            // Counted as the store keeps it, so reading stops only when there is no room left.
            var length = ClipSearch.normalized(parts[0]).count
            for tile in tiles where length < Clip.recognizedTextCap {
                guard let part = image.cropping(to: tile) else { continue }
                parts.append(try recognizeLines(in: part).map(\.text).joined(separator: "\n"))
                length += ClipSearch.normalized(parts[parts.count - 1]).count
            }
            return parts.filter { !$0.isEmpty }.joined(separator: "\n")
        } catch {
            Log.images.error("text recognition failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// The tiles a large image is read in, row by row; none for an image Vision reads well whole.
    static func tiles(width: Int, height: Int) -> [CGRect] {
        guard max(width, height) > maxWholeSide else { return [] }
        let columns = tileStarts(length: width, overlap: tileOverlap.x)
        return tileStarts(length: height, overlap: tileOverlap.y).flatMap { y in
            columns.map { x in
                CGRect(x: x, y: y, width: min(tileSide, width - x), height: min(tileSide, height - y))
            }
        }
    }

    /// Where the tiles along one side start: the last one reaches the end, and none lies inside another.
    private static func tileStarts(length: Int, overlap: Int) -> [Int] {
        Array(stride(from: 0, to: max(1, length - overlap), by: tileSide - overlap))
    }

    /// The image at its full size with its orientation applied, so the tiles overlap the way the text runs.
    private static func uprightImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Vision takes transparent pixels for black, which hides dark text, so an image with transparency that
    /// seems to have no words is read again on white.
    private static func recognizeLines(in image: CGImage) throws -> [Line] {
        let lines = try performRequest(on: image)
        guard lines.isEmpty, let onWhite = flattenedOnWhite(image) else { return lines }
        return try performRequest(on: onWhite)
    }

    private static func performRequest(on image: CGImage) throws -> [Line] {
        try autoreleasepool {
            let request = VNRecognizeTextRequest()
            // The fast level can't read Chinese at all, and the accurate one reads only English unless it
            // is told otherwise.
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            try VNImageRequestHandler(cgImage: image).perform([request])
            return (request.results ?? []).compactMap { observation in
                observation.topCandidates(1).first.map {
                    Line(text: $0.string, height: observation.boundingBox.height * CGFloat(image.height))
                }
            }
        }
    }

    /// The image on a white ground; nil when it has no alpha channel.
    private static func flattenedOnWhite(_ image: CGImage) -> CGImage? {
        if [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) { return nil }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(bounds)
        context.draw(image, in: bounds)
        return context.makeImage()
    }
}
