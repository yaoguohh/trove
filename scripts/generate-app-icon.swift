// Makes Trove.icns: the mark (`TroveMark`, shared with the menu-bar icon) on a white rounded square.
// Run it through scripts/generate-app-icon.sh, which compiles it with Sources/Trove/Design/TroveMark.swift.

import AppKit
import Foundation
import SwiftUI

@main
enum GenerateAppIcon {
    static func main() throws {
        let outputURL = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Trove.icns")
        let fileManager = FileManager.default
        let workURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("Trove.iconset-\(UUID().uuidString)", isDirectory: true)
        let iconsetURL = workURL.appendingPathComponent("Trove.iconset", isDirectory: true)

        try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

        let specs: [(String, CGFloat)] = [
            ("icon_16x16.png", 16),
            ("icon_16x16@2x.png", 32),
            ("icon_32x32.png", 32),
            ("icon_32x32@2x.png", 64),
            ("icon_128x128.png", 128),
            ("icon_128x128@2x.png", 256),
            ("icon_256x256.png", 256),
            ("icon_256x256@2x.png", 512),
            ("icon_512x512.png", 512),
            ("icon_512x512@2x.png", 1024)
        ]

        for (name, size) in specs {
            let image = renderIcon(size: size)
            guard
                let tiff = image.tiffRepresentation,
                let bitmap = NSBitmapImageRep(data: tiff),
                let png = bitmap.representation(using: .png, properties: [:])
            else {
                throw IconError.renderFailed
            }
            try png.write(to: iconsetURL.appendingPathComponent(name))
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        process.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            throw IconError.iconutilFailed(Int(process.terminationStatus))
        }

        try? fileManager.removeItem(at: workURL)
    }
}

enum IconError: Error {
    case renderFailed
    case iconutilFailed(Int)
}

func renderIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    defer { image.unlockFocus() }

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    NSColor.clear.setFill()
    rect.fill()

    let scale = size / 1024
    // Apple's macOS icon grid: an 824 rounded square centered on the 1024 canvas, with continuous
    // corners, so Trove sits the same size as the icons next to it on macOS 14 and 15 (later systems
    // re-mask icons to this shape themselves).
    let baseRect = rect.insetBy(dx: 100 * scale, dy: 100 * scale)
    let basePath = NSBezierPath(cgPath: RoundedRectangle(cornerRadius: 185.4 * scale, style: .continuous).path(in: baseRect).cgPath)
    let baseShadow = NSShadow()
    baseShadow.shadowColor = NSColor.black.withAlphaComponent(0.16)
    baseShadow.shadowBlurRadius = 30 * scale
    baseShadow.shadowOffset = NSSize(width: 0, height: -16 * scale)
    let baseGradient = NSGradient(colors: [
        NSColor(calibratedWhite: 1.00, alpha: 1),
        NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.98, alpha: 1)
    ])
    NSGraphicsContext.saveGraphicsState()
    baseShadow.set()
    baseGradient?.draw(in: basePath, angle: -35)
    NSGraphicsContext.restoreGraphicsState()

    // The edge line stays inside the square: clipped, so only its inner half shows.
    NSGraphicsContext.saveGraphicsState()
    basePath.addClip()
    NSColor.black.withAlphaComponent(0.08).setStroke()
    basePath.lineWidth = 10 * scale
    basePath.stroke()
    NSGraphicsContext.restoreGraphicsState()

    // The artwork was drawn for an 876 square; scale it to the 824 one, about the canvas center, and
    // shift it so its outline is centered on the square.
    let artScale: CGFloat = 824.0 / 876
    let artShift = NSPoint(x: -3.2, y: 7.2)
    let art = NSAffineTransform()
    art.translateX(by: 512 * scale, yBy: 512 * scale)
    art.scale(by: artScale)
    art.translateX(by: (artShift.x - 512) * scale, yBy: (artShift.y - 512) * scale)
    NSGraphicsContext.saveGraphicsState()
    art.concat()

    drawCard(
        TroveMark.back,
        scale: scale,
        header: NSColor(calibratedRed: 0.12, green: 0.72, blue: 0.55, alpha: 1),
        alpha: 0.70
    )
    drawCard(
        TroveMark.front,
        scale: scale,
        header: NSColor(calibratedRed: 0.54, green: 0.34, blue: 0.88, alpha: 1),
        alpha: 0.94
    )

    let clipRect = scaled(TroveMark.clip, scale)
    let clipPath = NSBezierPath(roundedRect: clipRect, xRadius: TroveMark.clipRadius * scale, yRadius: TroveMark.clipRadius * scale)
    NSColor.white.withAlphaComponent(0.92).setFill()
    clipPath.fill()
    NSColor(calibratedRed: 0.18, green: 0.22, blue: 0.28, alpha: 1).setStroke()
    clipPath.lineWidth = 12 * scale
    clipPath.stroke()

    let dotPath = NSBezierPath(ovalIn: scaled(TroveMark.clipDot, scale))
    NSColor(calibratedRed: 0.12, green: 0.72, blue: 0.55, alpha: 1).setFill()
    dotPath.fill()

    NSGraphicsContext.restoreGraphicsState()

    return image
}

/// `rect` in the art space, `scale` times larger.
func scaled(_ rect: CGRect, _ scale: CGFloat) -> NSRect {
    NSRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
}

func drawCard(_ card: TroveMark.Card, scale: CGFloat, header: NSColor, alpha: CGFloat) {
    let rect = scaled(card.rect, scale)
    let center = NSPoint(x: rect.midX, y: rect.midY)
    let transform = NSAffineTransform()
    transform.translateX(by: center.x, yBy: center.y)
    transform.rotate(byDegrees: card.degrees)
    transform.translateX(by: -center.x, yBy: -center.y)

    NSGraphicsContext.saveGraphicsState()
    transform.concat()

    let cardPath = NSBezierPath(roundedRect: rect, xRadius: TroveMark.cardRadius * scale, yRadius: TroveMark.cardRadius * scale)
    let cardShadow = NSShadow()
    cardShadow.shadowColor = NSColor.black.withAlphaComponent(0.18 * alpha)
    cardShadow.shadowBlurRadius = 28 * scale
    cardShadow.shadowOffset = NSSize(width: 0, height: -12 * scale)
    NSGraphicsContext.saveGraphicsState()
    cardShadow.set()
    NSColor.white.withAlphaComponent(alpha).setFill()
    cardPath.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSColor.black.withAlphaComponent(0.10).setStroke()
    cardPath.lineWidth = 6 * scale
    cardPath.stroke()

    let headerHeight = TroveMark.headerHeight * scale
    let headerPath = NSBezierPath(roundedRect: NSRect(x: rect.minX, y: rect.maxY - headerHeight, width: rect.width, height: headerHeight), xRadius: TroveMark.cardRadius * scale, yRadius: TroveMark.cardRadius * scale)
    header.withAlphaComponent(alpha).setFill()
    headerPath.fill()

    NSColor(calibratedWhite: 0.12, alpha: 0.22 * alpha).setFill()
    for line in TroveMark.lines(in: card.rect) {
        NSBezierPath(roundedRect: scaled(line, scale), xRadius: TroveMark.lineRadius * scale, yRadius: TroveMark.lineRadius * scale).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
}
