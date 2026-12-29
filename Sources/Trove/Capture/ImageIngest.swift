import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A bitmap lifted off the pasteboard: the raw bytes plus which type they were read as.
struct PasteboardImagePayload: Sendable, Equatable {
    let data: Data
    let type: PasteboardIngest.ImageType
}

/// Turning a pasteboard bitmap or a screenshot file into the PNG that `ImageFiles` stores, and storing it.
/// Runs on a background task; nothing is encoded on the main thread.
enum ImageIngest {
    /// Ceiling on a single image we are willing to store (CopyQ caps per-MIME reads too).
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

    /// The same for an image file's contents: a PNG verbatim, any other format re-encoded.
    static func pngData(fromFile data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) else { return nil }
        return type as String == UTType.png.identifier ? data : ImageFiles.encodePNG(from: source)
    }

    /// Writes the image and its thumbnail, then hands the finished files to the store.
    static func save(
        _ png: Data, capturedAt: Date, source: SourceApplication, directory: URL, to store: ClipStore
    ) async {
        let id = UUID()
        let contentHash = Clip.hash(png)
        let files: ImageFiles.StoredFiles
        do {
            files = try ImageFiles.writeFiles(id: id, png: png, directory: directory)
        } catch {
            Log.images.error("image save failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        await store.addPreparedImage(
            id: id,
            files: files,
            contentHash: contentHash,
            sourceApp: source.name,
            sourceBundleIdentifier: source.bundleIdentifier,
            sourceAppPath: source.path,
            createdAt: capturedAt
        )
    }
}
