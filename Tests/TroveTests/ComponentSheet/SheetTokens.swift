import AppKit
import SwiftUI
import Testing
@testable import Trove

/// Every token in `Theme`, by its name there, with its value read from `Theme` as the sheet is made: the
/// sheet's token tables. `listsEveryThemeToken` holds the list to Theme.swift, so a new token can't be
/// left out of the sheet.
@MainActor
enum SheetTokens {
    enum Value {
        /// Drawn on the grounds: text, a line or an icon in this color.
        case ink(Color)
        /// Drawn on the grounds: a fill.
        case fill(Color)
        /// A number, written out with its unit.
        case number(String)
    }

    struct Token {
        let name: String
        let value: Value
    }

    struct Family {
        let title: String
        let note: String
        let tokens: [Token]
    }

    private static func pt(_ value: CGFloat) -> String { "\(String(format: "%g", Double(value)))pt" }
    private static func seconds(_ value: Double) -> String { "\(String(format: "%g", value)) 秒" }
    private static func plain(_ value: Double) -> String { String(format: "%g", value) }
    private static func shadow(_ style: Trove.ShadowStyle) -> String {
        "黑 \(Int((style.opacity * 100).rounded()))%，半径 \(plain(Double(style.radius)))，下移 \(plain(Double(style.y)))"
    }

    static var colorFamilies: [Family] {
        typealias S = Theme.Surface
        typealias L = Theme.Line
        typealias H = Theme.Hue
        typealias C = Theme.Control
        return [
            Family(title: "表面", note: "越高越亮：coal → card → raise。玻璃卡片是文字色盖在玻璃上；sunken 是 card 上凹进去的分组。", tokens: [
                Token(name: "Surface.coal", value: .fill(S.coal)),
                Token(name: "Surface.card", value: .fill(S.card)),
                Token(name: "Surface.raise", value: .fill(S.raise)),
                Token(name: "Surface.glassCard", value: .fill(S.glassCard)),
                Token(name: "Surface.glassCardRaised", value: .fill(S.glassCardRaised)),
                Token(name: "Surface.sunken", value: .fill(S.sunken)),
                Token(name: "Surface.faviconPlate", value: .fill(S.faviconPlate))
            ]),
            Family(title: "文字", note: "格子里是这种颜色的字，下面是它和这块底的对比度：正文要 4.5，图标和图形要 3。", tokens: [
                Token(name: "Text.t1", value: .ink(Theme.Text.t1)),
                Token(name: "Text.t2", value: .ink(Theme.Text.t2)),
                Token(name: "Text.t3", value: .ink(Theme.Text.t3))
            ]),
            Family(title: "线条", note: "白色透明度梯子：悬停底、发丝线、强调的发丝线、分隔。", tokens: [
                Token(name: "Line.l1", value: .fill(L.l1)),
                Token(name: "Line.l2", value: .fill(L.l2)),
                Token(name: "Line.l3", value: .fill(L.l3)),
                Token(name: "Line.l4", value: .fill(L.l4)),
                Token(name: "Line.glassHi", value: .fill(L.glassHi))
            ]),
            Family(title: "强调色", note: "ember 只给「此刻」；按钮的字用亮一档的 Accent.label；搜索命中是唯一铺底的例外。", tokens: [
                Token(name: "accent", value: .ink(Theme.accent)),
                Token(name: "Accent.label", value: .ink(Theme.Accent.label)),
                Token(name: "Accent.highlight", value: .fill(Theme.Accent.highlight))
            ]),
            Family(title: "按钮", note: "不论主次都是中性半透明底加发丝线，主按钮只把字改成 Accent.label。", tokens: [
                Token(name: "Control.fill", value: .fill(C.fill)),
                Token(name: "Control.hoverFill", value: .fill(C.hoverFill)),
                Token(name: "Control.hairline", value: .fill(C.hairline)),
                Token(name: "Control.label", value: .ink(C.label)),
                Token(name: "Control.primaryLabel", value: .ink(C.primaryLabel))
            ]),
            Family(title: "语义色", note: "只用在图标上。", tokens: [
                Token(name: "Semantic.warn", value: .ink(Theme.Semantic.warn))
            ]),
            Family(title: "身份色", note: "只区分对象（收藏板、没有图标的来源应用），不表示状态。pink 只给 v1.2.0 以前建的收藏板。", tokens: [
                Token(name: "Hue.red", value: .ink(H.red)),
                Token(name: "Hue.yellow", value: .ink(H.yellow)),
                Token(name: "Hue.green", value: .ink(H.green)),
                Token(name: "Hue.teal", value: .ink(H.teal)),
                Token(name: "Hue.blue", value: .ink(H.blue)),
                Token(name: "Hue.purple", value: .ink(H.purple)),
                Token(name: "Hue.pink", value: .ink(H.pink))
            ]),
            Family(title: "玻璃的底色", note: "盖在材质上的颜色，浓度见下表「玻璃」。", tokens: [
                Token(name: "Glass.tint", value: .fill(Theme.Glass.tint))
            ])
        ]
    }

