// Writes the file in the disk image that opens System Settings where a blocked Trove is let through
// (docs/adr/distribution.md): an internet location, with the icon of System Settings.
//
// Usage: settings-link <output.inetloc>

import AppKit

let link = URL(fileURLWithPath: CommandLine.arguments[1])
let address = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Security"
try PropertyListSerialization.data(fromPropertyList: ["URL": address], format: .xml, options: 0).write(to: link)

// Finder draws every icon in a window at one size. This one is only for those who need it, so it is drawn
// smaller, and low in its space: the space then ends above the edge of the window, name included.
let settings = NSWorkspace.shared.icon(forFile: "/System/Applications/System Settings.app")
let icon = NSImage(size: NSSize(width: 128, height: 128))
// Bitmaps of the size in the window: from a drawing, AppKit would store every size up to 1024 points, which
// adds more than half a megabyte to the download.
for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 128 * scale, pixelsHigh: 128 * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    bitmap.size = icon.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    settings.draw(in: NSRect(x: 47, y: 7, width: 34, height: 34))
    NSGraphicsContext.restoreGraphicsState()
    icon.addRepresentation(bitmap)
}
guard NSWorkspace.shared.setIcon(icon, forFile: link.path) else {
    FileHandle.standardError.write(Data("error: couldn't set the icon of \(link.path)\n".utf8))
    exit(1)
}
try FileManager.default.setAttributes([.extensionHidden: true], ofItemAtPath: link.path)
