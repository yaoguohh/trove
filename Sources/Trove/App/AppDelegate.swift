import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings.shared
    private lazy var store = ClipStore(maxItems: settings.maxItems)
    private var monitor: ClipboardMonitor?
    private var screenshotWatcher: ScreenshotWatcher?
    private var imageTextIndexer: ImageTextIndexer?
    private var clipPasteboard: ClipPasteboard?
    private var hotKeyManager: HotKeyManager?
    private var statusItem: NSStatusItem?
    private var statusMenu: StatusMenuController?
    private var panelController: PanelController?
    private var updaterController: UpdaterController?
    private let permissionGuide = PermissionGuide()
    private var welcome: WelcomeController?
    private var subscriptions: Set<AnyCancellable> = []
    /// Whether this copy is the running Trove. Until then it hasn't touched the history, and quitting must
    /// not write it: another copy may be running.
    private var started = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Dark-only by design: the panel is a Dock/HUD-class floating surface, and every color in the
        // app is a single anthracite token (see Theme). Pinning the appearance app-wide keeps the
        // inspector, menus and alerts on the same side.
        NSApp.appearance = NSAppearance(named: .darkAqua)
        guard AppInstaller.needsInstalling(Bundle.main.bundleURL) else {
            start()
            return
        }
        let wanted: Bool
        switch AppInstaller.occupant(of: AppInstaller.applicationsCopy) {
        case .nothing: wanted = InstallAlert.offer(installed: nil)
        case .trove(let version): wanted = InstallAlert.offer(installed: version)
        case .other:
            InstallAlert.nameTaken()
            wanted = false
        }
        // Not installed, it doesn't stay either: a Trove already running goes on as it was, and opening this
        // one again asks again.
        guard wanted, RunningCopies.quitEarlier() else {
            NSApp.terminate(nil)
            return
        }
        Task { await installAndReopen() }
    }

    /// Replaces the copy in Applications with this one and hands over to it: opened last, it is the one
    /// that stays (`RunningCopies`).
    private func installAndReopen() async {
        do {
            try AppInstaller.install(Bundle.main.bundleURL, to: AppInstaller.applicationsCopy)
        } catch AppInstaller.InstallError.nameTaken {
            InstallAlert.nameTaken()
            NSApp.terminate(nil)
            return
        } catch {
            Log.install.error("couldn't install: \(error.localizedDescription, privacy: .public)")
            InstallAlert.failed()
            start()
            return
        }
        do {
            try await AppInstaller.open(AppInstaller.applicationsCopy)
        } catch {
            Log.install.error("installed, but couldn't open it: \(error.localizedDescription, privacy: .public)")
            InstallAlert.installedButNotOpened()
        }
        NSApp.terminate(nil)
    }

    private func start() {
        // First, so it never runs beside another copy: they would write the same history.
        guard RunningCopies.quitEarlier() else {
            NSApp.terminate(nil)
            return
        }
        started = true
        // Before the first copy can land, so a fresh install is still empty when it is looked at.
        store.seedDefaultPinboard(settings)
        let clipboardMonitor = ClipboardMonitor(store: store)
        monitor = clipboardMonitor
        clipboardMonitor.start()
        Log.clipboard.notice("clipboard access behavior: \(ClipboardAccessPermission.logDescription, privacy: .public)")
        let screenshots = ScreenshotWatcher(store: store)
        screenshotWatcher = screenshots
        // No access, so nothing is recorded: the switch goes back to off.
        screenshots.onAccessDenied = { [settings] in settings.recordsScreenshotFiles = false }
        let pasteboard = ClipPasteboard(store: store, monitor: clipboardMonitor)
        clipPasteboard = pasteboard
        let welcome = WelcomeController(guide: permissionGuide, settings: settings, status: PermissionStatus())
        self.welcome = welcome

        let panel = PanelController(store: store, pasteboard: pasteboard)
        panel.onGrantAccessibility = { [weak self] in self?.permissionGuide.guideAccessibility() }
        // Each show ticks the welcome's "press ⇧⌘V" step; a fresh install's first show with a card in it
        // points that card out, once.
        panel.onShow = { [weak self, weak panel, weak welcome] in
            welcome?.tryIt.panelShown()
            guard let self, let panel, settings.firstCardEchoPending else { return }
            if panel.echoFirstCard() { settings.firstCardEchoPending = false }
        }
        // A paste that could only copy: the welcome window for a missing permission (once a launch), else
        // the "Copied" notice saying how to paste.
        pasteboard.onPasted = { [weak welcome, weak panel] strategy in
            let welcomeShown = strategy == .pasteboardOnly && welcome?.showForPaste() == true
            if let notice = CopiedNotice.afterPaste(strategy, welcomeShown: welcomeShown) {
                panel?.showNotice(notice)
            }
        }
        // The welcome's "copy something" step: only whether the history is empty, never what is in it.
        store.$items
            .map(\.isEmpty)
            .removeDuplicates()
            .sink { [weak welcome] in welcome?.tryIt.historyChanged(isEmpty: $0) }
            .store(in: &subscriptions)
        panelController = panel
        let hotKeys = HotKeyManager { [weak self] in
            self?.togglePanel()
        }
        hotKeyManager = hotKeys
        // Sparkle auto-updates: starts scheduled background checks (release builds only — the
        // updater runtime lives in the packaged .app's embedded Sparkle.framework).
        let updater = UpdaterController()
        updaterController = updater
        statusMenu = StatusMenuController(
            store: store,
            monitor: clipboardMonitor,
            screenshots: screenshots,
            settings: settings,
            updater: updater,
            hotKeys: hotKeys,
            loginItem: SystemLoginItem(),
            guide: permissionGuide,
            showPanel: { [weak self] in self?.showPanel() }
        )

        // `@Published` emits the current value on subscribe, so these also apply the launch state.
        settings.$shortcut
            .sink { [weak hotKeys] in hotKeys?.register(shortcut: $0) }
            .store(in: &subscriptions)
        settings.$showsDockIcon
            .sink { NSApp.setActivationPolicy($0 ? .regular : .accessory) }
            .store(in: &subscriptions)
        settings.$recordsScreenshotFiles
            .combineLatest(clipboardMonitor.$isPaused) { $0 && !$1 }
            .removeDuplicates()
            .sink { [weak screenshots] in $0 ? screenshots?.start() : screenshots?.stop() }
            .store(in: &subscriptions)

        configureMenuBar()
        updater.onReminderChange = { [weak self] in self?.updateMenuBarIcon() }
        // Paused, the icon is dimmed the system's way and says so under the pointer.
        clipboardMonitor.$isPaused
            .sink { [weak self] paused in
                self?.statusItem?.button?.appearsDisabled = paused
                self?.statusItem?.button?.toolTip = paused ? String(localized: "Trove is paused", bundle: .module) : nil
            }
            .store(in: &subscriptions)

        welcome.showAtLaunchIfNeeded(historyIsEmpty: store.items.isEmpty)
        // After the launch path settles, so it doesn't delay the menu-bar icon.
        DispatchQueue.main.async { [weak self] in
            self?.panelController?.prewarm()
        }

        let linkTexts = store.items.filter { $0.kind == .link }.map(\.text)
        Task.detached(priority: .utility) {
            LinkMetadataProvider.pruneCache(keepingLinksIn: linkTexts)
        }
        let indexer = ImageTextIndexer(store: store)
        imageTextIndexer = indexer
        indexer.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Opened again while it runs, from Applications, Spotlight or the Dock: the status menu, with Quit and
    /// Check for Updates in it. It is the way to them when the menu-bar icon has no room, or isn't known to
    /// take a right click. While an alert waits for an answer it comes to the front instead: the menu
    /// wouldn't respond beside it.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let alert = NSApp.modalWindow {
            NSApp.activate()
            alert.makeKeyAndOrderFront(nil)
            return false
        }
        statusMenu?.show(under: statusItem?.button)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard started else { return }
        // Flush any debounced save synchronously so we never lose recent history.
        store.flush()
    }

    private func configureMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = MenuBarIcon.image(updateWaiting: false)
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        // Left click toggles the panel; right/control click opens the status menu; option click pauses or
        // resumes recording. Assigning `item.menu` directly would suppress the action entirely, so the
        // menu is presented on demand.
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
    }

    /// A dot on the icon while a new version waits for the user (`UpdateReminder`): it goes once they have
    /// seen Sparkle's window for it, or the update is over.
    private func updateMenuBarIcon() {
        statusItem?.button?.image = MenuBarIcon.image(updateWaiting: updaterController?.reminder.version != nil)
    }

    private func togglePanel() {
        if panelController?.isVisible == true {
            panelController?.hide(animated: true)
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        clipPasteboard?.rememberTarget()
        panelController?.show()
    }

    @objc private func statusItemClicked() {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control),
           let button = statusItem?.button {
            statusMenu?.toggle(under: button)
        } else if let event = NSApp.currentEvent, event.modifierFlags.contains(.option), let monitor {
            monitor.setPaused(!monitor.isPaused)
        } else {
            togglePanel()
        }
    }
}
