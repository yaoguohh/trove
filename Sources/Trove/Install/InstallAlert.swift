import AppKit

/// What Trove asks and says when it is opened from a disk image (`AppInstaller`).
enum InstallAlert {
    /// True when the user wants it installed. `installed` is the version already in Applications.
    @MainActor
    static func offer(installed: String?) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Install Trove in Applications?", bundle: .module)
        alert.informativeText = detail(version: AppInfo.version, installed: installed)
        alert.addButton(withTitle: String(localized: "Install", bundle: .module))
        alert.addButton(withTitle: String(localized: "Not Now", bundle: .module)).keyEquivalent = "\u{1b}"
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func detail(version: String, installed: String?) -> String {
        guard let installed else { return String(localized: "It opens by itself once installed.", bundle: .module) }
        return String(localized: "Replaces version \(installed) with \(version). Your history and settings stay as they are.", bundle: .module)
    }

    /// Finder can still do it: it asks for an administrator where Trove isn't allowed to write, and the
    /// copy that was in its way has quit.
    @MainActor
    static func failed() {
        tell(String(localized: "Trove couldn't be installed", bundle: .module),
             String(localized: "Drag Trove from the disk image into the Applications folder instead.", bundle: .module))
    }

    /// Something else is where Trove would go (`AppInstaller.Occupant.other`).
    @MainActor
    static func nameTaken() {
        tell(String(localized: "Applications has another Trove", bundle: .module),
             String(localized: "It's a different app with the same name. Rename or move it, then open this one again.", bundle: .module))
    }

    @MainActor
    static func installedButNotOpened() {
        tell(String(localized: "Trove is installed", bundle: .module),
             String(localized: "Open it from the Applications folder.", bundle: .module))
    }

    @MainActor
    private static func tell(_ message: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }
}
