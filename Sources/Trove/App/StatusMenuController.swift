import AppKit
import SwiftUI

/// Owns the status menu: a hand-positioned borderless panel dropped straight under the menu-bar
/// icon (no NSPopover arrow, like Control Center). It lives only while open, together with a global
/// mouse monitor (dismiss on any outside click, including other menu-bar icons) and a resign-active
/// observer (dismiss on ⌘-Tab / focus loss).
@MainActor
final class StatusMenuController {
    private let store: ClipStore
    private let monitor: ClipboardMonitor
    private let screenshots: ScreenshotWatcher
    private let settings: AppSettings
    private let updater: UpdaterController
    private let hotKeys: HotKeyManager
    private let loginItem: any LoginItem
    private let showPanel: () -> Void
    private let guide: PermissionGuide

    private var panel: NSPanel?
    private var mouseMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    /// When the menu last closed — so the click that dismissed it (via the monitor) doesn't re-open it
    /// when the status-item action, or the Dock icon's, fires right after.
    /// In uptime, which a change of the system clock leaves alone.
    private var lastClosed: TimeInterval?
    private var closedByThisClick: Bool {
        lastClosed.map { ProcessInfo.processInfo.systemUptime - $0 < 0.3 } ?? false
    }

    init(
        store: ClipStore,
        monitor: ClipboardMonitor,
        screenshots: ScreenshotWatcher,
        settings: AppSettings,
        updater: UpdaterController,
        hotKeys: HotKeyManager,
        loginItem: any LoginItem,
        guide: PermissionGuide,
        showPanel: @escaping () -> Void
    ) {
        self.store = store
        self.monitor = monitor
        self.screenshots = screenshots
        self.settings = settings
        self.updater = updater
        self.hotKeys = hotKeys
        self.loginItem = loginItem
        self.showPanel = showPanel
        self.guide = guide
    }

    func toggle(under button: NSStatusBarButton) {
        if panel != nil {
            close(fading: true)
            return
        }
        if closedByThisClick { return }
        open(under: button)
    }

    /// Opens the menu if it isn't open, whether or not the icon can be seen.
    func show(under button: NSStatusBarButton?) {
        guard panel == nil, !closedByThisClick else { return }
        open(under: button)
    }

    /// `fading`: a plain dismissal (a click outside, the icon again, Esc, another app in front) fades the
    /// window out over `fade`, as the panel's Esc does; only its alpha animates (DESIGN hard rule 3). A
    /// row that opens something else (the panel, System Settings, an update, an alert) closes it at once,
    /// so the next window doesn't come up under a fading menu.
    func close(fading: Bool = false) {
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
            self.resignObserver = nil
        }
        let closing = panel
        panel = nil
        lastClosed = ProcessInfo.processInfo.systemUptime
        guard let closing else { return }
        // Shown once: the next menu has the switch back, to try again with. Not one that arrives during the
        // fade, which this menu didn't show; and not before the menu is gone, or its row would change.
        let shownDenial = screenshots.accessDenied
        let gone: @MainActor @Sendable () -> Void = { [screenshots] in
            closing.orderOut(nil)
            if shownDenial { screenshots.acknowledgeAccessDenied() }
        }
        guard fading else {
            gone()
            return
        }
        // Not a target any more: a click during the fade goes through to what is behind it.
        closing.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Theme.Motion.Duration.fade
            context.timingFunction = Theme.Motion.easeTiming
            closing.animator().alphaValue = 0
        }, completionHandler: {
            // NSAnimationContext completion runs on the main thread.
            MainActor.assumeIsolated { gone() }
        })
    }

    /// Straight down from the icon, centered on it. With no icon on screen (the menu bar has no room for
    /// it), under the menu bar at the right end, where the icons are. Always fully on screen.
    nonisolated static func frame(size: NSSize, under icon: NSRect?, in visible: NSRect) -> NSRect {
        let x = icon.map { $0.midX - size.width / 2 } ?? visible.maxX
        let top = (icon?.minY ?? visible.maxY) - 4
        return NSRect(
            x: min(max(x, visible.minX + 8), visible.maxX - size.width - 8),
            y: max(top - size.height, visible.minY),
            width: size.width,
            height: size.height
        )
    }

    private func open(under button: NSStatusBarButton?) {
        let iconWindow = button?.window
        let view = StatusMenuView(
            settings: settings,
            // Read now, and after each change from the menu: a change in System Settings shows the next
            // time the menu opens, since the menu closes when the user goes there.
            openAtLogin: OpenAtLogin(item: loginItem) { [weak self] in
                self?.close()
                self?.loginItem.openSystemSettings()
            },
            monitor: monitor,
            screenshots: screenshots,
            clipCount: store.items.count,
            version: AppInfo.version,
            accessibilityTrusted: AccessibilityPermission.isTrusted,
            clipboardAccessNeedsAction: ClipboardAccessPermission.needsUserAction,
            shortcutRegistered: hotKeys.isRegistered,
            canCheckForUpdates: updater.canCheckForUpdates,
            // Read once, like the permissions: a reminder that comes or goes while the menu is open
            // shows the next time it opens.
            updateVersion: updater.reminder.version,
            onShow: { [weak self] in self?.close(); self?.showPanel() },
            onClearHistory: { [weak self] in
                self?.close()
                guard let store = self?.store, ConfirmAlert.clearHistory() else { return }
                store.clearHistory()
            },
            onCheckUpdates: { [weak self] in self?.close(); self?.updater.checkForUpdates() },
            onClose: { [weak self] in self?.close(fading: true) },
            onGrantAccessibility: { [weak self] in self?.close(); self?.guide.guideAccessibility() },
            onAllowClipboardAccess: { [weak self] in self?.close(); ClipboardAccessPermission.openSettings() },
            onAllowScreenshotFolder: { [weak self] in self?.close(); FolderAccessPermission.openSettings() },
            onQuit: { NSApp.terminate(nil) }
        )
        let hosting = NSHostingController(rootView: view)
        let size = hosting.view.fittingSize

        let panel = KeyablePanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true                    // follows the rounded opaque content -> a rounded shadow
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.hidesOnDeactivate = false           // dismissed explicitly via the resign-active observer
        panel.animationBehavior = .none           // faded in below and out in `close`

        if let screen = iconWindow?.screen ?? NSScreen.main {
            // An icon the menu bar has no room for still counts as visible to AppKit; only its place, off
            // the screen's left end, tells.
            let icon = iconWindow.map(\.frame).flatMap { screen.frame.contains($0) ? $0 : nil }
            panel.setFrame(Self.frame(size: size, under: icon, in: screen.visibleFrame), display: false)
        }
        self.panel = panel

        // Activate so the buttons are clickable and Esc (the view's onExitCommand) reaches a key window.
        NSApp.activate()
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        panel.fadeIn()

        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close(fading: true) }
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.close(fading: true) }
        }
    }
}
