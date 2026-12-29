import Combine
import Foundation

/// Reads the words in image clips so the search finds them (docs/adr/capture-and-storage.md). It follows
/// the history and takes one image at a time, the latest copy first, so there is one path for a new copy,
/// the images stored before Trove could read them, and one that a delete was undone for.
@MainActor
final class ImageTextIndexer {
    /// Reads the image file; nil when it can't be read.
    typealias Recognize = @Sendable (URL) async -> String?

    private let store: ClipStore
    private let recognize: Recognize
    private var subscription: AnyCancellable?
    private var isReading = false
    /// Every image tried since launch: one that can't be read isn't tried again until the next.
    private var tried: Set<Clip.ID> = []

    /// `recognize` is injectable so tests don't run the system's text recognition.
    init(store: ClipStore, recognize: @escaping Recognize = ImageTextIndexer.recognizeOnQueue) {
        self.store = store
        self.recognize = recognize
    }

    func start() {
        // `$items` emits the new array before `store.items` holds it, so read the published value.
        subscription = store.$items.sink { [weak self] in self?.readNext(in: $0) }
    }

    /// The latest image clip in `items` whose words aren't known yet, of those not in `tried`.
    static func next(in items: [Clip], tried: Set<Clip.ID>) -> Clip? {
        items
            .filter { $0.imageFileName != nil && $0.recognizedText == nil && !tried.contains($0.id) }
            .max { $0.createdAt < $1.createdAt }
    }

    private func readNext(in items: [Clip]) {
        guard !isReading, let clip = Self.next(in: items, tried: tried),
              let url = store.files.imageURL(for: clip) else { return }
        isReading = true
        tried.insert(clip.id)
        Task {
            let text = await recognize(url)
            isReading = false
            if let text { store.setRecognizedText(text, for: clip.id) }
            // Storing the words publishes the history, which starts the next image; without a publish (the
            // image can't be read, or its clip is gone) this does.
            readNext(in: store.items)
        }
    }

    /// Recognition blocks for up to seconds, and about half a minute the first time a build of Trove runs
    /// it, while the system prepares its model: on its own queue, not a thread of the cooperative pool.
    private nonisolated static let queue = DispatchQueue(
        label: "io.github.yaoguohh.trove.text-recognition", qos: .utility
    )

    nonisolated static func recognizeOnQueue(_ url: URL) async -> String? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: ImageTextRecognizer.text(inImageAt: url)) }
        }
    }
}
