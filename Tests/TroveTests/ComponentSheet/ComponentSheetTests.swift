import AppKit
import Carbon
import SwiftUI
import Testing
@testable import Trove

/// The component sheet (docs/DESIGN.md "组件样张"): Trove's tokens and components, each in its states
/// and on the grounds it is used on, as an HTML page with 2x renders. Opt-in: runs only with
/// `TROVE_COMPONENT_SHEET=<output directory>`, from `scripts/component-sheet.sh`, once per language.
/// Everything is drawn off-screen, with no window: nothing shows on the screen, the user's clipboard
/// and history are never read, and every card holds the same made-up sample.
@MainActor
@Suite(.serialized)
struct ComponentSheetTests {
    private static let output = ProcessInfo.processInfo.environment["TROVE_COMPONENT_SHEET"].map {
        URL(fileURLWithPath: $0, isDirectory: true)
    }
    /// Every language the script renders, for the page's language links.
    private static let languages = (ProcessInfo.processInfo.environment["TROVE_SHEET_LANGUAGES"] ?? AppInfo.language)
        .split(separator: " ").map(String.init)

    @Test func sheet() async throws {
        guard let output = Self.output else { return }
        try RenderSetup.prepare(output)
        _ = RenderSetup.useTroveIcon()
        let page = SheetPage(directory: output, language: AppInfo.language)
        let sample = try Sample()
        try await Self.tokens(page)
        try await Self.controls(page, sample)
        try await Self.cards(page, sample)
        try await Self.surfaces(page, sample)
        try page.write(languages: Self.languages)
    }

    // MARK: Tokens

    private static let tokenGrounds: [SheetGround] = [.coal, .card, .sunken, .glass(.dark), .glass(.light), .glassCard(.light)]

    private static func tokens(_ page: SheetPage) async throws {
        page.section("令牌", "数值都在 <code>Sources/Trove/Design/Theme.swift</code>，这里是生成样张时从 Theme 现取的。半透明的令牌按盖在每种底上的样子画；底的颜色按屏幕的混合方式算（sRGB），玻璃是材质压平以后的近似色。")
        for family in SheetTokens.colorFamilies {
            var rows = ""
            for token in family.tokens {
                rows += "<tr><td><code>\(token.name)</code></td>"
                switch token.value {
                case .ink(let color):
                    rows += "<td><code>\(SheetTokens.describe(color))</code></td>"
                    let ink = RGB(NSColor(color))
                    for ground in tokenGrounds {
                        let ratio = ink.contrast(with: ground.rgb)
                        let level = ratio < 3 ? " low" : ratio < 4.5 ? " mid" : ""
                        rows += "<td><div class=\"swatch\" style=\"background: \(ground.rgb.css); color: \(ink.css)\">剪贴 Aa</div><div class=\"ratio\(level)\">\(String(format: "%.1f", ratio))</div></td>"
                    }
                case .fill(let color):
                    rows += "<td><code>\(SheetTokens.describe(color))</code></td>"
                    for ground in tokenGrounds {
                        rows += "<td><div class=\"swatch\" style=\"background: \(ground.rgb.overlaid(with: NSColor(color)).css); box-shadow: 0 0 0 8px \(ground.rgb.css)\"></div></td>"
                    }
                case .number(let text):
                    rows += "<td><code>\(text)</code></td>"
                }
                rows += "</tr>"
            }
            let head = "<tr><th>令牌</th><th>值</th>" + tokenGrounds.map { "<th>\($0.title)</th>" }.joined() + "</tr>"
            page.heading(family.title, family.note)
            page.raw("<table class=\"tokens\">\(head)\(rows)</table>")
        }
        for family in SheetTokens.numberFamilies {
            let rows = family.tokens.map { token -> String in
                guard case .number(let text) = token.value else { return "" }
                return "<tr><td><code>\(token.name)</code></td><td><code>\(text)</code></td></tr>"
            }.joined()
            page.heading(family.title, family.note)
            page.raw("<table class=\"tokens\">\(rows)</table>")
            if family.title == "字号" { try await typeScale(page) }
            if family.title == "圆角" { try await radii(page) }
            if family.title == "阴影" { try await shadows(page) }
        }
    }

