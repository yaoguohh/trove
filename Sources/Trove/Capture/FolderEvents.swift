import CoreServices
import Foundation

/// Reports changes to the files directly in one folder (FSEvents): a file added, renamed, or given an
/// extended attribute. Call `stop()` before letting go of it: the stream points back here.
@MainActor
final class FolderEvents {
    /// Changes this close together are reported once.
    static let latency: TimeInterval = 0.3

    private let path: String
    private let onChange: () -> Void
    private var stream: FSEventStreamRef?

    init?(folder: URL, onChange: @escaping () -> Void) {
        // Events name the real path, whatever links led to the folder.
        guard let real = realpath(folder.path, nil) else { return nil }
        path = String(cString: real)
        free(real)
        self.onChange = onChange

        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let changed = UnsafeBufferPointer(start: paths.assumingMemoryBound(to: UnsafePointer<CChar>.self), count: count)
                .map { String(cString: $0) }
            let events = Unmanaged<FolderEvents>.fromOpaque(info).takeUnretainedValue()
            // The stream delivers on the main queue.
            MainActor.assumeIsolated { events.report(changed) }
        }
        guard let stream = FSEventStreamCreate(
            nil, callback, &context, [path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            Self.latency, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)
        ) else { return nil }
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
        self.stream = stream
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    private func report(_ changed: [String]) {
        guard stream != nil, changed.contains(where: { Self.covers($0, folder: path) }) else { return }
        onChange()
    }

    /// The stream also reports every folder further down; those aren't ours. A folder above means the
    /// system dropped the details, so ours may have changed.
    nonisolated static func covers(_ changed: String, folder: String) -> Bool {
        let changed = changed.hasSuffix("/") ? String(changed.dropLast()) : changed
        return folder == changed || folder.hasPrefix(changed + "/")
    }
}
