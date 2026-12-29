import Foundation
import UniformTypeIdentifiers

/// The folder macOS saves screenshots to, and which files in it are screenshots. macOS marks each one it
/// saves with an extended attribute; a file without the mark is never opened
/// (docs/adr/capture-and-storage.md).
enum ScreenshotFolder {
    /// macOS keeps the choice made in ⇧⌘5 › Options here.
    static let preferencesDomain = "com.apple.screencapture"
    /// The first one set wins. macOS 27 has a key for screenshots alone; before it, one key held the
    /// folder for screenshots and recordings.
    static let locationKeys = ["location-screenshot", "location"]
    static let markAttribute = "com.apple.metadata:kMDItemIsScreenCapture"

    /// What stays the same when a file is renamed or moved. The date tells two files apart where the disk
    /// gives a deleted file's ID to a new one, as exFAT may.
    struct Identity: Hashable, Sendable {
        let fileID: UInt64
        let createdAt: Date
    }

    struct Screenshot: Equatable, Sendable {
        let name: String
        let identity: Identity
    }

    /// Which screenshots have been taken in, so that each one is only once.
    struct Taken {
        private var identities: Set<Identity> = []
        /// The names at the last look.
        private var names: [Identity: String] = [:]

        /// The ones in `found` to take in now. A screenshot renamed, or moved out and back, keeps its
        /// identity, and one edited in place keeps its name: neither is new.
        mutating func new(in found: [Screenshot]) -> [Screenshot] {
            let lastNames = Set(names.values)
            let new = found.filter { !identities.contains($0.identity) && !lastNames.contains($0.name) }
            identities.formUnion(found.map(\.identity))
            names = Dictionary(found.map { ($0.identity, $0.name) }) { first, _ in first }
            return new
        }

        /// It couldn't be taken in after all: the next look may. Another look may have been in between, and
        /// know the file by a new name, or another file by its old one.
        mutating func forget(_ screenshot: Screenshot) {
            identities.remove(screenshot.identity)
            for (identity, name) in names where identity == screenshot.identity || name == screenshot.name {
                identities.remove(identity)
                names[identity] = nil
            }
        }
    }

    enum Contents: Equatable {
        case data(Data)
        /// The file has been renamed, moved or replaced since the look that found it.
        case moved
        /// It can't be read, or is over `ImageIngest.maxImageBytes`.
        case unreadable
    }

    /// Where macOS saves screenshots now: the Desktop, unless the user chose another folder.
    static func location(in defaults: UserDefaults? = UserDefaults(suiteName: preferencesDomain)) -> URL {
        let chosen = locationKeys.lazy
            .compactMap { defaults?.string(forKey: $0) }
            .first { !$0.isEmpty }
        if let chosen {
            return URL(fileURLWithPath: (chosen as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    /// The screenshots in `folder` created since `since`, oldest first. The first read of the Desktop,
    /// Documents or Downloads waits for the user to answer the system's question, so never call it on the
    /// main thread. Throws when the folder can't be read.
    static func screenshots(in folder: URL, since: Date) throws -> [Screenshot] {
        let keys: Set<URLResourceKey> = [.creationDateKey, .contentTypeKey]
        return try FileManager.default
            .contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            .compactMap { url in
                guard let values = try? url.resourceValues(forKeys: keys),
                      let createdAt = values.creationDate, createdAt >= since,
                      // Screen recordings carry the same mark.
                      values.contentType?.conforms(to: .image) == true,
                      isMarked({ getxattr(url.path, markAttribute, $0, $1, 0, 0) }) else { return nil }
                var info = stat()
                guard lstat(url.path, &info) == 0 else { return nil }
                return Screenshot(name: url.lastPathComponent, identity: Identity(fileID: info.st_ino, createdAt: createdAt))
            }
            .sorted { $0.identity.createdAt < $1.identity.createdAt }
    }

    /// The bytes of a screenshot a look found. The file is opened first and then checked to be that one, and
    /// marked: by now its name may be another file's, and those aren't read.
    static func contents(of screenshot: Screenshot, in folder: URL) -> Contents {
        let file = open(folder.appendingPathComponent(screenshot.name).path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard file >= 0 else { return errno == ENOENT ? .moved : .unreadable }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        var info = stat()
        guard fstat(file, &info) == 0 else { return .unreadable }
        guard info.st_ino == screenshot.identity.fileID,
              isMarked({ fgetxattr(file, markAttribute, $0, $1, 0, 0) }) else { return .moved }
        guard info.st_size <= ImageIngest.maxImageBytes, let data = try? handle.readToEnd() else { return .unreadable }
        return .data(data)
    }

    /// Whether reading a folder failed because the user hasn't let Trove into it.
    static func isAccessDenied(_ error: any Error) -> Bool {
        (error as? CocoaError)?.code == .fileReadNoPermission
    }

    /// `read` fills a buffer with the mark's value and returns its length: a small property list holding `true`.
    private static func isMarked(_ read: (UnsafeMutableRawPointer?, Int) -> Int) -> Bool {
        var value = Data(count: 256)
        let length = value.withUnsafeMutableBytes { read($0.baseAddress, $0.count) }
        guard length > 0 else { return false }
        return (try? PropertyListSerialization.propertyList(from: value.prefix(length), format: nil)) as? Bool == true
    }
}
