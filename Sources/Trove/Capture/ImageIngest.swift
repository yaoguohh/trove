import Foundation
import ImageIO

/// A bitmap lifted off the pasteboard: the raw bytes plus which type they were read as.
struct PasteboardImagePayload: Sendable, Equatable {
    let data: Data
    let type: PasteboardIngest.ImageType
}

/// Turning a pasteboard bitmap into the PNG that `ImageFiles` stores. Runs on a background task;
/// the monitor never encodes on the main thread.
enum ImageIngest {
    /// Ceiling on a single pasteboard bitmap we are willing to store (CopyQ caps per-MIME reads too).
    static let maxImageBytes = 64 * 1024 * 1024

    /// PNG passes through verbatim (what the source app produced — no decode, no re-encode).
    /// Anything else is re-encoded to PNG with its metadata. Its resolution is what makes a Retina
    /// screenshot half as many points as pixels: dropped, the peek and the inspector drew it at twice
    /// its size and blurred it.
    static func pngData(from payload: PasteboardImagePayload) -> Data? {
        if payload.type == .png { return payload.data }
        guard let source = CGImageSourceCreateWithData(payload.data as CFData, nil) else { return nil }
        return ImageFiles.encodePNG(from: source)
    }
}
