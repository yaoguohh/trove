import AppKit
import SwiftUI
import Testing
@testable import Trove

/// The one judgment of how a line of text reads in height (docs/DESIGN.md "对齐", docs/adr/visual.md). The cases
/// are ulegal's (`ink.test.ts`, the rule's source) and the words Trove shows.
struct InkBandTests {
    @Test(arguments: [
        "special", "sales-and-use-tax", "Exclusive", "xoxo", "md", "primary", "Use", "Admin", "+2 sources", "Timed out",
        "Finder", "Safari", "Xcode", "Terminal", "Microsoft Excel", "App", "now", "5 min. ago", "yesterday",
        "Favorites", "Pinboard 2", "Image", "Email", "Paste to Finder", "Copy Only", "Copied", "Shortcut",
        "Show in Dock", "Pause Recording", "Update", "Recording", "Done", "Later", "Formatted Raw Text",
    ])
    func mostlyLowercaseLatinReadsFromItsXHeight(text: String) {
        #expect(InkBand(of: text) == .xHeight)
    }

    // Exactly 0.375 is not under it: Quit, Undo, Work, Code, Text, Link stay.
    @Test(arguments: [
        "API", "ESG", "2026", "Draft", "Word", "left", "Chats", "Skip", "1 / 2", "*", "–", "·",
        "Quit", "Undo", "Work", "Code", "Text", "Link", "VS Code", "WeChat", "Allow", "Try It",
        "v1.3.0 · Check for Updates", "Deleted · Undo ⌘Z", "Paste to WeChat",
    ])
    func capitalsDigitsAndPunctuationReadFromTheCapHeight(text: String) {
        #expect(InkBand(of: text) == .capitals)
    }

    @Test(arguments: ["法律与合规", "GDPR 合规", "special 合规", "ひらがな", "한국어", "粘贴到 Finder", "访达 5 分钟前", "↩", "↑ ↓", ""])
    func hanKanaHangulAndSymbolsReadAsTheirFace(text: String) {
        #expect(InkBand(of: text) == .face)
    }

    /// Half of (cap height − x-height), on the device pixel grid.
    @Test func liftIsOnTheDevicePixelGrid() {
        let body = NSFont.systemFont(ofSize: 13)
        let title3 = NSFont.systemFont(ofSize: 15, weight: .medium)
        let subheadline = NSFont.systemFont(ofSize: 11, weight: .medium)
        for scale: CGFloat in [1, 2, 3] {
            #expect(InkBand.lift(for: "Finder", font: body, scale: scale) == 1)
            #expect(InkBand.lift(for: "now", font: subheadline, scale: scale) == 1)
        }
        #expect(InkBand.lift(for: "Finder", font: title3, scale: 2) == 1.5)
        #expect(InkBand.lift(for: "Finder", font: title3, scale: 1) == 1)
        let exact = (title3.capHeight - title3.xHeight) / 2
        #expect(abs(InkBand.lift(for: "Finder", font: title3, scale: 2) - exact) <= 0.25)
    }

    @Test func onlyMostlyLowercaseLatinIsRaised() {
        let body = NSFont.systemFont(ofSize: 13)
        #expect(InkBand.lift(for: "VS Code", font: body, scale: 2) == 0)
        #expect(InkBand.lift(for: "访达", font: body, scale: 2) == 0)
    }

    /// The bottom row of ink in a 2× render of `view`, and the render's height in points.
    @MainActor
    private func inkBottom(_ view: some View) throws -> (row: Int, height: CGFloat) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let rep = NSBitmapImageRep(cgImage: image)
        var bottom = -1
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 {
                bottom = y
                break
            }
        }
        return (bottom, CGFloat(rep.pixelsHigh) / 2)
    }

    /// The modifier moves what is drawn, by the lift, and leaves the layout as it was.
    @MainActor
    @Test func inkCenteredMovesTheDrawingOnly() throws {
        let font = NSFont.systemFont(ofSize: 13)
        let plain = try inkBottom(Text(verbatim: "Finder").font(Font(font)).foregroundStyle(.black))
        let raised = try inkBottom(Text(verbatim: "Finder").font(Font(font)).foregroundStyle(.black).inkCentered("Finder", font: font))
        #expect(raised.height == plain.height)
        #expect(plain.row - raised.row == 2)   // 1pt at 2×
        let capitals = try inkBottom(Text(verbatim: "VS Code").font(Font(font)).foregroundStyle(.black).inkCentered("VS Code", font: font))
        let capitalsPlain = try inkBottom(Text(verbatim: "VS Code").font(Font(font)).foregroundStyle(.black))
        #expect(capitals.row == capitalsPlain.row)
    }
}
