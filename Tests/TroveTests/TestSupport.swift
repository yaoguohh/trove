import AppKit
import Foundation
@testable import Trove

/// A fresh, empty directory under the system temporary directory, unique per call.
func makeTempDirectory() -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("TroveTests-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

/// A store rooted in its own temporary directory, and the URL of its history file. Every file the
/// store writes (sidecars, images) stays under that root.
@MainActor
func makeTempStore() -> (ClipStore, URL) {
    let files = ClipFiles(root: makeTempDirectory())
    return (ClipStore(files: files), files.historyFile)
}

/// `count` pinboards added to `store`, named "Board 1"… in the colors new pinboards get. A store starts
/// with none: only a fresh install of the app gets one (`ClipStore.seedDefaultPinboard`).
@MainActor
@discardableResult
func makePinboards(_ count: Int, in store: ClipStore) -> [Pinboard] {
    (1...count).compactMap { index in
        store.createPinboard(
            named: "Board \(index)",
            colorName: PinboardColor.nextColorName(after: store.pinboards.map(\.colorName))
        )
    }
}

/// A solid-color RGBA bitmap of the given size.
@MainActor
func makeBitmap(width: Int, height: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.systemOrange.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

/// The same bitmap encoded as PNG.
@MainActor
func makePNG(width: Int, height: Int) -> Data {
    makeBitmap(width: width, height: height).representation(using: .png, properties: [:])!
}

/// A login item that only records what is asked of it, so no test touches this machine's login items.
/// `status` is what the system would report; `afterChange`, what it reports once `register()` or
/// `unregister()` has run (by default, on or off as asked); `error`, what those throw instead.
@MainActor
final class FakeLoginItem: LoginItem {
    var status: LoginItemStatus
    var afterChange: LoginItemStatus?
    var error: Error?
    private(set) var registerCalls = 0
    private(set) var unregisterCalls = 0
    private(set) var settingsOpened = 0

    init(_ status: LoginItemStatus) {
        self.status = status
    }

    func register() throws {
        registerCalls += 1
        try change(to: .on)
    }

    func unregister() throws {
        unregisterCalls += 1
        try change(to: .off)
    }

    func openSystemSettings() {
        settingsOpened += 1
    }

    private func change(to asked: LoginItemStatus) throws {
        if let error {
            status = afterChange ?? status
            throw error
        }
        status = afterChange ?? asked
    }
}

/// What the renders share, `LayoutAuditTests` and `ComponentSheetTests`: their scripts hand them Trove's
/// string bundle with one language (`scripts/language-bundle.sh`), name that language in
/// `TROVE_RENDER_LANGUAGE`, and point `TROVE_RENDER_ICON` at the app icon.
@MainActor
enum RenderSetup {
    /// Makes `output`, pins the dark appearance as the app does, and checks that Trove's strings come out
    /// in the language asked for.
    static func prepare(_ output: URL) throws {
        if let language = ProcessInfo.processInfo.environment["TROVE_RENDER_LANGUAGE"], AppInfo.language != language {
            throw RenderError.language(requested: language, resolved: AppInfo.language)
        }
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    /// The `.icns` that `scripts/generate-app-icon.sh` makes, when the script hands one over.
    static var iconPath: String? { ProcessInfo.processInfo.environment["TROVE_RENDER_ICON"] }

    /// The test process's own icon is a folder; with `TROVE_RENDER_ICON` the app icon is Trove's.
    /// Returns whether it is.
    static func useTroveIcon() -> Bool {
        guard let trove = iconPath.flatMap(NSImage.init(contentsOfFile:)) else { return false }
        NSApp.applicationIconImage = trove
        return true
    }
}

enum RenderError: Error, CustomStringConvertible {
    /// Trove's strings came out in another language than the script asked for.
    case language(requested: String, resolved: String)

    var description: String {
        switch self {
        case let .language(requested, resolved):
            "asked for \(requested) copy, Trove's string bundle resolved to \(resolved)"
        }
    }
}