    private static func typeScale(_ page: SheetPage) async throws {
        let sizes = [Theme.FontSize.subheadline, Theme.FontSize.callout, Theme.FontSize.body, Theme.FontSize.title3, Theme.FontSize.title2]
        let view = VStack(alignment: .leading, spacing: 10) {
            ForEach(sizes, id: \.self) { size in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(verbatim: "\(Int(size))").font(.system(size: Theme.FontSize.callout)).foregroundStyle(Theme.Text.t3).frame(width: 22, alignment: .trailing)
                    Text(verbatim: "剪贴历史 Clipboard history 12:30").font(.system(size: size)).foregroundStyle(Theme.Text.t1)
                    Text(verbatim: "半粗 Semibold").font(.system(size: size, weight: .semibold)).foregroundStyle(Theme.Text.t2)
                }
            }
        }
        .padding(16)
        .background(Theme.Surface.coal)
        page.raw(try await page.image(view))
    }

    private static func radii(_ page: SheetPage) async throws {
        let radii: [(String, CGFloat)] = [("keycap", Theme.Radius.keycap), ("chip", Theme.Radius.chip), ("control", Theme.Radius.control),
                                          ("media", Theme.Radius.media), ("card", Theme.Radius.card), ("panel", Theme.Radius.panel)]
        let view = HStack(spacing: 16) {
            ForEach(radii, id: \.0) { name, radius in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Theme.Surface.raise)
                        .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.Line.l2, lineWidth: 1) }
                        .frame(width: 64, height: 48)
                    Text(verbatim: name).font(.system(size: Theme.FontSize.subheadline)).foregroundStyle(Theme.Text.t3)
                }
            }
        }
        .padding(16)
        .background(Theme.Surface.coal)
        page.raw(try await page.image(view))
    }

    private static func shadows(_ page: SheetPage) async throws {
        let view = HStack(spacing: 40) {
            ForEach([("lifted", Theme.Shadow.lifted), ("floating", Theme.Shadow.floating)], id: \.0) { name, style in
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .fill(Theme.Surface.card)
                    .frame(width: 120, height: 64)
                    .shadow(style)
                    .overlay { Text(verbatim: name).font(.system(size: Theme.FontSize.callout)).foregroundStyle(Theme.Text.t2) }
            }
        }
        .padding(32)
        .background(GlassTint(opacity: Theme.Glass.windowOpacity).background(SheetGround.Desktop.dark.material.color))
        page.raw(try await page.image(view))
    }

    // MARK: Controls

    private static let glasses: [SheetGround] = [.glass(.dark), .glass(.light)]

    private static func controls(_ page: SheetPage, _ sample: Sample) async throws {
        page.section("控件", "正式组件，放在它实际所在的底上。悬停一栏由 <code>Hovering</code> 画出（见 DESIGN.md「组件样张」）；按下只缩到 <code>Motion.scale</code>，不换颜色，不单列。")

        func s(_ key: String.LocalizationValue) -> String { String(localized: key, bundle: .module) }

        try await page.specimens("按钮 ControlButtonStyle", "中性半透明底加发丝线；主按钮只把字改成 Accent.label，一个窗口最多一个。",
                                 columns: SheetColumn.restAndHover(on: [.coal, .card]), rows: [
            SheetRow("普通") { Button(s("Allow")) {}.buttonStyle(.control()) },
            SheetRow("主按钮") { Button(s("Done")) {}.buttonStyle(.control(isPrimary: true)) },
            SheetRow("不可用") { Button(s("Allow")) {}.buttonStyle(.control()).disabled(true) },
            SheetRow("胶囊主按钮（↑ 更新）") {
                Button { } label: { Label(s("Update"), systemImage: "arrow.up") }.buttonStyle(.control(isPrimary: true, shape: .capsule))
            }
        ])

        try await page.specimens("灰色文字按钮 TextButtonStyle", "没有底，悬停出现 l1 底、字升到 t1。状态菜单页脚、空面板的「显示全部」。",
                                 columns: SheetColumn.restAndHover(on: [.card] + glasses), rows: [
            SheetRow("文字") { Button(s("Quit")) {}.buttonStyle(.text) },
            SheetRow("版本号 · 检查更新") { Button { } label: { Text(verbatim: "v1.6.0 · \(s("Check for Updates"))") }.buttonStyle(.text) }
        ])

        try await page.specimens("工具栏图标按钮 ToolbarIconButtonStyle", "面板工具栏的 ⋯、状态菜单页头的「显示 Trove」。",
                                 columns: SheetColumn.restAndHover(on: [.card] + glasses), rows: [
            SheetRow("⋯") { Button { } label: { Image(systemName: "ellipsis") }.buttonStyle(.toolbarIcon) },
            SheetRow("显示 Trove") { Button { } label: { Image(systemName: "macwindow") }.buttonStyle(.toolbarIcon) }
        ])

        try await page.specimens("收藏板标签", "没选中时没有底；悬停 l1，选中 l2，颜色只留在圆点上。选中的悬停时不再变。",
                                 columns: SheetColumn.restAndHover(on: glasses), rows: [
            SheetRow("没选中") { chip(sample.pinboards[0], selected: false) },
            SheetRow("选中") { chip(sample.pinboards[0], selected: true) }
        ])
        try await page.specimens("收藏板的颜色", "新收藏板取第一个还没用上的颜色。",
                                 columns: SheetColumn.rest(on: glasses), rows: [
            SheetRow("调色板") { HStack(spacing: 4) { ForEach(sample.pinboards, id: \.id) { chip($0, selected: false) } } }
        ])

        try await page.specimens("类型词元 KindToken", "选了类型时放在搜索框里的胶囊，l2 底；× 悬停出现 l1 圆底。",
                                 columns: SheetColumn.restAndHover(on: glasses), rows: [
            SheetRow("链接") { KindToken(kind: .link) {} },
            SheetRow("图片") { KindToken(kind: .image) {} }
        ])

        try await page.specimens("回车去向 PasteHint", "工具栏 ⋯ 左边写回车会把选中的卡送到哪。没有辅助功能权限时整块是灰色文字按钮。",
                                 columns: SheetColumn.restAndHover(on: glasses), rows: [
            SheetRow("粘贴到应用") { PasteHint(destination: sample.finderDestination, grantAccessibility: {}) },
            SheetRow("只复制（缺权限）") { PasteHint(destination: .clipboardOnly, grantAccessibility: {}) },
            SheetRow("复制（没有可粘贴的应用）") { PasteHint(destination: .clipboard, grantAccessibility: {}) }
        ])

        try await page.specimens("轻提示 Toast", "按钮的胶囊底；带动作时整个胶囊是按钮。",
                                 columns: SheetColumn.restAndHover(on: glasses), rows: [
            SheetRow("带动作") { Toast(message: s("Deleted"), action: Toast.Action(title: s("Undo"), keys: "⌘Z", perform: {})) },
            SheetRow("不带动作") { Toast(message: s("Copied")) }
        ])

        try await page.specimens("面板关闭以后的提示 NoticeView", "同一个 Toast，在自己的窗口里，铺在弹出层那种更浓的玻璃上（popOpacity），直接浮在桌面上。",
                                 columns: [.rest(on: .desktop(.dark)), .rest(on: .desktop(.light))], rows: [
            SheetRow("已复制") { notice(s("Copied")) },
            SheetRow("已复制，按 ⌘V 粘贴") { notice(s("Copied. Press ⌘V to paste.")) }
        ])

        try await page.specimens("开关 MiniSwitch", "开是亮的一端（t1 轨道、coal 圆钮），不用 ember；关退在后面（l3 轨道、t2 圆钮）。",
                                 columns: SheetColumn.rest(on: [.sunken]), rows: [
            SheetRow("开") { MiniSwitch(isOn: true) },
            SheetRow("关") { MiniSwitch(isOn: false) }
        ])

        try await page.specimens("快捷键录制框 ShortcutRecorder", "静止时只有 t2 灰字；悬停字升到 t1、出现 l3 外框。改过的快捷键左边有「恢复默认」。录制中（ember 外框）要真的点开才出现，不列。",
                                 columns: SheetColumn.restAndHover(on: [.sunken]), rows: [
            SheetRow("默认") { ShortcutRecorder(settings: sample.settings(shortcut: .defaultShowPanel)) },
            SheetRow("改过") { ShortcutRecorder(settings: sample.settings(shortcut: HotKeyShortcut(keyCode: HotKeyShortcut.defaultShowPanel.keyCode, carbonModifiers: UInt32(cmdKey | optionKey)))) }
        ])

        try await page.specimens("分段切换 InspectorSegment", "检查器里 JSON 的「格式化 / 原始文本」：选中 l2、悬停 l1，不用系统强调色。",
                                 columns: SheetColumn.restAndHover(on: [.coal]), rows: [
            SheetRow("选中") { InspectorSegment(label: s("Formatted"), line: s("Formatted"), isSelected: true) {} },
            SheetRow("没选中") { InspectorSegment(label: s("Raw Text"), line: s("Raw Text"), isSelected: false) {} }
        ])

        try await page.specimens("浮在内容上的小控件 FloatingDisc", "raise 圆底加 l2 发丝线、t2 图标；指针移到它所在的卡片或气泡上才出现。",
                                 columns: SheetColumn.rest(on: [.glassCard(.dark), .glassCard(.light), .card]), rows: [
            SheetRow("改名") { Image(systemName: "square.and.pencil").font(.system(size: Theme.FontSize.subheadline, weight: .semibold)).floatingDisc() },
            SheetRow("展开预览") { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: Theme.FontSize.subheadline, weight: .semibold)).floatingDisc() }
        ])

        try await page.specimens("卡片信息行的标记", "图钉、收藏板圆点、截断标记、按住 ⌘ 时的键帽。",
                                 columns: SheetColumn.rest(on: [.glassCard(.dark), .glassCard(.light)]), rows: [
            SheetRow("图钉 PinMark") { PinMark(size: Theme.FontSize.subheadline).foregroundStyle(Theme.Text.t2) },
            SheetRow("收藏板圆点") { HStack(spacing: 8) { ForEach(PinboardColor.palette, id: \.self) { Circle().fill(PinboardColor.color(named: $0)).frame(width: 7, height: 7) } } },
            SheetRow("截断") { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: Theme.FontSize.subheadline, weight: .semibold)).foregroundStyle(Theme.Semantic.warn) },
            SheetRow("键帽 KeyCapView") { KeyCapView(symbol: "⌘1") }
        ])
    }

    /// The notice on its window's material, which follows the desktop under it.
    private static func notice(_ message: String) -> some View {
        NoticeBackdrop(message: message)
    }

    private static func chip(_ pinboard: Pinboard, selected: Bool) -> some View {
        TopPinboardButton(pinboard: pinboard, color: PinboardColor.color(named: pinboard.colorName), isSelected: selected, action: {})
            .frame(height: PanelLayout.toolbarHeight)
    }

    // MARK: Cards

    private static func cards(_ page: SheetPage, _ sample: Sample) async throws {
        page.section("卡片", "<code>ClipCard</code>，样例内容是固定的假数据。卡片本身是一块玻璃（glassCard），悬停和选中升到 glassCardRaised，选中加 ember 线。")
        let states: [(String, hovered: Bool, selected: Bool)] = [("静止", false, false), ("悬停", true, false), ("选中", false, true)]
        let metrics = CardMetrics(size: .small)
        let rows: [(String, Clip, Int?)] = [
            ("文字（显示来源应用名）", sample.text, nil),
            ("改过名的图片", sample.image, nil),
            ("链接（预览关着，默认）", sample.link, nil),
            ("链接 · 图标自带底色", sample.links[0], nil),
            ("链接 · 深色透明图标，垫底板", sample.links[1], nil),
            ("链接 · 彩色透明图标", sample.links[2], nil),
            ("置顶、在收藏板里", sample.pinnedInPinboard, nil),
            ("按住 ⌘ 时的序号", sample.text, 1)
        ]
        var html = "<tr><th></th>" + glasses.map { "<th colspan=\"3\">\($0.title)</th>" }.joined() + "</tr><tr><th></th>"
        html += String(repeating: states.map { "<th class=\"state\">\($0.0)</th>" }.joined(), count: glasses.count) + "</tr>"
        for (title, clip, number) in rows {
            html += "<tr><th class=\"row\">\(title)</th>"
            for ground in glasses {
                for state in states {
                    let card = SheetCard(item: clip, pinboard: sample.pinboard(of: clip), isSelected: state.selected, isHovered: state.hovered, metrics: metrics, number: number, now: sample.now)
                        .environment(\.clipFiles, sample.store.files)
                        .environment(\.linkPreviews, sample.linkPreviews)
                        .padding(12)
                        .background(ground.view)
                    html += "<td>\(try await page.image(card))</td>"
                }
            }
            html += "</tr>"
        }
        page.heading("内容与状态", "小号卡片。悬停时改名铅笔换下时间。链接的网站图标按图标判断要不要底板（<code>Favicon</code>），这里的图标是画出来的样例。")
        page.raw("<table class=\"specimens\">\(html)</table>")

        page.heading("三档尺寸", "按所在屏幕的高度选：低于 1200pt 小号，1200–1600pt 中号，更高大号。每档单独设计，不是整体缩放。")
        var sizes = ""
        for clip in [sample.text, sample.links[0]] {
            sizes += "<tr>"
            for size in CardMetrics.Size.allCases {
                let card = SheetCard(item: clip, pinboard: nil, isSelected: false, isHovered: false, metrics: CardMetrics(size: size), number: nil, now: sample.now)
                    .environment(\.clipFiles, sample.store.files)
                    .environment(\.linkPreviews, sample.linkPreviews)
                    .padding(12)
                    .background(SheetGround.glass(.dark).view)
                sizes += "<td style=\"vertical-align: top\">\(try await page.image(card))</td>"
            }
            sizes += "</tr>"
        }
        page.raw("<table class=\"specimens\">\(sizes)</table>")
    }

    // MARK: Surfaces

    private static func surfaces(_ page: SheetPage, _ sample: Sample) async throws {
        page.section("界面", "整块界面，用正式视图和假数据画出来。面板和提示的玻璃是材质压平以后的近似色，真实的样子随桌面变。")

        page.heading("状态菜单", "不透明的 card，分组凹进（docs/adr/menu-bar-and-settings.md）。三种状态：缺权限、平时、有新版本。")
        var menus = "<tr>"
        for (missing, update) in [(true, false), (false, false), (false, true)] {
            menus += "<td style=\"vertical-align: top\">\(try await page.image(sample.statusMenu(missing: missing, update: update).padding(12)))</td>"
        }
        page.raw("<table class=\"specimens\">\(menus)</tr></table>")

        for desktop in [SheetGround.Desktop.dark, .light] {
            page.heading("面板 · \(desktop.title)", "按 13 英寸 MacBook Air 默认分辨率的屏幕宽，小号卡片，选中第一张。搜索框画的是没有焦点的样子；面板出现时它总有焦点（l2 底、l3 线）。")
            page.raw(try await page.image(sample.panel(on: desktop)))
        }

        page.heading("空状态", "说最外层的原因：收藏板 → 类型 → 搜索文字。")
        var empties = "<tr>"
        let reasons: [PanelEmptyReason] = [.noHistory, .emptyPinboard(sample.pinboards[1].id), .noKind(.link), .noMatches]
        for reason in reasons {
            let view = PanelEmptyState(reason: reason, pinboardName: sample.pinboards[1].name, clearSearch: {}, showAll: {}, showAllTypes: {}, settings: sample.settings(shortcut: .defaultShowPanel))
                .frame(width: 300, height: CardMetrics(size: .small).height)
                .background(SheetGround.glass(.dark).view)
            empties += "<td>\(try await page.image(view))</td>"
        }
        page.raw("<table class=\"specimens\">\(empties)</tr></table>")

        page.heading("Peek 气泡", "按空格弹出的预览：不透明的 card；指针在气泡上时右上角出现展开提示。")
        page.raw(try await page.image(sample.peek().padding(24).background(SheetGround.glass(.dark).view)))

        page.heading("欢迎窗口", "首次启动、还没给辅助功能权限。coal 底，权限卡是 l1。")
        page.raw(try await page.image(sample.welcome()))
    }
}

