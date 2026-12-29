import Foundation

/// Adds the screenshots macOS saves as files (⇧⌘3, ⇧⌘4) to the history; those never reach the pasteboard
/// (docs/adr/capture-and-storage.md). It runs only while the setting is on and recording isn't paused, and
/// takes only what is saved meanwhile. The files stay where they are.
@MainActor
final class ScreenshotWatcher: ObservableObject {
    /// The last start failed: the user hasn't let Trove into the folder. The status menu says so, once.
    @Published private(set) var accessDenied = false
    /// Called when the folder turns out to be off limits; the watcher has stopped by then.
    var onAccessDenied: () -> Void = {}

    /// One run, from `start` to `stop`: what comes back after its run is over is dropped.
    private final class Run {
        let id = UUID()
        let folder: URL
        let since = Date()
        var taken = ScreenshotFolder.Taken()
        var events: FolderEvents?

        init(folder: URL) { self.folder = folder }
    }

    /// How long until the next look at a folder that can't be read, such as one on a disk that isn't
    /// connected.
    static let retryDelay: TimeInterval = 30

    private let store: ClipStore
    private let preferencesDomain: String
    private let retryDelay: TimeInterval
    private var run: Run?
    private var locationObserver: PreferenceObserver?
    /// Looks run here one at a time: the first may wait minutes for the user to answer the system.
    private let queue = DispatchQueue(label: "\(AppInfo.bundleIdentifier).screenshots", qos: .utility)

    /// `preferencesDomain` and `retryDelay` are injectable so tests name a folder of their own and don't
    /// wait long for it.
    init(
        store: ClipStore, preferencesDomain: String = ScreenshotFolder.preferencesDomain,
        retryDelay: TimeInterval = ScreenshotWatcher.retryDelay
    ) {
        self.store = store
        self.preferencesDomain = preferencesDomain
        self.retryDelay = retryDelay
    }

    private var location: URL { ScreenshotFolder.location(in: UserDefaults(suiteName: preferencesDomain)) }

    func start() {
        stop()
        accessDenied = false
        let run = Run(folder: location)
        self.run = run
        // The user may choose another folder at any time, in ⇧⌘5 › Options.
        locationObserver = PreferenceObserver(domain: preferencesDomain, keys: ScreenshotFolder.locationKeys) { [weak self] in
            guard let self, let run = self.run, location != run.folder else { return }
            start()
        }
        look(run)
    }

    func stop() {
        run?.events?.stop()
        run = nil
        locationObserver = nil
    }

    /// The status menu has shown that access is missing.
    func acknowledgeAccessDenied() {
        accessDenied = false
    }

    private func look(_ run: Run) {
        let (id, folder, since) = (run.id, run.folder, run.since)
        queue.async { [weak self] in
            let result = Result { try ScreenshotFolder.screenshots(in: folder, since: since) }
            DispatchQueue.main.async {
                guard let self, let run = self.run, run.id == id else { return }
                self.finish(run, result)
            }
        }
    }

    private func finish(_ run: Run, _ result: Result<[ScreenshotFolder.Screenshot], any Error>) {
        switch result {
        case .success(let found):
            run.taken.new(in: found).forEach { ingest($0, run) }
            if run.events == nil { watch(run) }
        case .failure(let error) where ScreenshotFolder.isAccessDenied(error):
            Log.images.notice("no access to the screenshot folder")
            stop()
            accessDenied = true
            onAccessDenied()
        case .failure(let error):
            Log.images.info("couldn't read the screenshot folder: \(error.localizedDescription, privacy: .public)")
            lookLater(run)
        }
    }

    /// Only once the folder could be read: before the user lets Trove in, there is nothing to hear.
    private func watch(_ run: Run) {
        run.events = FolderEvents(folder: run.folder) { [weak self, weak run] in
            guard let self, let run else { return }
            look(run)
        }
        if run.events == nil {
            Log.images.error("couldn't watch the screenshot folder")
            lookLater(run)
        } else {
            // For what was saved in between.
            look(run)
        }
    }

    /// The folder is gone for now, and what watched it with it.
    private func lookLater(_ run: Run) {
        run.events?.stop()
        run.events = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + retryDelay) { [weak self, id = run.id] in
            guard let self, let run = self.run, run.id == id else { return }
            look(run)
        }
    }

    private func ingest(_ screenshot: ScreenshotFolder.Screenshot, _ run: Run) {
        let (id, folder) = (run.id, run.folder)
        let source = SourceApplication.screenshot
        let directory = store.files.imageDirectory
        let store = self.store
        Task.detached(priority: .userInitiated) { [weak self] in
            switch ScreenshotFolder.contents(of: screenshot, in: folder) {
            case .data(let data):
                guard let png = ImageIngest.pngData(fromFile: data) else { fallthrough }
                await ImageIngest.save(png, capturedAt: screenshot.identity.createdAt, source: source, directory: directory, to: store)
            case .unreadable:
                Log.images.error("screenshot could not be read; dropped")
            case .moved:
                await self?.lookAgain(for: screenshot, run: id)
            }
        }
    }

    /// Renamed before it could be read: the next look finds it under its new name.
    private func lookAgain(for screenshot: ScreenshotFolder.Screenshot, run id: UUID) {
        guard let run, run.id == id else { return }
        run.taken.forget(screenshot)
        look(run)
    }
}

/// Watches keys of another app's preferences; a change made there arrives here too.
private final class PreferenceObserver: NSObject {
    private let defaults: UserDefaults?
    private let keys: [String]
    private let onChange: @MainActor () -> Void

    init(domain: String, keys: [String], onChange: @escaping @MainActor () -> Void) {
        defaults = UserDefaults(suiteName: domain)
        self.keys = keys
        self.onChange = onChange
        super.init()
        keys.forEach { defaults?.addObserver(self, forKeyPath: $0, context: nil) }
    }

    deinit {
        keys.forEach { defaults?.removeObserver(self, forKeyPath: $0) }
    }

    override func observeValue(
        forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?
    ) {
        let onChange = onChange
        DispatchQueue.main.async { onChange() }
    }
}
