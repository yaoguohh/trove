import AppKit
import SwiftUI
import Testing
@testable import Trove

/// `TextLines` against SwiftUI's own layout, rendered off screen: the card body and the peek bubble size
/// themselves with it, so a line it is wrong about is a line cut in half.
@MainActor
struct TextLinesTests {
    private static let samples = [
        String(repeating: "The quick brown fox jumps over the lazy dog. ", count: 12),
        String(repeating: "上面发现的问题要找专业标准设计，或者方案？", count: 12),
        String(repeating: "好的 👍🎉 ok 😀 ", count: 12)
    ]

    /// How tall SwiftUI makes `text` cut to `limit` lines, wrapped well before that.
    private func renderedHeight(_ text: String, _ lines: TextLines, limit: Int) -> CGFloat {
        let view = Text(text)
            .font(Font(lines.font))
            .lineSpacing(lines.spacing)
            .lineLimit(limit)
            .frame(width: 160, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.nsImage?.size.height ?? 0
    }

    @Test(arguments: [Theme.FontSize.subheadline, Theme.FontSize.callout, Theme.FontSize.body, Theme.FontSize.title3, Theme.FontSize.title2])
    func linesAreAsTallAsSwiftUISetsThem(size: CGFloat) {
        for spacing: CGFloat in [0, 3, 4] {
            let lines = TextLines(font: .systemFont(ofSize: size), spacing: spacing)
            for text in Self.samples {
                for count in 1...3 {
                    #expect(renderedHeight(text, lines, limit: count) == lines.height(of: count), "\(size)pt, spacing \(spacing), \(count) lines: \(text.prefix(8))")
                }
            }
        }
    }

    @Test func countFitsWholeLinesOnly() {
        let lines = TextLines(font: .systemFont(ofSize: Theme.FontSize.body), spacing: 3)
        // 16pt lines, 19 apart: three lines take 54.
        #expect(lines.height(of: 3) == 54)
        #expect(lines.count(fitting: 54) == 3)
        #expect(lines.count(fitting: 53.9) == 2)
        #expect(lines.count(fitting: 5) == 1)
    }

    /// A card shows as many body lines as fit whole, about 1.5 times the body size apart.
    @Test(arguments: CardMetrics.Size.allCases)
    func cardBodyEndsOnAWholeLine(size: CardMetrics.Size) {
        let metrics = CardMetrics(size: size)
        let lines = metrics.bodyLines
        #expect(lines.height(of: metrics.bodyLineLimit) <= metrics.contentHeight)
        #expect(lines.height(of: metrics.bodyLineLimit + 1) > metrics.contentHeight)
        #expect(abs(lines.pitch / metrics.bodySize - 1.5) < 0.06)
    }
}