/// A clip card with the focus binding a card needs, outside a panel. Hovered, it has the rename button over
/// its time, as the panel lays it (`PanelView`).
private struct SheetCard: View {
    let item: Clip
    let pinboard: Pinboard?
    let isSelected: Bool
    let isHovered: Bool
    let metrics: CardMetrics
    let number: Int?
    let now: Date
    @FocusState private var focus: PanelFocus?

    var body: some View {
        let renameButton = isHovered && number == nil
        ClipCard(item: item, pinboard: pinboard, isSelected: isSelected, isHovered: isHovered, searchQuery: "", metrics: metrics,
                 renameFocus: $focus, now: now, number: number, showsRenameButton: renameButton)
            .overlay(alignment: .topTrailing) {
                if renameButton { CardRenameButton(metrics: metrics) {} }
            }
    }
}

/// The sheet's made-up history, in a store of its own under a temporary directory: the same cards every
/// time, nothing read from the user's history or clipboard.
@MainActor
private struct Sample {
    /// The cards' times are measured against this: five minutes after they were copied.
    let now: Date
    let store: ClipStore
    let pinboards: [Pinboard]
    let text: Clip
    let image: Clip
    let link: Clip
    /// Links with a page title and a site icon, one of each kind of icon (`Favicon.Look`): its own
    /// background, a dark mark (on the plate), a colored mark.
    let links: [Clip]
    /// The links' titles and icons, handed to the cards: the sheet never looks a link up.
    let linkPreviews: [String: LinkPreview]
    let pinnedInPinboard: Clip
    let finderDestination: PasteDestination

