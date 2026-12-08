import AppKit
import SwiftUI

/// A site icon, with how a link card draws it. Sites draw their icons for light browser chrome, and not
/// all alike: some bring a background of their own, some are a dark mark on transparency that the dark
/// card would swallow, some show on the card as they are. Read off the pixels once, when the icon is
/// first decoded (`ImageCache.favicon(at:)`).
final class Favicon {
    enum Look: Equatable {
        /// Opaque to its edges: drawn as an app icon is, cut to the icon's corners.
        case ownBackground
        /// A mark on transparency that doesn't show on the card: on the light plate (`Surface.faviconPlate`).
        case onPlate
        /// A mark on transparency that shows on the card as it is.
        case bare
    }

    let image: NSImage
    let look: Look

    init(image: NSImage) {
        self.image = image
        look = Self.look(of: image)
    }

    /// The side of the copy the pixels are read from.
    private static let sample = 32
    /// Left out of the edge ring at each corner, for icons that come already rounded.
    private static let cornerLength = 6
    /// The share of the edge ring that must be opaque for the icon to count as bringing a background.
    private static let opaqueEdge = 0.9
    /// Below this contrast with the card a pixel is lost on it; past half the mark lost, it gets the plate.
    private static let faintContrast = 2.0

    /// The darkest a card gets: a glass card over a dark desktop comes out about `Surface.card`.
    private static let ground = NSColor(Theme.Surface.card)

    static func look(of image: NSImage) -> Look {
        let n = sample
        var rect = CGRect(x: 0, y: 0, width: n, height: n)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return .onPlate }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: n, height: n))
        guard let data = context.data else { return .onPlate }
        let bytes = data.bindMemory(to: UInt8.self, capacity: n * n * 4)

        let groundLuminance = luminance(ground)
        var edge = 0, opaqueEdges = 0, visible = 0, faint = 0
        for y in 0..<n {
            for x in 0..<n {
                let index = (y * n + x) * 4
                let alpha = Double(bytes[index + 3]) / 255
                let onEdge = x < 2 || y < 2 || x >= n - 2 || y >= n - 2
                let inCorner = (x < cornerLength || x >= n - cornerLength) && (y < cornerLength || y >= n - cornerLength)
                if onEdge, !inCorner {
                    edge += 1
                    if alpha > 0.85 { opaqueEdges += 1 }
                }
                guard alpha > 0.5 else { continue }
                visible += 1
                // Premultiplied: divide the alpha back out for the pixel's own color.
                let pixel = luminance(red: Double(bytes[index]) / 255 / alpha,
                                      green: Double(bytes[index + 1]) / 255 / alpha,
                                      blue: Double(bytes[index + 2]) / 255 / alpha)
                let contrast = (max(pixel, groundLuminance) + 0.05) / (min(pixel, groundLuminance) + 0.05)
                if contrast < faintContrast { faint += 1 }
            }
        }
        if Double(opaqueEdges) >= opaqueEdge * Double(max(edge, 1)) { return .ownBackground }
        return 2 * faint > visible ? .onPlate : .bare
    }

    /// WCAG relative luminance of an sRGB color.
    private static func luminance(red: Double, green: Double, blue: Double) -> Double {
        func linear(_ channel: Double) -> Double {
            let value = min(max(channel, 0), 1)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    private static func luminance(_ color: NSColor) -> Double {
        let srgb = color.usingColorSpace(.sRGB) ?? color
        return luminance(red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent)
    }
}