    static var numberFamilies: [Family] {
        typealias M = Theme.Motion
        typealias D = Theme.Motion.Duration
        return [
            Family(title: "玻璃", note: "底色盖在材质上的浓度。", tokens: [
                Token(name: "Glass.windowOpacity", value: .number(plain(Theme.Glass.windowOpacity))),
                Token(name: "Glass.popOpacity", value: .number(plain(Theme.Glass.popOpacity))),
                Token(name: "Tint.fill", value: .number(plain(Theme.Tint.fill)))
            ]),
            Family(title: "字号", note: "macOS 文字样式的默认字号，不取中间值。", tokens: [
                Token(name: "FontSize.subheadline", value: .number(pt(Theme.FontSize.subheadline))),
                Token(name: "FontSize.callout", value: .number(pt(Theme.FontSize.callout))),
                Token(name: "FontSize.body", value: .number(pt(Theme.FontSize.body))),
                Token(name: "FontSize.title3", value: .number(pt(Theme.FontSize.title3))),
                Token(name: "FontSize.title2", value: .number(pt(Theme.FontSize.title2)))
            ]),
            Family(title: "圆角", note: "固定六档；应用式图标按尺寸算（Radius.icon）。", tokens: [
                Token(name: "Radius.keycap", value: .number(pt(Theme.Radius.keycap))),
                Token(name: "Radius.chip", value: .number(pt(Theme.Radius.chip))),
                Token(name: "Radius.control", value: .number(pt(Theme.Radius.control))),
                Token(name: "Radius.media", value: .number(pt(Theme.Radius.media))),
                Token(name: "Radius.card", value: .number(pt(Theme.Radius.card))),
                Token(name: "Radius.panel", value: .number(pt(Theme.Radius.panel)))
            ]),
            Family(title: "阴影", note: "按高度分；来源图标和网站图标的按尺寸算（Shadow.badge）。", tokens: [
                Token(name: "Shadow.lifted", value: .number(shadow(Theme.Shadow.lifted))),
                Token(name: "Shadow.floating", value: .number(shadow(Theme.Shadow.floating)))
            ]),
            Family(title: "动效", note: "只有这几档时长；曲线只有 ease（颜色、透明度）和 out（位置、缩放、尺寸）。", tokens: [
                Token(name: "Motion.Duration.press", value: .number(seconds(D.press))),
                Token(name: "Motion.Duration.fade", value: .number(seconds(D.fade))),
                Token(name: "Motion.Duration.appear", value: .number(seconds(D.appear))),
                Token(name: "Motion.Duration.move", value: .number(seconds(D.move))),
                Token(name: "Motion.Duration.reflow", value: .number(seconds(D.reflow))),
                Token(name: "Motion.Duration.slow", value: .number(seconds(D.slow))),
                Token(name: "Motion.Duration.linger", value: .number(seconds(D.linger))),
                Token(name: "Motion.Duration.dwell", value: .number(seconds(D.dwell))),
                Token(name: "Motion.scale", value: .number(plain(Double(M.scale)))),
                Token(name: "Motion.echoSpread", value: .number(pt(M.echoSpread))),
                Token(name: "Motion.pulse", value: .number(plain(Double(M.pulse)))),
                Token(name: "Motion.Shake.distance", value: .number(pt(M.Shake.distance))),
                Token(name: "Motion.Shake.swings", value: .number(plain(Double(M.Shake.swings)))),
                Token(name: "Motion.Nudge.small", value: .number(pt(M.Nudge.small))),
                Token(name: "Motion.Nudge.medium", value: .number(pt(M.Nudge.medium))),
                Token(name: "Motion.Nudge.large", value: .number(pt(M.Nudge.large))),
                Token(name: "Motion.Drag.liftScale", value: .number(plain(Double(M.Drag.liftScale)))),
                Token(name: "Motion.Shimmer.period", value: .number(seconds(M.Shimmer.period))),
                Token(name: "Motion.Shimmer.band", value: .number(plain(Double(M.Shimmer.band)))),
                Token(name: "Motion.Shimmer.highlight", value: .number(plain(M.Shimmer.highlight))),
                Token(name: "Motion.Shimmer.sweep", value: .number("\(plain(Double(M.Shimmer.sweep.lowerBound)))…\(plain(Double(M.Shimmer.sweep.upperBound)))"))
            ])
        ]
    }

    /// `#RRGGBB`, with the opacity after it when the color is translucent.
    static func describe(_ color: Color) -> String {
        let srgb = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
        let hex = RGB(srgb).hex
        let alpha = srgb.alphaComponent
        return alpha < 1 ? "\(hex) · \(Int((alpha * 100).rounded()))%" : hex
    }

    /// The `static let` names in Theme.swift, qualified by the enums they sit in ("Surface.coal",
    /// "Motion.Duration.press"); `Hue.all` is the palette, not a token.
    static func themeTokenNames() throws -> Set<String> {
        let theme = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Trove/Design/Theme.swift")
        var names = Set<String>()
        var enums: [(name: String, depth: Int)] = []
        var depth = 0
        for line in try String(contentsOf: theme, encoding: .utf8).components(separatedBy: .newlines) {
            let code = line.components(separatedBy: "//").first ?? line
            if let match = code.firstMatch(of: /^\s*enum (\w+)/) {
                enums.append((String(match.1), depth + 1))
            }
            if let match = code.firstMatch(of: /^\s*static let (\w+)/) {
                let path = enums.map(\.name).dropFirst() + [String(match.1)]
                names.insert(path.joined(separator: "."))
            }
            depth += code.filter { $0 == "{" }.count - code.filter { $0 == "}" }.count
            while let last = enums.last, last.depth > depth { enums.removeLast() }
        }
        names.remove("Hue.all")
        return names
    }
}

@MainActor
struct SheetTokensTests {
    @Test func listsEveryThemeToken() throws {
        let listed = Set((SheetTokens.colorFamilies + SheetTokens.numberFamilies).flatMap(\.tokens).map(\.name))
        let theme = try SheetTokens.themeTokenNames()
        #expect(theme.count > 60, "read \(theme.count) tokens from Theme.swift")
        #expect(theme.subtracting(listed).isEmpty, "Theme 里有、样张没列：\(theme.subtracting(listed).sorted())")
        #expect(listed.subtracting(theme).isEmpty, "样张列了、Theme 里没有：\(listed.subtracting(theme).sorted())")
    }
}