    init() throws {
        let store = ClipStore(files: ClipFiles(root: makeTempDirectory()))
        let finder = "/System/Library/CoreServices/Finder.app"
        let han = AppInfo.language.hasPrefix("zh")
        // First, so they come last in the panel, after the cards the panel picture is about.
        let linked: [(url: String, title: String, host: String, icon: NSImage)] = [
            ("https://social.example/@lin_design/posts/1876543210987654321?s=20",
             han ? "林设计：“周末去看了新开的美术馆，展陈和灯光都做得很好，推荐大家去看看”" : "Lin Design: “Saw the new gallery this weekend: the lighting and the hang are wonderful. Go and see it.”",
             "social.example", Self.favicon(.ownBackground)),
            ("https://code.example/acme/widgets/issues/12",
             han ? "引导用户打开辅助功能权限 · Issue #12 · acme/widgets" : "Guide users to turn on Accessibility · Issue #12 · acme/widgets",
             "code.example", Self.favicon(.onPlate)),
            ("https://docs.example.com/guide/getting-started?lang=zh#install",
             han ? "快速上手 | 示例文档" : "Getting Started | Example Docs",
             "docs.example.com", Self.favicon(.bare))
        ]
        var previews: [String: LinkPreview] = [:]
        for link in linked.reversed() {
            store.add(text: link.url, sourceApp: "Safari", sourceAppPath: "/Applications/Safari.app")
            previews[link.url] = LinkPreview(metadata: LinkMetadata(title: link.title, host: link.host, iconFileName: nil),
                                             favicon: Favicon(image: link.icon))
        }
        linkPreviews = previews
        let imageID = UUID()
        let png = Self.screenshot()
        let stored = try ImageFiles.writeFiles(id: imageID, png: png, directory: store.files.imageDirectory)
        store.addPreparedImage(id: imageID, files: stored, contentHash: Clip.hash(png), sourceApp: "Finder", sourceBundleIdentifier: nil, sourceAppPath: finder, createdAt: Date())
        store.add(text: "https://github.com/jaywcjlove/PermissionFlow", sourceApp: "Safari", sourceAppPath: "/Applications/Safari.app")
        store.add(text: han ? "会议改到周四下午三点，地点不变。记得带上季度的数据。" : "The meeting moved to Thursday at 3 pm, same room. Bring the quarter's numbers.",
                  sourceApp: "Notes", sourceAppPath: "/System/Applications/Notes.app")
        store.add(text: "Hello, world. The quick brown fox jumps over the lazy dog.", sourceApp: "Finder", sourceAppPath: finder)
        let favorites = try #require(store.createPinboard(named: String(localized: "Favorites", bundle: .module), colorName: "yellow"))
        var boards = [favorites]
        for index in 2...4 {
            let next = PinboardColor.nextColorName(after: boards.map(\.colorName))
            boards.append(try #require(store.createPinboard(named: String(localized: "Pinboard \(index)", bundle: .module), colorName: next)))
        }
        pinboards = boards
        func find(_ prefix: String) throws -> Clip { try #require(store.items.first { $0.text.hasPrefix(prefix) }) }
        let image = try #require(store.items.first { $0.id == imageID })
        store.rename(image, to: han ? "设计稿" : "Mockup")
        let notes = try find(han ? "会议" : "The meeting")
        store.togglePin(notes)
        store.move(try find(han ? "会议" : "The meeting"), to: favorites)
        self.store = store
        now = Date().addingTimeInterval(300)
        self.image = try #require(store.items.first { $0.id == imageID })
        text = try find("Hello")
        link = try find("https://github.com")
        links = try linked.map { link in try #require(store.items.first { $0.text == link.url }) }
        pinnedInPinboard = try find(han ? "会议" : "The meeting")
        let running = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first)
        finderDestination = .app(PasteTargetSnapshot(application: running, processIdentifier: running.processIdentifier, localizedName: "Finder", focusedElement: nil, capturedAt: Date()))
    }

    /// A made-up site icon of each kind a card draws differently (`Favicon.Look`).
    static func favicon(_ look: Favicon.Look) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            let center = CGPoint(x: rect.midX, y: rect.midY)
            switch look {
            case .ownBackground:
                // Opaque to its edges, a light letter on dark.
                NSColor.black.setFill()
                rect.fill()
                let letter = NSAttributedString(string: "S", attributes: [.font: NSFont.systemFont(ofSize: 40, weight: .heavy), .foregroundColor: NSColor.white])
                letter.draw(at: CGPoint(x: center.x - letter.size().width / 2, y: center.y - letter.size().height / 2))
            case .onPlate:
                // A dark ring and dot on transparency.
                NSColor(white: 0.08, alpha: 1).setFill()
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 4, dy: 4))
                ring.append(NSBezierPath(ovalIn: rect.insetBy(dx: 14, dy: 14)).reversed)
                ring.fill()
                NSBezierPath(ovalIn: rect.insetBy(dx: 24, dy: 24)).fill()
            case .bare:
                // Three colored sectors round a blue dot, on transparency.
                for (index, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
                    color.setFill()
                    let sector = NSBezierPath()
                    sector.move(to: center)
                    sector.appendArc(withCenter: center, radius: 28, startAngle: CGFloat(90 + index * 120), endAngle: CGFloat(210 + index * 120))
                    sector.close()
                    sector.fill()
                }
                NSColor.white.setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: 18, dy: 18)).fill()
                NSColor.systemBlue.setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: 21, dy: 21)).fill()
            }
            return true
        }
    }

    func pinboard(of clip: Clip) -> Pinboard? {
        clip.pinboardID.flatMap { id in pinboards.first { $0.id == id } }
    }

    /// Settings of their own, not the user's: a suite made for the sheet.
    func settings(shortcut: HotKeyShortcut) -> AppSettings {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "TroveSheet-\(UUID().uuidString)")!)
        settings.shortcut = shortcut
        return settings
    }

    func statusMenu(missing: Bool, update: Bool) -> some View {
        let settings = settings(shortcut: missing
            ? HotKeyShortcut(keyCode: HotKeyShortcut.defaultShowPanel.keyCode, carbonModifiers: UInt32(cmdKey | optionKey))
            : .defaultShowPanel)
        let pasteboard = NSPasteboard.withUniqueName()
        let clips = ClipStore(files: ClipFiles(root: makeTempDirectory()))
        let monitor = ClipboardMonitor(store: clips, pasteboard: pasteboard)
        return StatusMenuView(
            settings: settings, openAtLogin: OpenAtLogin(item: FakeLoginItem(missing ? .needsApproval : update ? .on : .off), openSystemSettings: {}),
            monitor: monitor, screenshots: ScreenshotWatcher(store: clips), clipCount: store.items.count, version: "1.6.0", accessibilityTrusted: !missing,
            clipboardAccessNeedsAction: missing, shortcutRegistered: !missing, canCheckForUpdates: true,
            updateVersion: update ? "1.6.1" : nil, onShow: {}, onClearHistory: {}, onCheckUpdates: {}, onClose: {}, onGrantAccessibility: {},
            onAllowClipboardAccess: {}, onAllowScreenshotFolder: {}, onQuit: {}
        )
    }

    /// As wide as the panel on a 13-inch MacBook Air at its default resolution (1470pt): the screen's
    /// width less the panel's margins (`PanelController`).
    static let panelWidth: CGFloat = 1454

    func panel(on desktop: SheetGround.Desktop) -> some View {
        let model = PanelViewModel(store: store)
        model.cardSize = .small
        model.pasteDestination = finderDestination
        model.selectFirst()
        let actions = PanelActions(paste: { _ in }, copy: { _ in }, inspect: { _ in }, close: {}, reopen: {}, grantAccessibility: {})
        return PanelView(store: store, model: model, actions: actions)
            .environment(\.clipFiles, store.files)
            .environment(\.linkPreviews, linkPreviews)
            .frame(width: Self.panelWidth)
            .background(desktop.material.color, in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
    }

    func peek() -> some View {
        let model = PanelViewModel(store: store)
        model.selectedID = text.id
        let pop = PeekPopState()
        pop.hovering = true
        return PeekView(model: model, pop: pop, expand: { _ in })
            .environment(\.clipFiles, store.files)
    }

    func welcome() -> some View {
        WelcomeView(reason: .firstLaunch, shortcut: HotKeyShortcut.defaultShowPanel.symbols.joined(),
                    status: PermissionStatus(accessibilityGranted: false, clipboardAllowed: false), tryIt: TryItProgress(),
                    onGrantAccessibility: {}, onOpenClipboardSettings: {}, onDone: {})
    }

    /// A screenshot-like picture: a white page with a few gray rows.
    private static func screenshot() -> Data {
        let size = NSSize(width: 800, height: 500)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        NSColor(white: 0.86, alpha: 1).setFill()
        for row in 0..<6 { NSRect(x: 40, y: 420 - row * 64, width: 720 - row * 60, height: 22).fill() }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }
}

/// The notice as its window shows it: the window's material, flattened, under `NoticeView`.
private struct NoticeBackdrop: View {
    let message: String
    @Environment(\.sheetGround) private var ground

    var body: some View {
        let desktop: SheetGround.Desktop = if case .desktop(let shown) = ground { shown } else { .dark }
        NoticeView(message: message, generation: 0)
            .background(desktop.material.color, in: Capsule())
    }
}
