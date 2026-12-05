import AppKit
import SwiftUI
import Testing
@testable import Trove

/// The source app's color is one hue taken from its icon; without an icon it is the identity hue the
/// caller passes in.
@MainActor
struct SourceAppIconProviderTests {
    private func hue(_ color: Color) -> CGFloat? {
        guard let rgb = NSColor(color).usingColorSpace(.deviceRGB) else { return nil }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        rgb.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return hue
    }

    /// Finder's icon is blue; every call gives the same color.
    @Test func takesTheIconsStrongestHue() throws {
        let finder = Clip(text: "a", sourceApp: "Finder", sourceAppPath: "/System/Library/CoreServices/Finder.app")
        let color = SourceAppIconProvider.sourceColor(for: finder, fallback: .red)
        let measured = try #require(hue(color))
        #expect((0.5...0.7).contains(measured), "hue \(measured)")
        #expect(SourceAppIconProvider.sourceColor(for: finder, fallback: .red) == color)
    }

    @Test func fallsBackWithoutAnIcon() {
        let gone = Clip(text: "a", sourceApp: "Trove Audit \(UUID().uuidString)", sourceBundleIdentifier: "invalid.trove.audit.\(UUID().uuidString)")
        #expect(SourceAppIconProvider.sourceColor(for: gone, fallback: .red) == .red)
    }
}
