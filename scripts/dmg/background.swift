// Draws the disk image's background: arrows leading from Trove into Applications, and under them a strip
// of help around the gear that opens System Settings (settings-link.swift), with arrows to the gear. Finder
// shows a still picture only. Transparent, in colors for white: once a window has a background picture, Finder
// fills behind it with white and writes the icon names in black, in Dark Mode too.
//
// The places go together with scripts/dmg/settings.py. Finder draws a box around a selected icon, 142 points
// wide, over the background: text stays clear of it.
//
// Usage: background <output-directory>   → background.png and background@2x.png

import AppKit

let size = NSSize(width: 600, height: 314)  // the window less its title bar
/// Midway between the icons as they look: the folder is drawn wider than Trove's icon.
let arrowCenter = NSPoint(x: 296, y: 100)
let violet = NSColor(srgbRed: 0.60, green: 0.45, blue: 0.90, alpha: 1)  // the front card of Trove's icon

let strip = NSRect(x: 96, y: 212, width: 408, height: 52)
/// What Finder or macOS says, in its own words, and what to do then; each under the icon above it.
let help: [(x: CGFloat, message: String, remedy: String)] = [
    (180, "提示「正在使用中」", "双击安装"), (424, "安全提示「无法验证」", "双击齿轮"),
]

/// Three in a row, stronger the way they point: `length` is one arrow's, negative to point left.
func drawArrows(at center: NSPoint, length: CGFloat) {
    let y = size.height - center.y
    for (step, opacity) in [(-1, 0.25), (0, 0.55), (1, 1)] as [(CGFloat, CGFloat)] {
        let x = center.x + step * length * 13 / 6
        let arrow = NSBezierPath()
        arrow.lineWidth = abs(length) * 7 / 12
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        arrow.move(to: NSPoint(x: x - length / 2, y: y + abs(length)))
        arrow.line(to: NSPoint(x: x + length / 2, y: y))
        arrow.line(to: NSPoint(x: x - length / 2, y: y - abs(length)))
        violet.withAlphaComponent(opacity).setStroke()
        arrow.stroke()
    }
}

func draw(_ text: String, _ font: NSFont, white: CGFloat, x: CGFloat, middle: CGFloat) {
    let line = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor(white: white, alpha: 1)])
    line.draw(at: NSPoint(x: x - line.size().width / 2, y: middle - line.size().height / 2))
}

func drawHelp() {
    let box = NSRect(x: strip.minX, y: size.height - strip.maxY, width: strip.width, height: strip.height)
    violet.withAlphaComponent(0.09).setFill()
    NSBezierPath(roundedRect: box, xRadius: box.height / 2, yRadius: box.height / 2).fill()
    for part in help {
        draw(part.message, .systemFont(ofSize: 11), white: 0.42, x: part.x, middle: box.midY + 9)
        draw(part.remedy, .systemFont(ofSize: 12, weight: .semibold), white: 0.12, x: part.x, middle: box.midY - 8)
    }
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    bitmap.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    drawArrows(at: arrowCenter, length: 6)
    drawHelp()
    drawArrows(at: NSPoint(x: 343, y: strip.midY), length: -4)
    NSGraphicsContext.restoreGraphicsState()
    let name = scale == 1 ? "background.png" : "background@\(scale)x.png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
}
