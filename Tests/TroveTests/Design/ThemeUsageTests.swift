import Foundation
import Testing

/// Hard rule 1 of docs/DESIGN.md: colors, type sizes, radii, shadows, opacities and motion come from
/// `Theme` only. Scans every source file but Theme.swift for the ways a view writes one of them out.
struct ThemeUsageTests {
    private static let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/Trove")

    /// What each pattern catches, and the pattern.
    private static let rules: [(what: String, pattern: String)] = [
        ("颜色字面量", #"\bN?S?Color\((red|white|hex|hue|\.sRGB|calibrated\w*|srgb\w*|device\w*|genericGamma\w*)\b"#),
        ("具名颜色", #"\bColor\.(white|black|red|blue|green|yellow|orange|purple|pink|gray|accentColor|primary|secondary)\b"#),
        ("具名颜色", #"\bNSColor\.(system[A-Z]\w*|white|black|red|blue|green|gray|labelColor|secondaryLabelColor|controlAccentColor|selectedContentBackgroundColor)\b"#),
        ("数字字号", #"(systemFont\(ofSize|\.system\(size): *[0-9]"#),
        ("数字圆角", #"(cornerRadius: *|\.cornerRadius\()[0-9]"#),
        ("小数透明度", #"(opacity\(|alphaValue = |withAlphaComponent\()[0-9]*\.[0-9]"#),
        ("自写阴影", #"\.shadow\((color|radius):"#),
        ("自写动效", #"(duration: *[0-9]|\.(easeInOut|easeIn|easeOut|linear|spring|interactiveSpring|bouncy|snappy|smooth)\b)"#)
    ]

    /// Lines that match a rule and are not a design value, with why.
    private static let allowed: [(file: String, line: String, why: String)] = [
        ("Panel/PanelChrome.swift", "NSColor.black.setFill()", "玻璃的圆角遮罩：只用它的不透明度，不是看得见的颜色"),
        ("SourceApp/SourceAppIconProvider.swift", "NSColor(deviceRed: red / weight", "按应用图标的像素算出的平均色，不是字面量")
    ]

    @Test func viewsTakeDesignValuesFromTheme() throws {
        let files = try #require(FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "Theme.swift" }
        #expect(files.count > 50, "found \(files.count) source files under \(Self.sources.path)")
        var found: [String] = []
        for file in files {
            let path = file.path.replacingOccurrences(of: Self.sources.path + "/", with: "")
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines)
            for (index, line) in lines.enumerated() {
                let code = line.components(separatedBy: "//").first ?? line
                for rule in Self.rules where code.range(of: rule.pattern, options: .regularExpression) != nil {
                    if Self.allowed.contains(where: { $0.file == path && line.contains($0.line) }) { continue }
                    found.append("\(path):\(index + 1) \(rule.what)：\(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        #expect(found.isEmpty, "取 Theme 的令牌，或在 allowed 里写明理由：\n\(found.joined(separator: "\n"))")
    }

    /// Every allowance still points at a line that exists, so none outlives its reason.
    @Test func everyAllowanceIsStillUsed() throws {
        for allowance in Self.allowed {
            let text = try String(contentsOf: Self.sources.appendingPathComponent(allowance.file), encoding: .utf8)
            #expect(text.contains(allowance.line), "\(allowance.file) 已没有「\(allowance.line)」，删掉这条例外")
        }
    }
}
