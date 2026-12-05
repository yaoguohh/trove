import AppKit
import Carbon
import SwiftUI
import Testing
@testable import Trove

/// Renders each surface and measures it (see `AuditCanvas`). Opt-in: runs only with
/// `TROVE_LAYOUT_AUDIT=<output directory>`, and writes `report.md` plus the renders there. The copy is
/// in whatever language Trove's string bundle resolves to; `scripts/audit-layout.sh` hands it a bundle
/// with one language and names that language in `TROVE_AUDIT_LANGUAGE`, which is checked.
@MainActor
@Suite(.serialized)
struct LayoutAuditTests {
    private static let output = ProcessInfo.processInfo.environment["TROVE_LAYOUT_AUDIT"].map {
        URL(fileURLWithPath: $0, isDirectory: true)
    }
    private static let language = ProcessInfo.processInfo.environment["TROVE_AUDIT_LANGUAGE"]
    private static let report = AuditReport()

    private static func prepare() throws -> URL? {
        guard let output else { return nil }
        if let language, AppInfo.language != language {
            throw AuditError.language(requested: language, resolved: AppInfo.language)
        }
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .darkAqua)
        return output
    }

    /// Where the panel shows for measuring: the built-in display, else any 2x one. On a 1x display
    /// text and shapes round to whole points, which reads as 0.5–2pt of misalignment.
    private static var retinaScreen: NSScreen? {
        NSScreen.screens.first { $0.backingScaleFactor >= 2 && $0.localizedName.contains("Built-in") }
            ?? NSScreen.screens.first { $0.backingScaleFactor >= 2 }
    }

    /// The test process's own icon is a folder; with `TROVE_AUDIT_ICON` the app icon is Trove's.
    /// Returns whether it is.
    private static func useTroveIcon() -> Bool {
        guard let trove = ProcessInfo.processInfo.environment["TROVE_AUDIT_ICON"].flatMap(NSImage.init(contentsOfFile:)) else { return false }
        NSApp.applicationIconImage = trove
        return true
    }

    /// The glass renders as flat gray off-screen; hiding it leaves the dark backdrop, which is close to
    /// what the glass looks like on screen. `hidden: false` shows it again.
    private static func hideGlass(in view: NSView, _ hidden: Bool = true) {
        for sub in view.subviews {
            if sub is NSVisualEffectView { sub.isHidden = hidden }
            hideGlass(in: sub, hidden)
        }
    }

    /// The bounds of a filled shape: horizontal edges along `row`, vertical edges along `column`, both
    /// away from the rounded corners.
    private static func shape(_ canvas: AuditCanvas, row: CGPoint, column: CGPoint, outside: RGB) -> Box {
        // The fill is read at `row`, near the shape's edge; the column may cross text or a divider.
        let fill = canvas.color(at: row)
        let h = canvas.extent(seed: row, outside: outside, fill: fill)
        let v = canvas.extent(seed: column, outside: outside, fill: fill)
        return Box(minX: h.minX, minY: v.minY, maxX: h.maxX, maxY: v.maxY)
    }

    /// A screenshot-like picture, wider than a card's body: a white page with a few gray rows.
    private static func samplePNG() -> Data {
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

    private static func sampleStore(root: URL) -> ClipStore {
        let store = ClipStore(files: ClipFiles(root: root))
        let finder = "/System/Library/CoreServices/Finder.app"
        // Copied five minutes ago, so its time reads "5 分钟前": the digit sits on the baseline, which a
        // time of all ideographs ("现在") doesn't show.
        let id = UUID()
        let png = samplePNG()
        if let stored = try? ImageFiles.writeFiles(id: id, png: png, directory: store.files.imageDirectory) {
            store.addPreparedImage(id: id, files: stored, contentHash: Clip.hash(png), sourceApp: "Finder", sourceBundleIdentifier: nil, sourceAppPath: finder, createdAt: Date().addingTimeInterval(-300))
        }
        // The one renamed card: its name in t1 semibold, where the others show their source app in t2.
        if let image = store.items.first(where: { $0.id == id }) {
            store.rename(image, to: AuditReport.hanCopy ? "设计稿" : "Mockup")
        }
        store.add(text: "https://github.com/jaywcjlove/PermissionFlow", sourceApp: "Finder", sourceAppPath: finder)
        store.add(text: "Hello, world. The quick brown fox jumps over the lazy dog.", sourceApp: "Finder", sourceAppPath: finder)
        store.add(text: "上面发现的问题要找专业标准设计，或者方案？或者是否存在标准组件？", sourceApp: "Finder", sourceAppPath: finder)
        // The pinboard a fresh install starts with, and one the user made, as the panel names them.
        store.createPinboard(named: sampleChipNames[0], colorName: "yellow")
        store.createPinboard(named: sampleChipNames[1], colorName: PinboardColor.nextColorName(after: ["yellow"]))
        return store
    }

    /// The sample's pinboards, in their chips' order.
    private static var sampleChipNames: [String] {
        [String(localized: "Favorites", bundle: .module), String(localized: "Pinboard \(2)", bundle: .module)]
    }

    // MARK: Panel

    /// Finder as the app Return pastes into, as the toolbar names it: it always runs, and the sample cards
    /// come from it. Its name is given, so the toolbar reads "Finder" in either language.
    private static func pastesIntoFinder() throws -> PasteDestination {
        let finder = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first)
        return .app(PasteTargetSnapshot(application: finder, processIdentifier: finder.processIdentifier, localizedName: "Finder", focusedElement: nil, capturedAt: Date()))
    }

    /// Every 2x display, the built-in one first: each may get a different card size.
    private static var retinaScreens: [NSScreen] {
        let screens = NSScreen.screens.filter { $0.backingScaleFactor >= 2 }
        return screens.filter { $0.localizedName.contains("Built-in") } + screens.filter { !$0.localizedName.contains("Built-in") }
    }

    /// The panel as Trove shows it, except that it stays up when another app becomes active or the mouse
    /// goes down elsewhere: the audit shows it on the real desktop, where the person at it may be working.
    private static func panelController(store: ClipStore) -> PanelController {
        let pasteboard = NSPasteboard.withUniqueName()
        let clipPasteboard = ClipPasteboard(store: store, monitor: ClipboardMonitor(store: store, pasteboard: pasteboard), pasteboard: pasteboard)
        return PanelController(store: store, pasteboard: clipPasteboard, dismissesOnOutsideActivity: false)
    }

    @Test func panel() async throws {
        guard let output = try Self.prepare() else { return }
        for (index, screen) in Self.retinaScreens.enumerated() {
            try await Self.measurePanel(on: screen, name: index == 0 ? "panel" : "panel-\(index + 1)", output: output)
        }
    }

    /// Right after a card is deleted: the toast left of ⋯, and the middle of the toolbar where it was.
    @Test func panelUndo() async throws {
        guard let output = try Self.prepare() else { return }
        let root = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Self.sampleStore(root: root)
        let controller = Self.panelController(store: store)
        controller.show(on: Self.retinaScreen)
        controller.model.pasteDestination = try Self.pastesIntoFinder()
        try await Task.sleep(for: .milliseconds(600))
        // As ⌦ does it: the selected card.
        let selected = try #require(controller.model.selectedItem)
        controller.model.delete(selected)
        try await Task.sleep(for: .milliseconds(600))
        let window = try #require(NSApp.windows.first { $0.isVisible && $0 is PanelWindow })
        let content = try #require(window.contentView)
        Self.hideGlass(in: content)
        let canvas = AuditCanvas(name: "panel-undo", view: content, backdrop: NSColor(Theme.Surface.coal))
        Self.report.section("面板 · 删除后的撤销提示", "删掉选中的卡片，回车去向「粘贴到 Finder」的左边出现轻提示。")
        Self.measureToolbar(canvas, toast: true, hint: .app)
        try canvas.write(to: output)
        try Self.report.write(to: output.appendingPathComponent("report.md"))
        controller.hide()
    }

    /// A type chosen and a pinboard selected: the type token in the search field, the placeholder that
    /// names the pinboard, the selected chip, and the row still centered.
    @Test func panelFilters() async throws {
        guard let output = try Self.prepare() else { return }
        let root = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Self.sampleStore(root: root)
        let board = try #require(store.pinboards.first)
        let image = try #require(store.items.first { $0.kind == .image })
        store.move(image, to: board)
        let controller = Self.panelController(store: store)
        controller.show(on: Self.retinaScreen)
        // After the show, which starts every presentation from the whole history; and without
        // Accessibility, which the toolbar says.
        controller.model.filter = ClipFilter(kind: .image, pinboardID: board.id)
        controller.model.pasteDestination = .clipboardOnly
        try await Task.sleep(for: .milliseconds(900))
        let window = try #require(NSApp.windows.first { $0.isVisible && $0 is PanelWindow })
        let content = try #require(window.contentView)
        Self.hideGlass(in: content)
        let canvas = AuditCanvas(name: "panel-filtered", view: content, backdrop: NSColor(Theme.Surface.coal))
        let report = Self.report
        report.section("面板 · 选了类型和收藏板", "类型「\(ClipKind.image.title)」是搜索框里的词元；收藏板「\(board.name)」选中，搜索只在它里面找，占位文字写它的名字。没有辅助功能权限，回车去向是「只复制」。")
        Self.measureToolbar(canvas, hasToken: true, selectedChip: 0, hint: .clipboardOnly)
        try canvas.write(to: output)

        // A new pinboard being named in its chip: the chip is the editor, on the active search field's
        // look, its default name selected.
        controller.model.filter = ClipFilter()
        controller.model.pasteDestination = .clipboard
        let made = try #require(controller.model.createPinboard())
        try await Task.sleep(for: .milliseconds(600))
        let naming = AuditCanvas(name: "panel-naming", view: content, backdrop: NSColor(Theme.Surface.coal))
        report.section("面板 · 新收藏板命名中", "「\(made.name)」刚建好，标签变成输入框，名字全选。没有可粘贴的应用，回车去向是「复制」。")
        Self.measureToolbar(naming, selectedChip: store.pinboards.count - 1, naming: true, hint: .clipboard)
        try naming.write(to: output)
        try report.write(to: output.appendingPathComponent("report.md"))
        controller.hide()
    }

    /// The toolbar row: the search field (with the type token when a type is chosen) and the pinboard
    /// chips, centered between an empty slot at the left as wide as ⋯ at the right. `hasToken`: a type
    /// is chosen. `selectedChip`: the chip with a fill, whose ends are then visible; `naming`: that chip
    /// is the name editor, its name selected (the selection's fill hides where the letters are). `toast`:
    /// the toast is up, left of where Return goes. `hint`: where Return goes, left of ⋯ (`PasteHint`).
    /// The chips are the sample's pinboards (`sampleChipNames`), then the one being named.
    private static func measureToolbar(_ canvas: AuditCanvas, hasToken: Bool = false, selectedChip: Int? = nil, naming: Bool = false, toast: Bool = false, hint: HintState? = nil) {
        let report = Self.report
        let W = canvas.size.width
        let inset = PanelLayout.inset
        let bar = PanelLayout.toolbarHeight
        let barMid = inset + bar / 2
        let toolbar = canvas.segments(in: CGRect(x: 4, y: inset - 3, width: W - 8, height: bar + 6), gap: 11)
        toolbar.forEach { canvas.mark($0) }
        let search = toolbar.first
        let more = toolbar.count > 1 ? toolbar.last : nil
        // Right to left: ⋯, where Return goes, the toast.
        let ends = 1 + (hint == nil ? 0 : 1) + (toast ? 1 : 0)
        let hintBox = hint != nil && toolbar.count > 2 ? toolbar[toolbar.count - 2] : nil
        let toastBox = toast && toolbar.count > ends ? toolbar[toolbar.count - ends] : nil
        let chips = toolbar.count > ends + 1 ? Array(toolbar[1..<(toolbar.count - ends)]) : []
        canvas.mark(CGRect(x: inset, y: inset, width: bar, height: bar), .systemTeal)
        canvas.mark(CGRect(x: W - inset - bar, y: inset, width: bar, height: bar), .systemTeal)
        let slotInk = canvas.ink(in: CGRect(x: inset - 2, y: inset - 2, width: bar + 4, height: bar + 4), minDiff: 10)
        report.check("左端占位（和 ⋯ 同宽）里的可见内容 宽", slotInk?.width ?? 0, 0)
        report.check("更多图标 中心 x（框中心）", more?.midX, W - inset - bar / 2)
        report.check("更多图标 中心 y", more?.midY, barMid)
        report.info("右端图标的可见边距", String(format: "%.1f（到面板边）", W - (more?.maxX ?? 0)))
        // The row's middle group: from the search field's left end to the last chip's right end. A chip
        // without a fill ends `chipPadding` past its name.
        if let search {
            let last = chips.indices.last
            let right = last.map { chips[$0].maxX + ($0 == selectedChip ? 0 : PanelLayout.chipPadding) } ?? search.maxX
            canvas.mark(CGRect(x: search.minX, y: inset - 2, width: right - search.minX, height: 1), .systemGreen)
            let name = chips.isEmpty ? "搜索框 中心 x（面板中线：没有收藏板）" : "搜索框到最后一个收藏板这一组 中心 x（面板中线：左端占位和 ⋯ 同宽）"
            // Ends at a name's ink, which keeps its own side bearing.
            report.check(name, (search.minX + right) / 2, W / 2, tolerance: last == nil || last == selectedChip ? 0.5 : AuditReport.glyphCenterTolerance)
        }
        if let search {
            let outside = canvas.background(of: CGRect(x: search.minX - 6, y: inset, width: 4, height: bar))
            let capsule = Self.shape(canvas, row: CGPoint(x: search.minX + 4, y: barMid), column: CGPoint(x: search.minX + 18, y: barMid), outside: outside)
            report.check("搜索框 顶", capsule.minY, inset)
            report.check("搜索框 底", capsule.maxY, inset + bar)
            let fill = canvas.color(at: CGPoint(x: capsule.minX + 6, y: barMid))
            // Inside the rounded ends, so the capsule's own hairline isn't measured as content.
            let parts = canvas.segments(in: CGRect(x: capsule.minX + 8, y: capsule.minY + 3, width: capsule.width - 16, height: capsule.height - 6), bg: fill, minDiff: 20, gap: 4)
            parts.forEach { canvas.mark($0, .systemYellow) }
            if parts.count >= 2 {
                let glass = parts[0]
                report.info("放大镜 可见左边距（到胶囊左缘）", String(format: "%.1f（框内边距 12，加上符号自带的留白）", glass.minX - capsule.minX))
                report.check("放大镜 中心 y", glass.midY, capsule.midY)
                var rest = Array(parts.dropFirst())
                // The type token: a capsule of its own fill, 4pt inside the field's top and bottom.
                let token = hasToken ? Self.measureToken(canvas, after: glass, capsule: capsule, fill: fill) : nil
                if let token { rest.removeAll { $0.minX < token.maxX } }
                if let first = rest.first {
                    // The whole placeholder, without the focused field's insertion point before it.
                    let placeholder = canvas.droppingInsertionPoint(rest.dropFirst().reduce(first) { $0.union($1) }, bg: fill)
                    canvas.mark(placeholder, .systemGreen)
                    let text = canvas.textLine(placeholder, bg: fill, han: AuditReport.hanCopy)
                    report.check("占位文字 字身中线 y", text.center, capsule.midY)
                    report.check("放大镜 中心 y（文字字身中线）", glass.midY, text.center)
                    if let token {
                        report.info("词元右缘到占位文字", String(format: "%.1f（间距 8，加上字形自带的留白）", placeholder.minX - token.maxX))
                    }
                    // The text box is 150 wide and starts the field's 12pt padding before the right end;
                    // a placeholder that fills the box was cut off.
                    report.atLeast("占位文字 右边距（没被截断：大于 12）", capsule.maxX - placeholder.maxX, 13)
                    report.info("占位文字 宽", String(format: "%.1f（文字框宽 150）", placeholder.width))
                }
            }
            canvas.crop(CGRect(x: search.minX - 8, y: 4, width: min(W - search.minX, 420), height: bar + 16), "search")
        }
        for (i, chip) in chips.enumerated() {
            let parts = canvas.segments(in: chip.rect.insetBy(dx: -1, dy: -1), gap: 3)
            let bg = canvas.background(of: chip.rect.insetBy(dx: -2, dy: -2))
            if i == selectedChip {
                // Its fill is the chip: the dot and the name are found against it.
                let fill = canvas.color(at: CGPoint(x: chip.minX + 4, y: barMid))
                report.check("收藏板 \(i + 1)（选中） 顶", chip.minY, inset)
                report.check("收藏板 \(i + 1)（选中） 底", chip.maxY, inset + bar)
                // Clear of the rounded ends, whose edges would read as content.
                let inner = canvas.segments(in: chip.rect.insetBy(dx: 6, dy: 6), bg: fill, minDiff: 20, gap: 3)
                guard inner.count >= 2 else { continue }
                report.check("收藏板 \(i + 1)（选中） 圆点左边距", inner[0].minX - chip.minX, PanelLayout.chipPadding)
                report.check("收藏板 \(i + 1)（选中） 圆点 中心 y", inner[0].midY, barMid)
                if naming {
                    report.info("收藏板 \(i + 1)（命名中） 宽", String(format: "%.1f（随名字变宽）", chip.width))
                } else if i < sampleChipNames.count {
                    // The name, all its words: "Pinboard 2" is two runs.
                    let name = inner.dropFirst(2).reduce(inner[1]) { $0.union($1) }
                    Self.checkTextMiddle(canvas, "收藏板 \(i + 1)（选中） 文字", box: name, bg: fill, text: sampleChipNames[i], font: TopPinboardButton.nameFont, reference: barMid, against: "工具栏中线")
                }
                continue
            }
            guard parts.count >= 2, i < sampleChipNames.count else { continue }
            report.check("收藏板 \(i + 1) 圆点 中心 y", parts[0].midY, barMid)
            let name = parts.dropFirst(2).reduce(parts[1]) { $0.union($1) }
            Self.checkTextMiddle(canvas, "收藏板 \(i + 1) 文字", box: name, bg: bg, text: sampleChipNames[i], font: TopPinboardButton.nameFont, reference: barMid, against: "工具栏中线")
        }
        if let hint {
            Self.measurePasteHint(canvas, hintBox, hint, after: toastBox ?? chips.last ?? search)
        }
        if toast {
            Self.measureToast(canvas, toastBox, after: chips.last ?? search, before: hintBox)
        }
        canvas.crop(CGRect(x: 0, y: 0, width: 120, height: 120), "left")
        canvas.crop(CGRect(x: W - 120, y: 0, width: 120, height: 80), "right")
    }

    /// What `PasteHint` shows, for its measurement.
    enum HintState {
        case app, clipboardOnly, clipboard

        var name: String {
            switch self {
            case .app: "回车去向「粘贴到 Finder」"
            case .clipboardOnly: "回车去向「只复制」"
            case .clipboard: "回车去向「复制」"
            }
        }

        /// Its words, as `PasteHint` judges them: the phrase and the app's name are one line.
        var line: String {
            switch self {
            case .app: String(localized: "Paste to", bundle: .module) + " Finder"
            case .clipboardOnly: String(localized: "Copy Only", bundle: .module)
            case .clipboard: String(localized: "Copy", bundle: .module)
            }
        }
    }

    /// Where Return goes, left of ⋯ (docs/DESIGN.md "间距"): its last glyph (↩) one spacing left of ⋯'s
    /// square, its text and its icon centered on the bar; Finder's icon 16pt where it pastes into Finder.
    private static func measurePasteHint(_ canvas: AuditCanvas, _ box: Box?, _ state: HintState, after left: Box?) {
        let report = Self.report
        let W = canvas.size.width
        let inset = PanelLayout.inset
        let bar = PanelLayout.toolbarHeight
        let barMid = inset + bar / 2
        let name = state.name
        guard let box else {
            report.check(name, nil, 0)
            return
        }
        let bg = canvas.background(of: CGRect(x: box.minX - 6, y: inset, width: 4, height: bar))
        let parts = canvas.segments(in: box.rect.insetBy(dx: -1, dy: -1), bg: bg, gap: 2.5)
        parts.forEach { canvas.mark($0, .systemYellow) }
        report.check("\(name) 右缘（⋯ 的方框左边一个间距）", box.maxX, W - inset - bar - PanelLayout.toolbarSpacing, tolerance: AuditReport.glyphTolerance)
        // The icon is the tallest part: Finder's, or the warn lock; the words are the first text part.
        let icon = state == .clipboard ? nil : parts.max { $0.height < $1.height }
        let words = parts.first { $0.rect != icon?.rect }
        if let icon {
            report.check("\(name) 图标 中心 y（工具栏中线）", icon.midY, barMid, tolerance: AuditReport.glyphCenterTolerance)
            if state == .app {
                report.check("\(name) 应用图标 可见边长", icon.width, PasteHint.iconSize, tolerance: 1)
            }
        }
        if let words {
            let fill = canvas.background(of: words.rect.insetBy(dx: -2, dy: -2))
            // The words before the icon ("Paste to"), or between the lock and ↩: all on one baseline.
            let end = state == .app ? (icon?.minX ?? box.maxX) : (parts.last?.minX ?? box.maxX)
            let phrase = parts.filter { $0.minX >= words.minX && $0.maxX <= end && $0.rect != icon?.rect }.reduce(words) { $0.union($1) }
            Self.checkTextMiddle(canvas, "\(name) 文字", box: phrase, bg: fill, text: state.line, font: TextButtonStyle.font, reference: barMid, against: "工具栏中线")
        } else {
            report.check("\(name) 文字", nil, 0)
        }
        if let left {
            report.atLeast("\(name) 左缘到左边一样东西（不挤、不压）", box.minX - left.maxX, PanelLayout.toolbarSpacing)
        }
        canvas.crop(CGRect(x: box.minX - 16, y: 0, width: W - box.minX + 16, height: bar + 2 * inset), "hint")
    }

    /// The toast left of where Return goes (docs/DESIGN.md "轻提示"), or of ⋯ without it: a capsule as tall
    /// as the toolbar, one spacing left of its neighbor, its text a button's padding inside it and centered
    /// on the bar; clear of the pinboards.
    private static func measureToast(_ canvas: AuditCanvas, _ box: Box?, after middle: Box?, before hint: Box?) {
        let report = Self.report
        let W = canvas.size.width
        let inset = PanelLayout.inset
        let bar = PanelLayout.toolbarHeight
        let barMid = inset + bar / 2
        guard let box else {
            report.check("轻提示", nil, 0)
            return
        }
        let outside = canvas.background(of: CGRect(x: box.minX - 6, y: inset, width: 4, height: bar))
        // Along the bar's middle near the left end, and down a column past the rounded end.
        let capsule = Self.shape(canvas, row: CGPoint(x: box.minX + 4, y: barMid), column: CGPoint(x: box.minX + bar / 2 + 2, y: barMid), outside: outside)
        canvas.mark(capsule, .systemTeal)
        report.check("轻提示 顶", capsule.minY, inset)
        report.check("轻提示 底", capsule.maxY, inset + bar)
        if let hint {
            // Against the hint's first glyph, which keeps its own side bearing.
            report.check("轻提示 右缘（回车去向左边一个间距）", capsule.maxX, hint.minX - PanelLayout.toolbarSpacing, tolerance: AuditReport.glyphTolerance)
        } else {
            report.check("轻提示 右缘（⋯ 的方框左边一个间距）", capsule.maxX, W - inset - bar - PanelLayout.toolbarSpacing)
        }
        let fill = canvas.color(at: CGPoint(x: capsule.minX + 6, y: barMid))
        // Inside the rounded ends, so the capsule's own hairline isn't read as text.
        if let text = canvas.ink(in: CGRect(x: capsule.minX + 5, y: capsule.minY + 3, width: capsule.width - 10, height: capsule.height - 6), bg: fill, minDiff: 20) {
            canvas.mark(text, .systemYellow)
            report.line("轻提示 文字左右边距（按钮内边距）", [("左", text.minX - capsule.minX), ("右", capsule.maxX - text.maxX)],
                        at: ControlButtonStyle.padding, tolerance: AuditReport.glyphTolerance)
            // The whole line is judged together ("Deleted · Undo ⌘Z").
            let line = "\(String(localized: "Deleted", bundle: .module)) · \(String(localized: "Undo", bundle: .module)) ⌘Z"
            Self.checkTextMiddle(canvas, "轻提示 文字", box: text, bg: fill, text: line, font: Toast.font, reference: barMid, against: "工具栏中线")
        } else {
            report.check("轻提示 文字", nil, 0)
        }
        if let middle {
            report.atLeast("轻提示 左缘到左边收藏板（不挤、不压）", capsule.minX - middle.maxX, PanelLayout.toolbarSpacing)
        }
        canvas.crop(CGRect(x: capsule.minX - 24, y: 0, width: W - capsule.minX + 24, height: bar + 2 * inset), "toast")
    }

    /// The type token in the search field, right of the magnifier: its capsule, its name and its ×.
    /// Returns the capsule.
    private static func measureToken(_ canvas: AuditCanvas, after glass: Box, capsule: Box, fill: RGB) -> Box? {
        let report = Self.report
        // The token's own fill begins one spacing (8) right of the magnifier's box, and its name 8 further;
        // the glyph's ink is a little inside its box, so this lands on the fill, left of the name.
        let seed = CGPoint(x: glass.maxX + 8 + 3, y: capsule.midY)
        let tokenFill = canvas.color(at: seed)
        // Both scans against the token's fill: the column runs through its name, whose strokes would
        // otherwise read as the shape.
        let row = canvas.extent(seed: seed, outside: fill, fill: tokenFill)
        let token = canvas.extent(seed: CGPoint(x: row.midX, y: capsule.midY), outside: fill, fill: tokenFill)
        let box = Box(minX: row.minX, minY: token.minY, maxX: row.maxX, maxY: token.maxY)
        canvas.mark(box, .systemTeal)
        let inset = (PanelLayout.toolbarHeight - PanelLayout.tokenHeight) / 2
        report.check("类型词元 顶（搜索框顶 + \(Int(inset))）", box.minY, capsule.minY + inset)
        report.check("类型词元 底（搜索框底 − \(Int(inset))）", box.maxY, capsule.maxY - inset)
        report.check("类型词元 中心 y（搜索框中线）", box.midY, capsule.midY)
        report.info("放大镜右缘到词元", String(format: "%.1f（间距 8，加上符号自带的留白）", box.minX - glass.maxX))
        // Clear of the rounded ends, whose edges would read as content.
        let parts = canvas.segments(in: CGRect(x: box.minX + 5, y: box.minY + 3, width: box.width - 10, height: box.height - 6), bg: tokenFill, minDiff: 20, gap: 3)
        parts.forEach { canvas.mark($0, .systemYellow) }
        guard parts.count >= 2, let clear = parts.last else { return box }
        let name = parts.dropLast().dropFirst().reduce(parts[0]) { $0.union($1) }
        report.check("类型词元 文字左边距（到词元左缘）", name.minX - box.minX, 8, tolerance: AuditReport.glyphTolerance)
        Self.checkTextMiddle(canvas, "类型词元 文字", box: name, bg: tokenFill, text: ClipKind.image.title, font: KindToken.nameFont, reference: box.midY, against: "词元中线")
        // The × is centered on a disc `tokenClearInset` inside the token's end.
        let disc = PanelLayout.tokenHeight - 2 * PanelLayout.tokenClearInset
        report.check("类型词元 × 中心 x（圆底中心）", clear.midX, box.maxX - PanelLayout.tokenClearInset - disc / 2, tolerance: AuditReport.glyphCenterTolerance)
        report.check("类型词元 × 中心 y（词元中线）", clear.midY, box.midY)
        return box
    }

    private static func measurePanel(on screen: NSScreen, name canvasName: String, output: URL) async throws {
        let root = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Self.sampleStore(root: root)
        // The newest card, pinned and in the second pinboard, shows both marks; it leads either way, so
        // every card keeps its place. Only here: a pinned card would lead the renders that add a clip to
        // be the first card (the long one, the peeks).
        store.togglePin(store.items[0])
        store.move(store.items[0], to: store.pinboards[1])
        let controller = Self.panelController(store: store)
        controller.show(on: screen)
        controller.model.pasteDestination = try Self.pastesIntoFinder()
        try await Task.sleep(for: .milliseconds(900))
        let window = try #require(NSApp.windows.first { $0.isVisible && $0 is PanelWindow })
        let content = try #require(window.contentView)
        Self.hideGlass(in: content)
        let canvas = AuditCanvas(name: canvasName, view: content, backdrop: NSColor(Theme.Surface.coal))
        let report = Self.report
        let W = canvas.size.width
        let H = canvas.size.height
        let inset = PanelLayout.inset
        let bar = PanelLayout.toolbarHeight
        let barMid = inset + bar / 2

        // Toolbar: an empty slot, the search field, the pinboard chips, more.
        report.section("面板 · 工具栏", "面板 \(Int(W))×\(Int(H))，在\(window.screen?.localizedName ?? "未知屏幕")（\(Int(window.screen?.backingScaleFactor ?? 0)) 倍）上。工具栏控件框高 \(Int(bar))，中线 y=\(Int(barMid))。回车粘贴到 Finder。")
        Self.measureToolbar(canvas, hint: .app)

        // Cards. They are panes of the glass, only a few levels off it, so they are found as whatever isn't
        // glass: across the row at mid-height, then down each one.
        let glassColor = canvas.color(at: CGPoint(x: 4, y: H / 2))
        // Clear of the panel's own hairline border.
        // A low threshold, so the anti-aliased half pixel at a card's faint edge still counts.
        let across = canvas.segments(in: CGRect(x: 4, y: H / 2 + 29, width: W - 8, height: 2), bg: glassColor, minDiff: 2, gap: 6, flatEdges: true)
        var cards: [Box] = []
        for column in across.prefix(4) {
            let down = canvas.segments(in: CGRect(x: column.midX - 1, y: inset + bar + 2, width: 2, height: H - inset - bar - 6), axis: .vertical, bg: glassColor, minDiff: 2, gap: 6, flatEdges: true)
            if let span = down.max(by: { $0.height < $1.height }) {
                cards.append(Box(minX: column.minX, minY: span.minY, maxX: column.maxX, maxY: span.maxY))
            }
        }
        try #require(cards.count == 4)
        let metrics = CardMetrics(size: .init(screenHeight: screen.frame.height))
        let gap = PanelLayout.inset
        report.section("面板 · 卡片", "\(metrics.size) 号卡片，" + String(format: "%.0f×%.0f，左右和底边内边距 %.0f，信息行 %.0f（来源图标），行上下各 %.0f，卡片间距 %.0f。", metrics.width, metrics.height, metrics.contentInset, metrics.iconSize, metrics.metaSpace, gap))
        cards.forEach { canvas.mark($0, .systemTeal) }
        report.info("工具栏这一行的实际高度", String(format: "%.1f（卡片顶 − 12 − 12）", cards[1].minY - 2 * inset))
        report.check("卡片 顶（搜索框底 + 12）", cards[1].minY, inset + bar + inset)
        report.check("卡片 底到面板底", H - cards[1].maxY, inset)
        report.check("卡片 高", cards[1].height, metrics.height)
        report.check("第一张卡（选中） 左", cards[0].minX, inset)
        report.check("选中卡片 宽（描边画在边内）", cards[0].width, metrics.width)
        report.check("卡片间距", cards[2].minX - cards[1].maxX, gap)

        // The selected card's accent hairline runs through its corners; its insides match the others.
        let cardInset = metrics.contentInset
        for (index, card) in cards.enumerated() where index > 0 {
            let name = ["卡片 1（中文，选中）", "卡片 2（英文）", "卡片 3（链接）", "卡片 4（图片，改过名）"][index]
            // The renamed card shows its name, the others their source app's ("Finder", Latin in both
            // languages).
            let renamed = index == 3
            let space = metrics.metaSpace
            // The meta row: source icon and name at the left, the time at the right, each read against the
            // card right beside it.
            let rowMid = card.minY + space + metrics.iconSize / 2
            let iconBg = canvas.color(at: CGPoint(x: card.minX + 6, y: rowMid))
            let icon = canvas.ink(in: CGRect(x: card.minX + 4, y: card.minY + space - 3, width: cardInset + metrics.iconSize - 1, height: metrics.iconSize + 6), bg: iconBg, minDiff: 20)
            let restX = (icon?.maxX ?? card.minX + cardInset + metrics.iconSize) + 2
            let rowBg = canvas.color(at: CGPoint(x: restX + 1, y: rowMid))
            let parts = canvas.segments(in: CGRect(x: restX, y: card.minY + space - 3, width: card.maxX - 4 - restX, height: metrics.iconSize + 6), bg: rowBg, minDiff: 40, gap: 4)
            canvas.mark(icon)
            parts.forEach { canvas.mark($0) }
            let title = parts.first
            let time = parts.count > 1 ? parts.last : nil
            report.check("\(name) 来源图标 左（内边距）", icon.map { $0.minX - card.minX }, cardInset)
            report.check("\(name) 来源图标 顶（行上方间距）", icon.map { $0.minY - card.minY }, space)
            // Small icon sizes come from the icon's own small bitmaps, drawn with less margin.
            report.check("\(name) 来源图标 可见边长", icon?.width, metrics.iconSize, tolerance: 1)
            if let title, let icon {
                // The row's words, name and time, as the card judges them; the name's font sets the lift.
                let item = store.items[index]
                let line = ClipCardMetaRow.line(of: item, sourceName: "Finder", time: ClipCardMetaRow.time(of: item, relativeTo: .now))
                let font = NSFont.systemFont(ofSize: metrics.nameSize, weight: renamed ? .semibold : .medium)
                Self.checkTextMiddle(canvas, "\(name) 名称", box: title, bg: rowBg, text: line, shown: renamed ? item.name : "Finder", font: font, reference: icon.midY, against: "来源图标中心")
            } else {
                report.check("\(name) 名称", nil, 0)
            }
            // The name's color where its strokes cover whole pixels: t1 for a name the user gave, t2 for
            // the source app's.
            let nameColor = RGB(NSColor(renamed ? Theme.Text.t1 : Theme.Text.t2))
            if let title {
                let ink = canvas.strongest(in: title, from: rowBg)
                report.check("\(name) 名称颜色 与 \(renamed ? "t1" : "t2") 的色差（\(ink.hex)）", ink.distance(to: nameColor), 0, tolerance: 12)
            }
            report.check("\(name) 时间 右（内边距）", time.map { card.maxX - $0.maxX }, cardInset, tolerance: AuditReport.glyphTolerance)
            // Name and time on one baseline. In Latin, the name's baseline against the time's leading digit
            // ("5 min ago"). Han characters have no baseline: the bottoms of their faces, the name's ("设计稿")
            // against the time's ("5分钟前"). A face drops below the baseline in proportion to its size, so
            // the larger name's bottom sits that much lower.
            if index == 3, let time, let title {
                if AuditReport.hanCopy {
                    let drop = AuditCanvas.hanFaceDrop * (metrics.nameSize - metrics.detailSize)
                    report.check("\(name) 时间 字面底边（名称字面底边）", canvas.textLine(time, bg: rowBg, han: true).baseline, canvas.textLine(title, bg: rowBg, han: true).baseline - drop)
                } else if let digit = canvas.ink(in: CGRect(x: time.minX - 1, y: time.minY - 1, width: 6, height: time.height + 2), bg: rowBg, minDiff: 40) {
                    report.check("\(name) 时间 基线（名称基线）", digit.maxY, canvas.textLine(title, bg: rowBg).baseline)
                }
            }
            report.info("\(name) 信息行占高", String(format: "%.1f（顶边到图标底，再加行下间距 %.1f）", (icon?.maxY ?? 0) - card.minY + space, space))

            let rowBottom = card.minY + space + metrics.iconSize
            let body = CGRect(x: card.minX + 4, y: rowBottom + 2, width: card.width - 8, height: card.maxY - rowBottom - 6)
            let bodyBg = canvas.color(at: CGPoint(x: card.minX + 6, y: rowBottom + space / 2))
            let bodyInk = canvas.segments(in: body, axis: .vertical, bg: bodyBg, minDiff: 40, gap: 3)
            let firstBody = bodyInk.first.flatMap { canvas.segments(in: $0.rect.insetBy(dx: -1, dy: -1), bg: bodyBg, minDiff: 40, gap: 5).first }
            canvas.mark(firstBody, .systemYellow)
            if index == 1 {
                report.info("\(name) 信息行到正文", String(format: "可见间隔 %.1f（相隔 %.0f，加上行高里字形上方的空白）", (bodyInk.first?.minY ?? 0) - rowBottom, space))
            }
            if index == 3, let picture = bodyInk.first {
                // The picture: rounded and outlined at its fitted size, at the body's top-left.
                canvas.mark(picture, .systemYellow)
                report.line("\(name) 信息行上下间距", [("上（顶边到图标）", icon.map { $0.minY - card.minY }), ("下（图标到图片）", icon.map { picture.minY - $0.maxY })], at: space)
                report.line("\(name) 左缘（距卡片左缘）", [("来源图标", icon.map { $0.minX - card.minX }), ("图片", picture.minX - card.minX)], at: cardInset)
                report.check("\(name) 图片 宽（填满内容宽）", picture.width, card.width - 2 * cardInset)
            }
            if index == 1 {
                report.line("\(name) 左缘（距卡片左缘）", [("来源图标", icon.map { $0.minX - card.minX }), ("正文", firstBody.map { $0.minX - card.minX })], at: cardInset, tolerance: AuditReport.glyphTolerance)
            }
            if index == 2 {
                // The link's site icon: a tinted rounded square with a link glyph. A thin strip near its
                // left edge, above the URL line, finds it vertically; the shape scan then gives its edges.
                // Seeded where the layout puts it (the body's top-left); the scan finds its edges against
                // the card just left of it.
                let left = card.minX + cardInset
                let seedY = rowBottom + space + metrics.siteIconSize / 2
                let beside = canvas.color(at: CGPoint(x: left - 5, y: seedY))
                let square = Self.shape(canvas, row: CGPoint(x: left + 3, y: seedY), column: CGPoint(x: left + metrics.siteIconSize / 2, y: seedY), outside: beside).rect
                let squareFill = canvas.color(at: CGPoint(x: square.minX + 3, y: square.midY))
                let glyph = canvas.ink(in: square.insetBy(dx: 2, dy: 2), bg: squareFill, relative: 0.35)
                canvas.mark(square, .systemTeal)
                canvas.mark(glyph)
                report.check("链接图标 字形中心 x（方块中心）", glyph?.midX, square.midX)
                report.check("链接图标 字形中心 y（方块中心）", glyph?.midY, square.midY)
                let heroArea = CGRect(x: square.maxX + 4, y: square.minY - 4, width: card.maxX - square.maxX - 18, height: square.height + 8)
                let heroBg = canvas.color(at: CGPoint(x: square.maxX + 3, y: square.midY))
                let hero = canvas.segments(in: heroArea, axis: .vertical, bg: heroBg, minDiff: 40, gap: 2).first
                canvas.mark(hero, .systemYellow)
                if let hero {
                    let title = LinkCardText.make(rawURL: store.items[index].text, metadata: nil).primary
                    Self.checkTextMiddle(canvas, "链接标题首行", box: hero, bg: heroBg, text: title, font: .systemFont(ofSize: metrics.titleSize, weight: .semibold), reference: square.midY, against: "图标中心")
                } else {
                    report.check("链接标题首行", nil, 0)
                }
                // The URL line: the first line below the icon (a long title wraps beside the icon).
                let route = bodyInk.first { $0.minY > square.maxY + 1 }.flatMap { canvas.segments(in: $0.rect.insetBy(dx: -1, dy: -1), bg: bodyBg, minDiff: 30, gap: 5).first }
                report.line("链接卡 左缘（距卡片左缘）", [("来源图标", icon.map { $0.minX - card.minX }), ("图标方块", square.minX - card.minX), ("网址行", route.map { $0.minX - card.minX })], at: cardInset, tolerance: AuditReport.glyphTolerance)
            }
            canvas.crop(CGRect(x: card.minX - 8, y: card.minY - 8, width: card.width + 16, height: card.height + 16), "card\(index + 1)")
        }
        Self.measureCardMarks(canvas, card: cards[0], metrics: metrics, name: "卡片 1（中文，选中，置顶且在收藏板 2）")
        canvas.crop(CGRect(x: cards[0].minX - 8, y: cards[0].minY - 8, width: cards[0].width + 16, height: cards[0].height + 16), "card1")
        Self.measureBodyLines(canvas, card: cards[0], metrics: metrics, name: "卡片 1（中文，选中）", han: true)
        Self.measureBodyLines(canvas, card: cards[1], metrics: metrics, name: "卡片 2（英文）", han: false)
        try canvas.write(to: output)

        // ⌘ held: each card in view shows its number in place of the time.
        controller.model.showCardNumbers(true)
        try await Task.sleep(for: .milliseconds(500))
        let numbered = AuditCanvas(name: canvasName + "-numbers", view: content, backdrop: NSColor(Theme.Surface.coal))
        report.section("面板 · 按住 ⌘ 的序号", "露出一半以上的卡从左数依次编号，键帽「⌘1」…换下时间，和时间一样贴着内边距，居中在名称的字高中线上（同来源图标）。")
        Self.measureCardNumbers(numbered, cards: cards, metrics: metrics)
        numbered.crop(CGRect(x: cards[0].minX - 8, y: cards[0].minY - 8, width: cards[0].width * 2 + gap + 16, height: metrics.iconSize + 2 * metrics.metaSpace + 16), "row")
        try numbered.write(to: output)
        try report.write(to: output.appendingPathComponent("report.md"))
        controller.hide()
    }

    /// The key caps "⌘1"… at the end of each card's meta row while ⌘ is held: a filled shape with a faint
    /// edge, measured by its flat edges against the card; its right edge on the card's inset, its middle
    /// on the source icon's.
    private static func measureCardNumbers(_ canvas: AuditCanvas, cards: [Box], metrics: CardMetrics) {
        let report = Self.report
        let space = metrics.metaSpace
        let inset = metrics.contentInset
        var found = 0
        for (index, card) in cards.enumerated() {
            let rowMid = card.minY + space + metrics.iconSize / 2
            let iconBg = canvas.color(at: CGPoint(x: card.minX + 6, y: rowMid))
            let icon = canvas.ink(in: CGRect(x: card.minX + inset - 4, y: card.minY + space - 3, width: metrics.iconSize + 8, height: metrics.iconSize + 6), bg: iconBg, minDiff: 20)
            // From 42 in (the first card's pinboard dot ends 44 in) to 8 in, clear of the selected card's
            // stroke at its corner.
            let end = CGRect(x: card.maxX - 42, y: card.minY + space - 3, width: 34, height: metrics.iconSize + 6)
            let bg = canvas.color(at: CGPoint(x: end.minX + 1, y: rowMid))
            guard let cap = canvas.ink(in: end, bg: bg, minDiff: 4, relative: 0, flatEdges: true) else {
                report.check("卡片 \(index + 1) 序号键帽", nil, 0)
                continue
            }
            found += 1
            canvas.mark(cap, .systemTeal)
            report.check("卡片 \(index + 1) 序号键帽 右（内边距）", card.maxX - cap.maxX, inset)
            report.check("卡片 \(index + 1) 序号键帽 中心 y（来源图标中心）", cap.midY, icon?.midY ?? 0, tolerance: AuditReport.glyphCenterTolerance)
            report.info("卡片 \(index + 1) 序号键帽 宽×高", String(format: "%.1f×%.1f（高 19）", cap.width, cap.height))
        }
        report.check("有序号的卡片数（四张都在视野里）", Double(found), Double(cards.count), tolerance: 0)
    }

    /// A card that is pinned and in a pinboard (docs/DESIGN.md "卡片"): its meta row has the name, the
    /// pin, the pinboard's dot and the time, the two marks centered on the name's capitals as the source
    /// icon is.
    private static func measureCardMarks(_ canvas: AuditCanvas, card: Box, metrics: CardMetrics, name: String) {
        let report = Self.report
        let space = metrics.metaSpace
        let inset = metrics.contentInset
        let rowMid = card.minY + space + metrics.iconSize / 2
        let iconBg = canvas.color(at: CGPoint(x: card.minX + 6, y: rowMid))
        // From 4pt left of the icon: nearer the card's edge, the selected card's ember stroke curves
        // through the row's top at the corner.
        let icon = canvas.ink(in: CGRect(x: card.minX + inset - 4, y: card.minY + space - 3, width: metrics.iconSize + 8, height: metrics.iconSize + 6), bg: iconBg, minDiff: 20)
        let restX = (icon?.maxX ?? card.minX + inset + metrics.iconSize) + 2
        let rowBg = canvas.color(at: CGPoint(x: restX + 1, y: rowMid))
        // Short of the card's right edge by 8: the selected card's ember stroke curves into the row's
        // height at its corner (2.5–5.5pt in), the time ends `contentInset` in.
        let parts = canvas.segments(in: CGRect(x: restX, y: card.minY + space - 3, width: card.maxX - 8 - restX, height: metrics.iconSize + 6), bg: rowBg, minDiff: 40, gap: 4)
        canvas.mark(icon)
        parts.forEach { canvas.mark($0) }
        // Name, pin, dot, time.
        let marks = parts.count == 4 ? Array(parts[1...2]) : []
        report.check("\(name) 信息行的段数（名称、图钉、圆点、时间）", Double(parts.count), 4)
        guard marks.count == 2, let icon, let time = parts.last else { return }
        let (pin, dot) = (marks[0], marks[1])
        report.check("\(name) 图钉 中心 y（来源图标中心）", pin.midY, icon.midY, tolerance: AuditReport.glyphCenterTolerance)
        report.check("\(name) 圆点 中心 y（来源图标中心）", dot.midY, icon.midY, tolerance: AuditReport.glyphCenterTolerance)
        report.info("\(name) 圆点 可见宽×高", String(format: "%.1f×%.1f（框 7）", dot.width, dot.height))
        let dotColor = canvas.strongest(in: dot, from: rowBg)
        report.info("\(name) 圆点颜色", "\(dotColor.hex)（收藏板 2 的颜色）")
        report.info("\(name) 可见间隔：图钉到圆点 / 圆点到时间", String(format: "%.1f / %.1f（间距 6，加上符号和字形自带的留白）", dot.minX - pin.maxX, time.minX - dot.maxX))
        report.check("\(name) 时间 右（内边距）", card.maxX - time.maxX, inset, tolerance: AuditReport.glyphTolerance)
    }

    /// A text card's body lines (docs/DESIGN.md "卡片"): `bodyLines.pitch` apart, about 1.5 times the body
    /// size. A body too long for the card (`full`) shows `bodyLineLimit` whole lines, the last above the
    /// bottom inset. Latin lines are compared by baseline. Han lines by the tops of their faces: a line's
    /// punctuation (，？) sits lower than the characters, so the bottoms vary with what a line ends on.
    private static func measureBodyLines(_ canvas: AuditCanvas, card: Box, metrics: CardMetrics, name: String, han: Bool, full: Bool = false) {
        let report = Self.report
        let top = card.minY + metrics.metaSpace * 2 + metrics.iconSize
        let area = CGRect(x: card.minX + metrics.contentInset - 2, y: top, width: metrics.width - 2 * metrics.contentInset + 4, height: card.maxY - 3 - top)
        let bg = canvas.color(at: CGPoint(x: card.minX + 6, y: top + 4))
        let bands = canvas.segments(in: area, axis: .vertical, bg: bg, minDiff: 40, gap: 3)
        bands.forEach { canvas.mark($0, .systemYellow) }
        let rows = bands.map { han ? $0.minY : canvas.textLine($0, bg: bg).baseline }
        if let first = rows.first, let last = rows.last, rows.count > 1 {
            report.check("\(name) 正文行距（\(rows.count) 行，\(han ? "字面顶边" : "基线")）", (last - first) / Double(rows.count - 1), metrics.bodyLines.pitch, tolerance: han ? 1 : 0.5)
        } else {
            report.check("\(name) 正文行距", nil, metrics.bodyLines.pitch)
        }
        guard full else { return }
        report.check("\(name) 正文行数（放得下的整行）", Double(bands.count), Double(metrics.bodyLineLimit), tolerance: 0)
        let bottom = top + metrics.contentHeight
        report.atLeast("\(name) 末行墨迹底到正文区底", bands.last.map { bottom - $0.maxY }, 0)
        report.info("\(name) 末行行框底到正文区底", String(format: "%.1f（%d 行共 %.0f，正文区高 %.0f）", metrics.contentHeight - metrics.bodyLines.height(of: bands.count), bands.count, metrics.bodyLines.height(of: bands.count), metrics.contentHeight))
    }

    // MARK: Rows

    /// One row's content: its filled container, when the row has one, and the runs inside it.
    private struct Row {
        var band: Box
        var container: Box?
        var parts: [Box]
        var bg: RGB
    }

    /// Splits `area` into rows, then each row into runs. A row whose left edge is filled top to bottom
    /// is a button or banner; its runs are measured against its own fill.
    private static func rows(_ canvas: AuditCanvas, in area: CGRect, outside: RGB, rowGap: Double = 2, gap: Double = 5) -> [Row] {
        canvas.segments(in: area, axis: .vertical, bg: outside, minDiff: 8, gap: rowGap).map { band in
            // A fill spans the whole band, so both of its ends are filled top to bottom.
            let left = band.minX + 1.5
            let right = band.maxX - 1.5
            let filled = [left, right].allSatisfy { x in
                [0.3, 0.5, 0.7].allSatisfy { canvas.color(at: CGPoint(x: x, y: band.minY + band.height * $0)).distance(to: outside) > 8 }
            }
            if filled, band.height >= 14 {
                let container = shape(canvas, row: CGPoint(x: left, y: band.midY), column: CGPoint(x: band.midX, y: band.midY), outside: outside)
                let fill = canvas.color(at: CGPoint(x: container.minX + 4, y: container.midY))
                // Inset past the rounded ends so the container's own hairline isn't content.
                let parts = canvas.segments(in: container.rect.insetBy(dx: 6, dy: 2), bg: fill, minDiff: 25, gap: gap)
                return Row(band: band, container: container, parts: parts, bg: fill)
            }
            let parts = canvas.segments(in: band.rect.insetBy(dx: -1, dy: -1), bg: outside, minDiff: 25, gap: gap)
            return Row(band: band, container: nil, parts: parts, bg: outside)
        }
    }

    private static func describe(_ rows: [Row], in report: AuditReport) {
        for (i, row) in rows.enumerated() {
            let parts = row.parts.map { String(format: "%.1f–%.1f", $0.minX, $0.maxX) }.joined(separator: "，")
            let box = row.container.map { String(format: "底 %.1f–%.1f × %.1f–%.1f；", $0.minX, $0.maxX, $0.minY, $0.maxY) } ?? ""
            report.info(String(format: "行 %d（y %.1f–%.1f）", i, row.band.minY, row.band.maxY), box + "内容 x " + parts)
        }
    }

    // MARK: Text centering

    /// Checks a line of text against what it is centered on (`reference`: an icon's center, a box's middle
    /// line) by the band it reads as, decided as the view decides it: `InkBand` of `text`, the words of the
    /// whole line (docs/DESIGN.md "对齐", ADR 0031). `box` is the ink of the line, or of the run on it that
    /// shows it best; `shown`, that run's words when they aren't all of `text`. Chinese: the middle of its
    /// face. Latin: from the baseline read off the render, up half the font's cap height (capitals and
    /// digits, or a Latin run on a line that reads as Chinese, like the card row "Finder 5分钟前") or half
    /// its x-height (mostly lowercase, which the view raises for it). Latin lines also list both middles
    /// (ℹ︎), the figures the rule was decided on. Below the reference is positive. Returns the middle checked.
    @discardableResult
    private static func checkTextMiddle(_ canvas: AuditCanvas, _ name: String, box: Box, bg: RGB, text: String, shown: String? = nil, font: NSFont, reference: Double, against: String) -> Double {
        let band = InkBand(of: text)
        guard band != .face || InkBand(of: shown ?? text) != .face else {
            let middle = canvas.textLine(box, bg: bg, han: true).center
            report.check("\(name) 字身中线 y（\(against)）", middle, reference, tolerance: AuditReport.glyphCenterTolerance)
            return middle
        }
        let baseline = canvas.textLine(box, bg: bg).baseline
        let capMiddle = baseline - font.capHeight / 2
        let xMiddle = baseline - font.xHeight / 2
        let raised = band == .xHeight
        let middle = raised ? xMiddle : capMiddle
        canvas.mark(CGRect(x: box.minX, y: middle - 0.25, width: box.width, height: 0.5), .systemPurple)
        report.check("\(name) \(raised ? "x 高中线" : "大写中线") y（\(against)）", middle, reference, tolerance: AuditReport.glyphCenterTolerance)
        report.info("\(name) 西文两条中线", String(format: "「%@」%@：对%@，大写中线 %+.2f，x 高中线 %+.2f（%g pt）", text, raised ? "上移" : "不移", against, capMiddle - reference, xMiddle - reference, font.pointSize))
        return middle
    }

    // MARK: Status menu

    /// The status menu as Trove shows it, on screen. `missing`: both permissions missing, and a shortcut
    /// another app owns that isn't the default, so the shortcut row has its second line and its reset
    /// button. Otherwise everything is granted and the shortcut is the default: the menu at rest.
    /// `updateVersion`: a scheduled check found that version, so the header offers it. `openAtLogin`: what
    /// the system says of Trove as a login item, from a fake one; this machine's login items aren't read.
    private static func showStatusMenu(missing: Bool, updateVersion: String? = nil, openAtLogin: LoginItemStatus) async throws -> (window: KeyablePanel, settings: AppSettings) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "TroveAudit-\(UUID().uuidString)")!)
        if missing {
            settings.shortcut = HotKeyShortcut(
                keyCode: HotKeyShortcut.defaultShowPanel.keyCode,
                carbonModifiers: UInt32(cmdKey | optionKey)
            )
        }
        // Recording, on a pasteboard of its own: the audit doesn't read the user's.
        let pasteboard = NSPasteboard.withUniqueName()
        let monitor = ClipboardMonitor(store: ClipStore(files: ClipFiles(root: makeTempDirectory())), pasteboard: pasteboard)
        let view = StatusMenuView(
            settings: settings, openAtLogin: OpenAtLogin(item: FakeLoginItem(openAtLogin), openSystemSettings: {}), monitor: monitor, clipCount: 3, version: "1.3.0", accessibilityTrusted: !missing,
            clipboardAccessNeedsAction: missing, shortcutRegistered: !missing, canCheckForUpdates: true,
            updateVersion: updateVersion, onShow: {}, onClearHistory: {}, onCheckUpdates: {}, onClose: {}, onGrantAccessibility: {},
            onAllowClipboardAccess: {}, onQuit: {}
        )
        let hosting = NSHostingController(rootView: view)
        let size = hosting.view.fittingSize
        let window = KeyablePanel(contentRect: NSRect(x: 300, y: 300, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentViewController = hosting
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .popUpMenu
        // On every Space, as the panel is, so switching Spaces doesn't leave it behind.
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // A panel hides while its app is inactive, and the test process never is active.
        window.hidesOnDeactivate = false
        window.orderFront(nil)
        try await Task.sleep(for: .milliseconds(700))
        return (window, settings)
    }

    /// The status menu's group cards, top to bottom. Found down a column 7pt inside their left edge,
    /// where the 8pt corner has curved to within 0.1pt of straight and the row icons haven't started;
    /// then each is widened to its full extent. The header's app icon crosses the column too, but it
    /// is narrow. A line across a row stops short at anything the color of the backdrop, such as a
    /// switch's `coal` knob, so the card's width is the widest of its lines, every 2pt below its
    /// corners.
    private static func statusMenuGroups(_ canvas: AuditCanvas) -> [Box] {
        let x = StatusMenuView.Layout.groupInset + 7
        let corner = Theme.Radius.control
        let outside = canvas.backdrop
        return canvas.segments(in: CGRect(x: x - 0.5, y: 0, width: 1, height: canvas.size.height), axis: .vertical, bg: outside, minDiff: 4, gap: 2)
            .compactMap { band in
                guard band.height > 2 * corner + 4 else { return nil }
                let lines = stride(from: band.minY + corner, through: band.maxY - corner, by: 2)
                    .map { canvas.extent(seed: CGPoint(x: x, y: $0), outside: outside) }
                guard let minX = lines.map(\.minX).min(), let maxX = lines.map(\.maxX).max(),
                      maxX - minX > canvas.size.width / 2 else { return nil }
                return Box(minX: minX, minY: band.minY, maxX: maxX, maxY: band.maxY)
            }
    }

    /// The header's parts, left to right: the app icon, "Trove" over the clip count, the update pill when
    /// there is one, the show button's glyph. `group` is the first group card, under the header.
    private static func statusMenuHeader(_ canvas: AuditCanvas, above group: Box) -> [Box] {
        canvas.segments(in: CGRect(x: 3, y: 3, width: canvas.size.width - 6, height: group.minY - 4), bg: canvas.backdrop, minDiff: 25, gap: 5)
    }

    /// The version the menu offers when measured with an update waiting.
    private static let auditUpdateVersion = "1.3.1"

    @Test func statusMenu() async throws {
        guard let output = try Self.prepare() else { return }
        let trove = Self.useTroveIcon()
        for (missing, update) in [(true, false), (false, false), (false, true)] {
            try await Self.measureStatusMenu(missing: missing, update: update, troveIcon: trove, output: output)
        }
    }

    private static func measureStatusMenu(missing: Bool, update: Bool, troveIcon: Bool, output: URL) async throws {
        // Missing, the system also waits for the user's approval of Trove as a login item; at rest it
        // doesn't open at login, and with an update it does.
        let (window, _) = try await Self.showStatusMenu(missing: missing, updateVersion: update ? Self.auditUpdateVersion : nil,
                                                        openAtLogin: missing ? .needsApproval : update ? .on : .off)
        let content = try #require(window.contentView)
        // The menu's ground is opaque `card` (ADR 0035): no glass to hide, and it is what's outside the groups.
        let canvas = AuditCanvas(name: missing ? "status-menu" : update ? "status-menu-update" : "status-menu-ready", view: content, backdrop: NSColor(Theme.Surface.card))
        let report = Self.report
        let W = canvas.size.width
        let H = canvas.size.height
        let outside = canvas.backdrop
        let grid = StatusMenuView.Layout.self
        let textStart = grid.inset + grid.iconColumn + grid.iconGap
        report.section(
            missing ? "状态菜单 · 缺权限" : update ? "状态菜单 · 有更新" : "状态菜单 · 权限齐全",
            String(format: "宽 %.0f，高 %.1f。", W, H)
                + (missing ? "两项权限都缺，快捷键被占用且不是默认值，「登录时打开」要在系统设置里允许。"
                   : update ? "权限齐全，快捷键是默认值，登录时打开，定时检查发现了 \(Self.auditUpdateVersion)：页头出现「↑ 更新」。"
                   : "权限齐全，快捷键是默认值，登录时不打开：平时打开的样子。")
                + (troveIcon ? "" : "没有设 TROVE_AUDIT_ICON，页头是测试进程的文件夹图标，不量它。")
        )

        let groups = Self.statusMenuGroups(canvas)
        groups.forEach { canvas.mark($0, .systemTeal) }
        report.check("分组卡片数", Double(groups.count), missing ? 2 : 1, tolerance: 0)
        guard let first = groups.first, let last = groups.last else {
            window.orderOut(nil)
            return
        }
        report.line("分组卡片 左右边（距菜单边）", groups.flatMap { [("左", $0.minX), ("右", W - $0.maxX)] }, at: grid.groupInset)
        for (above, below) in zip(groups, groups.dropFirst()) {
            report.check("分组之间的间隔", below.minY - above.maxY, grid.groupGap)
        }

        // Header: the app icon, "Trove" over the clip count, the update pill, the show button's glyph.
        let header = Self.statusMenuHeader(canvas, above: first)
        header.forEach { canvas.mark($0) }
        var icons: [(String, Double?)] = []
        var texts: [(String, Double?)] = [("页头 Trove", header.count > 2 ? header[1].minX : nil)]
        var rights: [(String, Double?)] = [("页头 显示按钮", header.last.map { W - $0.maxX })]
        if troveIcon, let logo = header.first {
            icons.append(("页头 应用图标", logo.midX))
            report.check("页头 应用图标 可见宽", logo.width, grid.appIcon)
            report.check("页头 应用图标 可见高", logo.height, grid.appIcon)
            if let button = header.last, header.count > 2 {
                report.check("页头 显示按钮符号中心 y（应用图标中线）", button.midY, logo.midY, tolerance: AuditReport.glyphCenterTolerance)
            }
            report.info("页头 应用图标上边", String(format: "%.1f（左边 %.1f）", logo.minY, logo.minX))
        }
        // The update pill: a control button's height, centered on the header's line, one `iconGap` left
        // of the show button's square, whose glyph is inset in it by the button's overhang. It is a
        // filled shape with a faint edge and bright text in it, so its edges are measured as flat.
        let pill = (update && header.count > 3 ? header[header.count - 2] : nil).flatMap {
            canvas.ink(in: $0.rect.insetBy(dx: -1, dy: -1), bg: outside, minDiff: 25, relative: 0, flatEdges: true)
        }
        if update {
            report.check("页头 更新胶囊 高", pill?.height, ControlButtonStyle.height)
            if let pill, let button = header.last {
                report.check("页头 更新胶囊右缘到显示按钮符号", button.minX - pill.maxX, grid.iconGap + grid.showButtonOverhang, tolerance: AuditReport.glyphTolerance)
                report.check("页头 更新胶囊中心 y（显示按钮符号中线）", pill.midY, button.midY, tolerance: AuditReport.glyphCenterTolerance)
            }
            if troveIcon, let logo = header.first {
                report.check("页头 更新胶囊中心 y（应用图标中线）", pill?.midY, logo.midY)
            }
            if let pill {
                // Inside the rounded ends: the arrow, then "Update".
                let fill = canvas.color(at: CGPoint(x: pill.minX + 4, y: pill.midY))
                // Clear of the rounded ends; the word is wider than the arrow.
                if let word = canvas.segments(in: pill.rect.insetBy(dx: pill.height / 2, dy: 4), bg: fill, minDiff: 20, gap: 2).max(by: { $0.width < $1.width }) {
                    Self.checkTextMiddle(canvas, "页头 更新胶囊 文字", box: word, bg: fill, text: String(localized: "Update", bundle: .module), font: ControlButtonStyle.font, reference: pill.midY, against: "胶囊中线")
                }
            }
        }

        // Rows: split each card at its hairlines, inside the corner radius so the corners' curves don't
        // read as content.
        let rowLabels = (missing ? ["开启自动粘贴", "允许访问剪贴板"] : []) + ["快捷键", "链接预览", "在 Dock 显示图标", "登录时打开", "暂停记录", "清空历史"]
        // What each row's title says, in the same order.
        let rowTitles = ((missing ? ["Turn On Auto-Paste", "Allow Clipboard Access"] : []) + ["Shortcut", "Link Previews", "Show in Dock", "Open at Login", "Pause Recording", "Clear History"])
            .map { String(localized: String.LocalizationValue($0), bundle: .module) }
        var rowIndex = 0
        for card in groups {
            let fill = canvas.color(at: CGPoint(x: grid.groupInset + 7, y: card.midY))
            let inner = CGRect(x: card.minX + 7.5, y: card.minY + 1.5, width: card.width - 15, height: card.height - 3)
            // Lines of one row's text are closer than 5pt; its content keeps `rowPadding` from a hairline.
            let bands = canvas.segments(in: inner, axis: .vertical, bg: fill, minDiff: 4, gap: 5)
            let hairlines = bands.filter { $0.height <= 2 }
            let edges = [card.minY] + hairlines.flatMap { [$0.minY, $0.maxY] } + [card.maxY]
            for line in hairlines {
                let ink = canvas.ink(in: CGRect(x: card.minX + 1.5, y: line.minY - 0.5, width: card.width - 3, height: line.height + 1), bg: fill, minDiff: 4)
                canvas.mark(ink, .systemOrange)
                report.check(String(format: "行间发丝线 y %.1f 左端", line.midY), ink?.minX, textStart)
                report.check(String(format: "行间发丝线 y %.1f 右端（距菜单右缘）", line.midY), ink.map { W - $0.maxX }, grid.inset)
            }
            for band in bands where band.height > 2 {
                let label = rowIndex < rowLabels.count ? rowLabels[rowIndex] : "第 \(rowIndex + 1) 行"
                let title = rowIndex < rowTitles.count ? rowTitles[rowIndex] : ""
                rowIndex += 1
                // The row's frame: from the hairline (or card edge) above its content to the one below.
                let top = edges.filter { $0 <= band.minY }.max() ?? card.minY
                let bottom = edges.filter { $0 >= band.maxY }.min() ?? card.maxY
                let parts = canvas.segments(in: CGRect(x: inner.minX, y: band.minY - 1, width: inner.width, height: band.height + 2), bg: fill, minDiff: 25, gap: 5)
                parts.forEach { canvas.mark($0) }
                guard parts.count >= 2 else {
                    report.check("\(label) 内容", nil, 0)
                    continue
                }
                let (icon, text) = (parts[0], parts[1])
                icons.append((label, icon.midX))
                texts.append((label, text.minX))
                let twoLines = text.height > 16
                if twoLines {
                    report.info("\(label) 行高（两行）", String(format: "%.1f", bottom - top))
                    // A title over one line of detail: the detail doesn't wrap. Lines of 11pt text keep
                    // over 2pt between them, more than the gap allowed here.
                    let lines = canvas.segments(in: text.rect.insetBy(dx: 0, dy: -0.5), axis: .vertical, bg: fill, minDiff: 25, gap: 1.5)
                    report.check("\(label) 文字行数（说明不折行）", Double(lines.count), 2, tolerance: 0)
                    report.check("\(label) 图标中心 y（行中线）", icon.midY, (top + bottom) / 2, tolerance: AuditReport.glyphCenterTolerance)
                } else {
                    report.check("\(label) 行高", bottom - top, grid.rowHeight)
                    // A title alone on its row: on the icon and on the row's middle, by what it reads as.
                    let middle = Self.checkTextMiddle(canvas, "\(label) 文字", box: text, bg: fill, text: title, font: .systemFont(ofSize: Theme.FontSize.body), reference: icon.midY, against: "行图标中心")
                    report.check("\(label) 文字中线 y（行中线）", middle, (top + bottom) / 2, tolerance: AuditReport.glyphCenterTolerance)
                }
                // The trailing control ends on the content edge: the chevron, the switch, the shortcut
                // (gray text, so a glyph's edge); with a shortcut that isn't the default, the reset
                // button is left of it.
                if parts.count > 2, let end = parts.last {
                    rights.append((label, W - end.maxX))
                    if label == "快捷键" {
                        report.check("快捷键 文字右缘（距菜单右缘）", W - end.maxX, grid.inset, tolerance: AuditReport.glyphTolerance)
                        if missing, parts.count > 3 {
                            let reset = parts[parts.count - 2]
                            report.info("快捷键 恢复默认 ↺ 到快捷键", String(format: "%.1f", end.minX - reset.maxX))
                        }
                    }
                }
            }
        }
        report.check("行数", Double(rowIndex), Double(rowLabels.count), tolerance: 0)

        // Footer: a full-width hairline, then the two text buttons on the content edges.
        let below = canvas.segments(in: CGRect(x: 3, y: last.maxY + 1, width: W - 6, height: H - last.maxY - 3), axis: .vertical, bg: outside, minDiff: 4, gap: 2)
        if let hairline = below.first(where: { $0.height <= 2 }) {
            let ink = canvas.ink(in: CGRect(x: 1, y: hairline.minY - 0.5, width: W - 2, height: hairline.height + 1), bg: outside, minDiff: 4)
            report.info("页脚 发丝线", (ink?.minX ?? W) < 4 && (ink?.maxX ?? 0) > W - 4 ? "通栏" : "不通栏")
            report.check("最后一组到页脚发丝线", hairline.minY - last.maxY, grid.groupGap)
            report.check("页脚 高（发丝线到菜单底）", H - hairline.minY, grid.footerHeight)
            let footer = canvas.segments(in: CGRect(x: 3, y: hairline.maxY + 1, width: W - 6, height: H - hairline.maxY - 3), bg: outside, minDiff: 25, gap: 5)
            footer.forEach { canvas.mark($0) }
            report.check("页脚 左侧文字起点", footer.first?.minX, grid.inset, tolerance: AuditReport.glyphTolerance)
            rights.append(("页脚 退出", footer.last.map { W - $0.maxX }))
            // Each end judged on its own words. "v1.3.0", "·", "Check for Updates", then "Quit": the left
            // button's words are the widest run before Quit.
            let middle = hairline.minY + grid.footerHeight / 2
            if footer.count > 2, let quit = footer.last, let check = footer.dropLast().max(by: { $0.width < $1.width }) {
                let left = "v1.3.0 · " + String(localized: "Check for Updates", bundle: .module)
                Self.checkTextMiddle(canvas, "页脚 左端文字", box: check, bg: outside, text: left, font: TextButtonStyle.font, reference: middle, against: "页脚中线")
                Self.checkTextMiddle(canvas, "页脚 退出", box: quit, bg: outside, text: String(localized: "Quit", bundle: .module), font: TextButtonStyle.font, reference: middle, against: "页脚中线")
            } else {
                report.check("页脚 文字", nil, 0)
            }
        } else {
            report.check("页脚 发丝线", nil, 0)
        }

        report.line("左侧图标 中线 x", icons, at: grid.inset + grid.iconColumn / 2)
        report.line("文字起点 x", texts, at: textStart, tolerance: AuditReport.glyphTolerance)
        report.line("右侧可见边（距菜单右缘）", rights, at: grid.inset, tolerance: AuditReport.glyphTolerance)

        // At rest the menu has no color but Trove's icon: ember is only for "now" (ADR 0022). With a new
        // version waiting, the update pill's label is the one ember.
        if !missing {
            let iconBox = troveIcon ? header.first?.rect.insetBy(dx: -2, dy: -2) : nil
            let pillBox = pill?.rect.insetBy(dx: -1, dy: -1)
            var colored = 0
            var pillColored = 0
            for py in 0..<Int(H * canvas.scale) {
                for px in 0..<Int(W * canvas.scale) {
                    let point = CGPoint(x: Double(px) / canvas.scale, y: Double(py) / canvas.scale)
                    if let iconBox, iconBox.contains(point) { continue }
                    let p = canvas.pixel(px, py)
                    let (hi, lo) = (max(p.r, p.g, p.b), min(p.r, p.g, p.b))
                    guard hi > 80, hi - lo > 40 else { continue }
                    if let pillBox, pillBox.contains(point) {
                        pillColored += 1
                    } else {
                        colored += 1
                    }
                }
            }
            report.check(update ? "应用图标和更新胶囊以外的彩色像素" : "应用图标以外的彩色像素", Double(colored), 0, tolerance: 0)
            if update {
                report.atLeast("更新胶囊里的彩色像素（ember 字）", Double(pillColored), 1)
            }
        }

        let gaps = zip(groups, groups.dropFirst()).map { String(format: "%.1f", $1.minY - $0.maxY) }
        report.info("页头底到第一组", String(format: "%.1f", first.minY - (header.map(\.maxY).max() ?? 0)) + (gaps.isEmpty ? "" : "；组间 " + gaps.joined(separator: "，")))
        canvas.crop(CGRect(x: 0, y: 0, width: W, height: H / 2), "top")
        canvas.crop(CGRect(x: 0, y: H / 2, width: W, height: H / 2), "bottom")
        try canvas.write(to: output)
        try report.write(to: output.appendingPathComponent("report.md"))
        window.orderOut(nil)
    }

    // MARK: Welcome

    /// The welcome window in its three states, whatever the test process itself is allowed: a fresh
    /// install before Accessibility (the usage lines), after it ("Try It", the first step done), and
    /// the window a paste brings up for the missing permission.
    enum WelcomeCase: CaseIterable {
        case first, trying, paste

        var reason: WelcomeController.Reason { self == .paste ? .pasteNeedsAccessibility : .firstLaunch }
        var granted: Bool { self == .trying }
        var name: String {
            switch self {
            case .first: "welcome-first"
            case .trying: "welcome-try"
            case .paste: "welcome-paste"
            }
        }
        var title: String {
            switch self {
            case .first: "欢迎窗口 · 首次启动"
            case .trying: "欢迎窗口 · 首次启动，授权以后"
            case .paste: "欢迎窗口 · 粘贴缺权限"
            }
        }
    }

    @Test(arguments: WelcomeCase.allCases)
    func welcome(_ state: WelcomeCase) async throws {
        guard let output = try Self.prepare() else { return }
        let reason = state.reason
        let settings = AppSettings(defaults: UserDefaults(suiteName: "TroveAudit-\(UUID().uuidString)")!)
        let trove = Self.useTroveIcon()
        let status = PermissionStatus(accessibilityGranted: state.granted, clipboardAllowed: state.granted)
        let controller = WelcomeController(guide: PermissionGuide(), settings: settings, status: status)
        // Trying it: something copied, the panel not summoned yet, so one step shows its tick and one its number.
        controller.tryIt.historyChanged(isEmpty: false)
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        controller.show(reason)
        let window = try #require(NSApp.windows.first { !before.contains(ObjectIdentifier($0)) && $0.isVisible })
        // `show` centers the window on the screen the person is working on, which may be a 1x one;
        // measure it on the built-in 2x display, as the rest. Placed by its top: it grows downward
        // once SwiftUI has sized it.
        let screen = try #require(Self.retinaScreen).visibleFrame
        window.setFrameTopLeftPoint(NSPoint(x: (screen.midX - window.frame.width / 2).rounded(),
                                            y: (screen.maxY - screen.height / 4).rounded()))
        // Long enough for the checkmarks to finish drawing in.
        try await Task.sleep(for: .milliseconds(state.granted ? 1200 : 700))
        let content = try #require(window.contentView)
        let canvas = AuditCanvas(name: state.name, view: content, backdrop: NSColor(Theme.Surface.coal))
        let report = Self.report
        let W = canvas.size.width
        let outside = canvas.backdrop
        let grid = WelcomeView.Layout.self
        report.section(state.title, String(format: "宽 %.0f，高 %.1f；内边距 %.0f。", W, canvas.size.height, grid.inset)
            + (state.granted ? "两项权限都已允许；「试一试」第 ① 步已打勾，第 ② 步还没有。" : "两项权限都缺。")
            + (!trove ? "没有设 TROVE_AUDIT_ICON，页头是测试进程的文件夹图标，不量它的上边。" : ""))
        let rows = Self.rows(canvas, in: CGRect(x: 2, y: 2, width: W - 4, height: canvas.size.height - 4), outside: outside, rowGap: 3, gap: 6)
        for row in rows {
            canvas.mark(row.container, .systemTeal)
            row.parts.forEach { canvas.mark($0) }
        }
        Self.describe(rows, in: report)
        if let icon = rows.first?.parts.first {
            report.check("页头图标 中心 x（窗口中线）", icon.midX, W / 2)
        }
        // The title and the subtitle, centered: by their ink, within half the difference of the end
        // glyphs' bearings. A full-width comma leaves a gap wide enough to split a Chinese line in two runs.
        for (i, row) in rows.enumerated() where row.container == nil && i > 0 && i < 3 {
            let text = row.parts.dropFirst().reduce(row.parts[0]) { $0.union($1) }
            report.check("第 \(i) 行文字 中心 x（窗口中线）", text.midX, W / 2, tolerance: AuditReport.glyphCenterTolerance)
        }
        let gaps = zip(rows, rows.dropFirst()).map { String(format: "%.1f", $1.band.minY - $0.band.maxY) }.joined(separator: "，")
        report.info("相邻行的可见间隔（从上到下）", gaps)
        if trove {
            // The view starts under the transparent title bar.
            let titleBar = window.frame.height - window.contentLayoutRect.height
            report.check("图标 顶（标题栏下）", rows.first.map { $0.band.minY - titleBar }, grid.top)
        }
        report.check("底部留白", rows.last.map { canvas.size.height - $0.band.maxY }, grid.inset)

        // Feature rows (first launch), or the steps that take their place: a tile with a glyph, then a
        // title and a detail line. The tile is `l1` (a ticked step's `l2`), too faint to split runs by, so
        // it is found by its fill at the window's left inset.
        let tiles = state == .trying ? "试一试" : "用法"
        if state == .trying, let header = rows.first(where: { row in
            row.container == nil && row.parts.first.map { abs($0.minX - grid.inset) < 3 } == true && row.band.height < 16
        }) {
            report.check("「试一试」 左（内边距）", header.parts.first?.minX, grid.inset, tolerance: AuditReport.glyphTolerance)
            // The steps sit in the middle of the usage lines' place: laid out centered, so what shows above
            // them starts with the heading's own space over its letters.
            if let i = rows.firstIndex(where: { $0.band.minY == header.band.minY }), i > 0,
               let card = rows.lastIndex(where: { $0.container != nil && $0.band.width > W / 2 }), card > i {
                report.info("「试一试」上下的可见间隔", String(format: "上 %.1f（副标题到「试一试」），下 %.1f（第 ② 步到权限卡片）", header.band.minY - rows[i - 1].band.maxY, rows[card].band.minY - rows[card - 1].band.maxY))
            }
        }
        let features: [(row: Row, tile: Box)] = rows.compactMap { row in
            let seed = CGPoint(x: grid.inset + 3, y: row.band.minY + grid.tile / 2)
            guard row.container == nil, canvas.color(at: seed).distance(to: outside) >= 8 else { return nil }
            let tile = Self.shape(canvas, row: seed, column: CGPoint(x: grid.inset + grid.tile / 2, y: row.band.minY + 3), outside: outside)
            return (tile.width > 26 && tile.width < 34) ? (row, tile) : nil
        }
        var featureIcons: [(String, Double?)] = []
        var featureTexts: [(String, Double?)] = []
        for (i, (row, tile)) in features.enumerated() {
            canvas.mark(tile, .systemTeal)
            let fill = canvas.color(at: CGPoint(x: tile.minX + 3, y: tile.midY))
            let glyph = canvas.ink(in: tile.rect.insetBy(dx: 2, dy: 2), bg: fill, relative: 0.35)
            canvas.mark(glyph, .systemYellow)
            report.check("\(tiles) \(i + 1) 图标字形中心 x（方块中心）", glyph?.midX, tile.midX)
            report.check("\(tiles) \(i + 1) 图标字形中心 y（方块中心）", glyph?.midY, tile.midY)
            featureIcons.append(("\(tiles) \(i + 1)", tile.minX))
            guard let text = row.parts.first(where: { $0.minX > tile.maxX }) else { continue }
            featureTexts.append(("\(tiles) \(i + 1)", text.minX))
            let firstLine = canvas.segments(in: text.rect.insetBy(dx: -1, dy: -1), axis: .vertical, bg: outside, minDiff: 25, gap: 1.5).first
            if let firstLine {
                report.info("\(tiles) \(i + 1) 标题行与方块", String(format: "标题字身中线 %.1f，方块中心 %.1f，方块顶 %.1f，标题顶 %.1f", canvas.textLine(firstLine, bg: outside, han: AuditReport.hanCopy).center, tile.midY, tile.minY, firstLine.minY))
            }
        }

        // The permission card.
        if let card = rows.compactMap(\.container).max(by: { $0.width < $1.width }) {
            report.check("权限卡片 左", card.minX, grid.inset)
            report.check("权限卡片 右", W - card.maxX, grid.inset)
            // Rows in the view's order; a granted one shows "Allowed" where the button would be.
            let granted = [state.granted, state.granted]
            let cardFill = canvas.color(at: CGPoint(x: card.minX + 4, y: card.midY))
            let cardRows = Self.rows(canvas, in: card.rect.insetBy(dx: 3, dy: 3), outside: cardFill, rowGap: 6, gap: 6)
            var permIcons: [(String, Double?)] = []
            var permTexts: [(String, Double?)] = []
            for (i, row) in cardRows.filter({ $0.band.height > 3 && $0.parts.count >= 2 }).enumerated() {
                row.parts.forEach { canvas.mark($0, .systemOrange) }
                permIcons.append(("权限 \(i + 1)", row.parts[0].midX))
                permTexts.append(("权限 \(i + 1)", row.parts[1].minX))
                // A text block's ink center moves with its descenders, by up to a glyph's bearing.
                report.check("权限 \(i + 1) 图标中心 y（文字块中线）", row.parts[0].midY, row.parts[1].midY, tolerance: AuditReport.glyphTolerance)
                if i < granted.count, granted[i], let label = row.parts.last {
                    report.check("权限 \(i + 1) 已允许 右距卡片", card.maxX - label.maxX, grid.cardPadding, tolerance: AuditReport.glyphTolerance)
                    // The checkmark, then the words: a run of their own, or the last part after the mark's.
                    let pieces = canvas.segments(in: label.rect.insetBy(dx: -0.5, dy: -0.5), bg: cardFill, minDiff: 25, gap: 2.5)
                    let (mark, words) = pieces.count >= 2
                        ? (pieces.first, pieces.dropFirst(2).reduce(pieces[1]) { $0.union($1) })
                        : (row.parts.count >= 4 ? row.parts[row.parts.count - 2] : nil, label)
                    if let mark {
                        canvas.mark(mark, .systemTeal)
                        Self.checkTextMiddle(canvas, "权限 \(i + 1) 已允许 文字", box: words, bg: cardFill, text: String(localized: "Allowed", bundle: .module), font: .systemFont(ofSize: Theme.FontSize.callout, weight: .medium), reference: mark.midY, against: "对勾中线")
                    }
                } else if let button = row.parts.last, row.parts.count >= 3 {
                    report.check("权限 \(i + 1) 按钮 右距卡片", card.maxX - button.maxX, grid.cardPadding)
                    let buttonBox = Self.shape(canvas, row: CGPoint(x: button.minX + 2, y: button.midY), column: CGPoint(x: button.midX, y: button.minY + 2), outside: cardFill)
                    let fill = canvas.color(at: CGPoint(x: buttonBox.minX + 3, y: buttonBox.midY))
                    let label = canvas.ink(in: buttonBox.rect.insetBy(dx: 2, dy: 2), bg: fill, relative: 0.4)
                    canvas.mark(label, .systemYellow)
                    report.check("权限 \(i + 1) 按钮文字 中心 x", label?.midX, buttonBox.midX, tolerance: AuditReport.glyphCenterTolerance)
                    if let label {
                        let action = String(localized: i == 0 ? "Allow" : "Open Settings", bundle: .module)
                        Self.checkTextMiddle(canvas, "权限 \(i + 1) 按钮文字", box: label, bg: fill, text: action, font: ControlButtonStyle.font, reference: buttonBox.midY, against: "按钮框中线")
                    }
                }
            }
            // The divider between the rows spans what their content does: from the text to the padding.
            for divider in cardRows.filter({ $0.band.height <= 2 }).compactMap({ canvas.ink(in: $0.band.rect.insetBy(dx: 0, dy: -0.5), bg: cardFill, minDiff: 8, relative: 0) }) {
                canvas.mark(divider, .systemOrange)
                report.check("权限分隔线 左（文字起点）", divider.minX, card.minX + grid.cardPadding + grid.permissionIcon + grid.iconGap)
                report.check("权限分隔线 右距卡片", card.maxX - divider.maxX, grid.cardPadding)
            }
            report.line("权限行 图标中线 x", permIcons, at: grid.inset + grid.cardPadding + grid.permissionIcon / 2)
            report.line("文字起点：\(tiles) / 权限", featureTexts + permTexts, at: grid.inset + grid.tile + grid.iconGap, tolerance: AuditReport.glyphTolerance)
            if !featureIcons.isEmpty {
                report.line("左缘：\(tiles)方块 / 权限卡片", featureIcons + [("权限卡片", card.minX)], at: grid.inset)
            }
        }
        if let button = rows.last, let face = button.container {
            report.check("底部按钮 右", W - face.maxX, grid.inset)
            if let label = button.parts.first {
                report.check("底部按钮文字 中心 x", label.midX, face.midX, tolerance: AuditReport.glyphCenterTolerance)
                let fill = canvas.color(at: CGPoint(x: face.minX + 4, y: face.midY))
                let words = String(localized: state.granted ? "Done" : "Later", bundle: .module)
                Self.checkTextMiddle(canvas, "底部按钮文字", box: label, bg: fill, text: words, font: ControlButtonStyle.font, reference: face.midY, against: "按钮框中线")
            }
        }
        canvas.crop(CGRect(x: 0, y: 0, width: W, height: min(canvas.size.height, 260)), "top")
        canvas.crop(CGRect(x: 0, y: max(0, canvas.size.height - 260), width: W, height: min(canvas.size.height, 260)), "bottom")
        try canvas.write(to: output)
        try report.write(to: output.appendingPathComponent("report.md"))
        window.close()
    }

    // MARK: Copied notice

    /// The notice after the panel has gone (docs/DESIGN.md "轻提示"): the toast's capsule, without an
    /// action, on the pop glass, centered where the panel was, with nothing in color.
    @Test func copiedNotice() async throws {
        guard let output = try Self.prepare() else { return }
        let report = Self.report
        let screen = try #require(Self.retinaScreen).visibleFrame
        // Where the panel was: the notice centers on it.
        let area = NSRect(x: screen.minX + 8, y: screen.minY + 20, width: screen.width - 16, height: 264)
        let notice = NoticeWindow()
        for (copied, name) in [(CopiedNotice.copied, "notice-copied"), (.copiedPressToPaste, "notice-paste")] {
            notice.show(copied.message, centeredIn: area)
            try await Task.sleep(for: .milliseconds(500))
            let window = try #require(NSApp.windows.first { $0.contentViewController is NSHostingController<NoticeView> && $0.isVisible })
            report.section(copied == .copied ? "已复制提示 · ⌘C、右键「复制」" : "已复制提示 · 回车只复制",
                           "「\(copied.message)」：面板关掉以后，在面板原来的位置居中，铺在状态菜单的玻璃上（这里隐去玻璃）。")
            report.check("窗口中心 x（面板中心）", window.frame.midX, area.midX)
            report.check("窗口中心 y（面板中心）", window.frame.midY, area.midY)
            let content = try #require(window.contentView)
            Self.hideGlass(in: content)
            let canvas = AuditCanvas(name: name, view: content, backdrop: NSColor(Theme.Surface.coal))
            let (W, H) = (canvas.size.width, canvas.size.height)
            report.check("高（按钮的胶囊高）", H, ControlButtonStyle.height)
            let fill = canvas.color(at: CGPoint(x: ControlButtonStyle.padding / 2, y: H / 2))
            report.info("胶囊底", "\(fill.hex)（底 \(canvas.backdrop.hex)）")
            // Clear of the hairline, which curves in at the capsule's round ends.
            let text = canvas.ink(in: CGRect(x: 8, y: 3, width: W - 16, height: H - 6), bg: fill, relative: 0.4)
            canvas.mark(text, .systemYellow)
            report.check("文字 左（按钮内边距）", text?.minX, ControlButtonStyle.padding, tolerance: AuditReport.glyphTolerance)
            report.check("文字 右（按钮内边距）", text.map { W - $0.maxX }, ControlButtonStyle.padding, tolerance: AuditReport.glyphTolerance)
            // As the toolbar's toast, the same view: centered by glyph, so a full-width comma, whose ink
            // ends lower than the characters' faces, moves what is measured.
            if let text {
                Self.checkTextMiddle(canvas, "文字", box: text, bg: fill, text: copied.message, font: Toast.font, reference: H / 2, against: "胶囊中线")
            } else {
                report.check("文字", nil, 0)
            }
            var colored = 0
            for py in 0..<Int(H * canvas.scale) {
                for px in 0..<Int(W * canvas.scale) {
                    let p = canvas.pixel(px, py)
                    let (hi, lo) = (max(p.r, p.g, p.b), min(p.r, p.g, p.b))
                    if hi > 80, hi - lo > 40 { colored += 1 }
                }
            }
            report.check("彩色像素", Double(colored), 0, tolerance: 0)
            try canvas.write(to: output)
        }
        NSApp.windows.first { $0.contentViewController is NSHostingController<NoticeView> }?.orderOut(nil)
        try report.write(to: output.appendingPathComponent("report.md"))
    }

    // MARK: Empty panel and peek

    /// An empty panel (docs/DESIGN.md "空状态"): its symbol, title, detail and button each centered on the
    /// panel's middle, and the group centered below the toolbar by what is visible of it, from the
    /// symbol's top to the last line's baseline (a descender or the button's hover room doesn't count).
    /// `lastLineSize`: the last line's type size. Chinese has no baseline to see: its characters' faces
    /// end `hanFaceDrop` of that size below it, which is taken back off, as the card's time is measured.
    private static func measureEmptyState(_ canvas: AuditCanvas, _ title: String, _ note: String, lastLineSize: CGFloat) {
        let report = Self.report
        let W = canvas.size.width
        let H = canvas.size.height
        let timelineTop = PanelLayout.inset + PanelLayout.toolbarHeight
        report.section(title, note)
        let area = CGRect(x: 4, y: timelineTop + 2, width: W - 8, height: H - timelineTop - 6)
        guard let group = canvas.ink(in: area, minDiff: 20) else {
            report.check("空状态", nil, 0)
            return
        }
        canvas.mark(group)
        let bg = canvas.background(of: CGRect(x: group.minX - 12, y: group.minY, width: 8, height: group.height))
        let lines = canvas.segments(in: group.rect.insetBy(dx: -1, dy: -1), axis: .vertical, bg: bg, minDiff: 20, gap: 2)
        lines.forEach { canvas.mark($0, .systemYellow) }
        // Each line is centered as text is: by its ink, within half the difference of its end glyphs' bearings.
        report.line("每行 中心 x（面板中线；从上到下）",
                    lines.enumerated().map { ("\($0.offset + 1)", $0.element.midX) }, at: W / 2, tolerance: AuditReport.glyphCenterTolerance)
        if let symbol = lines.first {
            // Sized by a 32pt frame; how much of it a symbol inks is its own drawing (the top on the frame,
            // the bottom up to about 1pt short).
            report.info("图标 可见高", String(format: "%.1f（框 %.0f）", symbol.height, PanelEmptyState.symbolHeight))
        }
        if let last = lines.last {
            let face = canvas.textLine(last, bg: bg, han: AuditReport.hanCopy).baseline
            let bottom = AuditReport.hanCopy ? face - AuditCanvas.hanFaceDrop * lastLineSize : face
            canvas.mark(CGRect(x: last.minX, y: bottom, width: last.width, height: 0.5), .systemGreen)
            report.check("整体 中心 y（图标顶到末行基线；工具栏以下区域的中线）", (group.minY + bottom) / 2, (timelineTop + H) / 2, tolerance: AuditReport.glyphCenterTolerance)
        }
        let gaps = zip(lines, lines.dropFirst()).map { String(format: "%.1f", $1.minY - $0.maxY) }.joined(separator: "，")
        report.info("相邻行的可见间隔（从上到下）", gaps)
        canvas.crop(CGRect(x: W / 2 - 220, y: 0, width: 440, height: H), "center")
    }

    @Test func emptyPanelAndPeek() async throws {
        guard let output = try Self.prepare() else { return }
        let report = Self.report
        do {
            let root = makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let store = ClipStore(files: ClipFiles(root: root))
            let controller = Self.panelController(store: store)
            controller.show(on: Self.retinaScreen)
            controller.model.pasteDestination = try Self.pastesIntoFinder()
            try await Task.sleep(for: .milliseconds(900))
            let window = try #require(NSApp.windows.first { $0.isVisible && $0 is PanelWindow })
            let content = try #require(window.contentView)
            Self.hideGlass(in: content)
            let canvas = AuditCanvas(name: "panel-empty", view: content, backdrop: NSColor(Theme.Surface.coal))
            Self.measureEmptyState(canvas, "面板 · 空状态 · 历史为空", "没有历史，也没有收藏板：搜索框独自居中。图标慢速上浮。", lastLineSize: Theme.FontSize.body)
            Self.measureToolbar(canvas, hint: .app)
            try canvas.write(to: output)
            controller.hide()
        }
        do {
            // The other reasons, on a history: each set the way the toolbar would set it.
            let root = makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let store = Self.sampleStore(root: root)
            let board = try #require(store.pinboards.first)
            let controller = Self.panelController(store: store)
            controller.show(on: Self.retinaScreen)
            controller.model.pasteDestination = try Self.pastesIntoFinder()
            try await Task.sleep(for: .milliseconds(600))
            let window = try #require(NSApp.windows.first { $0.isVisible && $0 is PanelWindow })
            let content = try #require(window.contentView)
            Self.hideGlass(in: content)
            let states: [(name: String, title: String, note: String, filter: ClipFilter, query: String)] = [
                ("panel-empty-search", "面板 · 空状态 · 搜索无结果", "搜「invoice」，没有匹配的卡片。", ClipFilter(), "invoice"),
                ("panel-empty-pinboard", "面板 · 空状态 · 收藏板为空", "选中收藏板「\(board.name)」，里面没有卡片。", ClipFilter(pinboardID: board.id), ""),
                ("panel-empty-type", "面板 · 空状态 · 类型无结果", "类型选「\(ClipKind.code.title)」，历史里没有。", ClipFilter(kind: .code), "")
            ]
            for state in states {
                controller.model.filter = state.filter
                controller.model.query = state.query
                // Past the fade-in.
                try await Task.sleep(for: .milliseconds(500))
                let canvas = AuditCanvas(name: state.name, view: content, backdrop: NSColor(Theme.Surface.coal))
                // The button's line, last.
                Self.measureEmptyState(canvas, state.title, state.note, lastLineSize: Theme.FontSize.callout)
                try canvas.write(to: output)
            }
            controller.hide()
        }
        do {
            let root = makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let store = Self.sampleStore(root: root)
            store.add(text: String(repeating: "A long first line that runs the full width of the bubble ", count: 6), sourceApp: "Finder")
            let controller = Self.panelController(store: store)
            controller.show(on: Self.retinaScreen)
            controller.model.pasteDestination = try Self.pastesIntoFinder()
            try await Task.sleep(for: .milliseconds(600))
            let panel = try #require(NSApp.windows.first { $0.isVisible && $0 is PanelWindow })
            do {
                // The long clip is the first card: its body holds as many whole lines as fit.
                let content = try #require(panel.contentView)
                Self.hideGlass(in: content)
                let canvas = AuditCanvas(name: "panel-long", view: content, backdrop: NSColor(Theme.Surface.coal))
                let metrics = CardMetrics(size: .init(screenHeight: panel.screen?.frame.height ?? 0))
                let inset = PanelLayout.inset
                let card = Box(minX: inset, minY: inset * 2 + PanelLayout.toolbarHeight, maxX: inset + metrics.width, maxY: inset * 2 + PanelLayout.toolbarHeight + metrics.height)
                report.section("面板 · 长文字卡片", "\(metrics.size) 号卡片，正文 \(Int(metrics.bodySize))pt、行间加 \(Int(metrics.bodyLineSpacing))，行距 \(Int(metrics.bodyLines.pitch))，最多 \(metrics.bodyLineLimit) 行。")
                Self.measureBodyLines(canvas, card: card, metrics: metrics, name: "长文字卡片", han: false, full: true)
                canvas.crop(CGRect(x: card.minX - 8, y: card.minY - 8, width: card.width + 16, height: card.height + 16), "card1")
                try canvas.write(to: output)
                Self.hideGlass(in: content, false)
            }
            _ = controller.handleKey(.space, [])
            try await Task.sleep(for: .milliseconds(700))
            // On black: the bubble's dark shadow then can't pass for part of the bubble.
            let peek = PeekController.self
            report.section("预览气泡（空格）", String(format: "内边距 %.0f。展开提示只在悬停时出现，%.0f 的圆底和气泡圆角同心，离上边和右边各 %.0f。", peek.contentInset, FloatingDisc.size, peek.hintInset))
            /// The bubble's outline, whose hairline straddles it so the visible edge is half a point
            /// outside, and the center of the hint's disc, concentric with the outline's top-right corner.
            func hintDisc(_ bubble: Box) -> (outline: CGRect, center: CGPoint) {
                let outline = CGRect(x: bubble.minX + 0.5, y: bubble.minY + 0.5, width: bubble.width - 1, height: bubble.height - 1)
                return (outline, CGPoint(x: outline.maxX - Theme.Radius.panel, y: outline.minY + Theme.Radius.panel))
            }
            /// The bubble and its text at rest: no hint, so the text has the bubble's whole width.
            func measure(_ canvas: AuditCanvas, _ name: String) -> (bubble: Box, text: Box?, lines: [Box], fill: RGB) {
                let margin = peek.shadowMargin
                let bubble = Self.shape(canvas, row: CGPoint(x: margin + 3, y: margin + 24), column: CGPoint(x: canvas.size.width / 2, y: margin + 3), outside: canvas.backdrop)
                canvas.mark(bubble, .systemTeal)
                let fill = canvas.color(at: CGPoint(x: bubble.minX + 4, y: bubble.minY + 24))
                // A region kept clear of the rounded corners, whose edge line would read as content.
                let body = CGRect(x: bubble.minX + 10, y: bubble.minY + 3, width: bubble.width - 20, height: bubble.height - peek.tailHeight - 6)
                let lines = canvas.segments(in: body, axis: .vertical, bg: fill, minDiff: 25, gap: 2)
                let text = canvas.ink(in: body, bg: fill, minDiff: 25)
                canvas.mark(text)
                report.info("\(name) 气泡", String(format: "%.1f×%.1f，%d 行", bubble.width, bubble.height, lines.count))
                report.check("\(name) 文字左边距（可见）", text.map { $0.minX - bubble.minX }, peek.contentInset, tolerance: AuditReport.glyphTolerance)
                // Nothing where the hint's disc shows on hover: the part of the disc above the content.
                let (outline, center) = hintDisc(bubble)
                let discTop = CGRect(x: center.x - FloatingDisc.size / 2, y: outline.minY + 1, width: FloatingDisc.size, height: peek.contentInset - 2)
                let inDisc = { (point: CGPoint) in hypot(point.x - center.x, point.y - center.y) <= FloatingDisc.size / 2 }
                report.check("\(name) 静止时 提示圆底处的墨迹宽（不出现）", canvas.ink(in: discTop, bg: fill, within: inDisc, minDiff: 10)?.width ?? 0, 0)
                return (bubble, text, lines, fill)
            }
            if let long = NSApp.windows.first(where: { $0.isVisible && $0 is NSPanel && $0 !== panel && $0.frame.minY >= panel.frame.maxY - 30 }) {
                let canvas = AuditCanvas(name: "peek-long", view: try #require(long.contentView), backdrop: .black)
                let m = measure(canvas, "长文字")
                // The text runs to the right inset; ragged, so the longest line ends within a few points of it.
                report.check("长文字 文字右缘到右内边距", m.text.map { m.bubble.maxX - peek.contentInset - $0.maxX }, 0, tolerance: 6)
                canvas.crop(CGRect(x: canvas.size.width - 160, y: 0, width: 160, height: 70), "corner")
                try canvas.write(to: output)

                // Hovered, set on the state rather than by moving the pointer.
                controller.peek.popState.hovering = true
                try await Task.sleep(for: .milliseconds(400))
                let hovered = AuditCanvas(name: "peek-hover", view: try #require(long.contentView), backdrop: .black)
                let (outline, center) = hintDisc(m.bubble)
                // The disc's top and right edges, scanned from just inside the bubble's hairline to a
                // little past them: the insets there hold no text, and the glyph starts further in.
                let reach = peek.hintInset + 2
                let top = hovered.ink(in: CGRect(x: center.x - 0.5, y: outline.minY + 1.5, width: 1, height: reach), bg: m.fill, minDiff: 10, flatEdges: true)
                let right = hovered.ink(in: CGRect(x: outline.maxX - 1.5 - reach, y: center.y - 0.5, width: reach, height: 1), bg: m.fill, minDiff: 10, flatEdges: true)
                report.check("悬停 提示圆底 上边距（到气泡轮廓）", top.map { $0.minY - outline.minY }, peek.hintInset)
                report.check("悬停 提示圆底 右边距（到气泡轮廓）", right.map { outline.maxX - $0.maxX }, peek.hintInset)
                // The glyph, inside the square the disc's hairline encloses.
                let discFill = hovered.color(at: CGPoint(x: center.x - FloatingDisc.size / 2 + 2.5, y: center.y))
                let half = (FloatingDisc.size / 2 - 1) / 2.squareRoot() - 0.5
                let glyph = hovered.ink(in: CGRect(x: center.x - half, y: center.y - half, width: half * 2, height: half * 2), bg: discFill, minDiff: 25)
                hovered.mark(glyph, .systemYellow)
                report.check("悬停 提示符号 中心 x（圆底中心）", glyph?.midX, center.x, tolerance: AuditReport.glyphCenterTolerance)
                report.check("悬停 提示符号 中心 y（圆底中心）", glyph?.midY, center.y, tolerance: AuditReport.glyphCenterTolerance)
                hovered.crop(CGRect(x: hovered.size.width - 160, y: 0, width: 160, height: 70), "corner")
                try hovered.write(to: output)
            }
            _ = controller.handleKey(.space, [])
            _ = controller.handleKey(.rightArrow, [])
            try await Task.sleep(for: .milliseconds(300))
            _ = controller.handleKey(.space, [])
            try await Task.sleep(for: .milliseconds(700))
            let window = try #require(NSApp.windows.first { $0.isVisible && $0 is NSPanel && $0 !== panel && $0.frame.minY >= panel.frame.maxY - 30 })
            let canvas = AuditCanvas(name: "peek", view: try #require(window.contentView), backdrop: .black)
            let m = measure(canvas, "单行")
            if let first = m.lines.first {
                // One line: the space above the letters and below the baseline should match.
                let line = canvas.textLine(first, bg: m.fill)
                let bodyBottom = m.bubble.maxY - peek.tailHeight
                report.check("单行 文字字身中线 y（气泡主体中线）", line.center, (m.bubble.minY + bodyBottom) / 2, tolerance: 1)
            }
            try canvas.write(to: output)
            try report.write(to: output.appendingPathComponent("report.md"))
            controller.hide()
        }
    }

    // MARK: Inspector

    /// The inspector's layouts (docs/DESIGN.md "检查器"): prose with the notice of a shortened preview, at
    /// its default width and in a wider window, where its column centers; JSON; and code.
    @Test func inspector() async throws {
        guard let output = try Self.prepare() else { return }
        let screen = try #require(Self.retinaScreen)
        let root = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ClipStore(files: ClipFiles(root: root))
        // Two paragraphs a blank line apart, each a few lines long in the column.
        let prose = """
        剪贴板里常常放着一段要反复粘贴的文字：一封邮件的开头、一段说明、一份会议记录。检查窗口用来完整地读它，所以排版按阅读来定：行高是字号的一点六倍，一行最多三十八个字，窗口拉宽时这一栏居中。

        The inspector is where a long clip is read in full, so it is set for reading: each line is one and six tenths as tall as the type, at most thirty-eight ems long, and centered when the window is wider than that, so the eye finds the next line.
        """
        // No blank lines, so each line is one run of ink. The last two have as many letters, of the
        // narrowest and the widest: monospaced, they are as long.
        let code = """
        struct Greeting: View {
            let name: String
            var body: some View {
                Text("Hello, " + name)
            }
        }
        // iiiiiiiiiiiiiiii
        // mmmmmmmmmmmmmmmm
        """
        let json = #"{"name":"Trove","version":"1.3.0","settings":{"maxItems":500,"linkPreviews":false},"tags":["clipboard","history"]}"#
        for text in [prose, code, json] { store.add(text: text, sourceApp: "Finder") }
        let report = Self.report
        let bg = RGB(NSColor(Theme.Surface.coal))
        let cases: [(name: String, title: String, text: String, width: CGFloat?)] = [
            ("inspector-text", "检查器 · 长文（默认宽度）", prose, nil),
            ("inspector-text-wide", "检查器 · 长文（窗口拉宽到 800）", prose, 800),
            ("inspector-json", "检查器 · JSON", json, nil),
            ("inspector-code", "检查器 · 代码", code, nil)
        ]
        for entry in cases {
            let item = try #require(store.items.first { $0.text == entry.text })
            let content = InspectorRenderer.detect(item.text, kind: item.kind)
            var size = InspectorController.contentSize(image: nil, content: content, in: screen.visibleFrame)
            if let width = entry.width { size.width = width }
            // The text as a preview cut short, so the notice shows above it.
            let hosting = NSHostingController(rootView: InspectorView(item: item, image: nil, content: content, plainBody: (item.text, true)))
            hosting.sizingOptions = [.minSize]
            // The content without the title bar, in a window that doesn't take the focus.
            let window = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.contentViewController = hosting
            window.setContentSize(size)
            window.level = .floating
            window.hidesOnDeactivate = false
            window.setFrameOrigin(NSPoint(x: screen.visibleFrame.minX + 60, y: screen.visibleFrame.maxY - size.height - 60))
            window.orderFront(nil)
            try await Task.sleep(for: .milliseconds(700))
            let canvas = AuditCanvas(name: entry.name, view: try #require(window.contentView), backdrop: NSColor(Theme.Surface.coal))
            report.section(entry.title, String(format: "窗口宽 %.0f。", canvas.size.width))
            switch content {
            case .json: Self.measureInspectorJSON(canvas, bg: bg)
            case .code: Self.measureInspectorText(canvas, bg: bg, style: .code, notice: true, paragraphs: ["代码"])
            default: Self.measureInspectorText(canvas, bg: bg, style: .prose, notice: true, paragraphs: ["中文段", "英文段"])
            }
            try canvas.write(to: output)
            window.orderOut(nil)
        }
        try report.write(to: output.appendingPathComponent("report.md"))
    }

    /// Text in the inspector: the notice and every line start on the column's left edge; prose stays
    /// inside its column; each paragraph's lines are `style.lineHeight` apart (first to last line's
    /// baseline, or a Chinese line's face bottom, over the number of lines between). Paragraphs are a
    /// blank line apart, and the notice sits apart from the text.
    private static func measureInspectorText(_ canvas: AuditCanvas, bg: RGB, style: InspectorTextStyle, notice: Bool, paragraphs names: [String]) {
        let report = Self.report
        let W = canvas.size.width
        let start = InspectorLayout.columnStart(width: W, column: style.column)
        let lines = canvas.segments(in: CGRect(x: 2, y: 2, width: W - 4, height: canvas.size.height - 4), axis: .vertical, bg: bg, minDiff: 20, gap: 2)
        lines.forEach { canvas.mark($0, .systemYellow) }
        // Runs of lines: a gap wider than a line's leading starts a new one.
        var groups: [[Box]] = []
        for line in lines {
            if let last = groups.last?.last, line.minY - last.maxY < style.lineHeight * 0.6 {
                groups[groups.count - 1].append(line)
            } else {
                groups.append([line])
            }
        }
        let noticeLine = notice ? groups.first?.first : nil
        let text = Array(groups.dropFirst(notice ? 1 : 0))
        canvas.mark(CGRect(x: start, y: 0, width: 0.5, height: canvas.size.height), .systemTeal)
        var edges: [(String, Double?)] = []
        if notice { edges.append(("提示", noticeLine?.minX)) }
        for (g, group) in text.enumerated() {
            // Code indents its lines; only its first starts on the edge.
            for (i, line) in group.enumerated() where style.column != nil || i == 0 {
                edges.append(("\(names.indices.contains(g) ? names[g] : "第 \(g + 1) 段")\(i + 1)", line.minX))
            }
        }
        report.line(String(format: "左边（提示行和%@；栏起点 %.1f）", style.column != nil ? "正文各行" : "首行", start), edges, at: start, tolerance: AuditReport.glyphTolerance)
        if let column = style.column {
            let right = text.flatMap { $0 }.map(\.maxX).max() ?? 0
            canvas.mark(CGRect(x: start + column, y: 0, width: 0.5, height: canvas.size.height), .systemTeal)
            report.atLeast(String(format: "正文右缘到栏的右边（栏宽 %.0f，不超出）", column), start + column - right, 0)
        }
        for (g, group) in text.enumerated() {
            let name = names.indices.contains(g) ? names[g] : "第 \(g + 1) 段"
            guard let first = group.first, let last = group.last, group.count >= 2 else {
                report.check("\(name) 行距", nil, style.lineHeight)
                continue
            }
            // Chinese ends at its characters' faces, Latin at the baseline.
            let han = { (box: Box) in canvas.textLine(box, bg: bg, han: name == "中文段").baseline }
            report.check("\(name) 行距（\(group.count) 行）", (han(last) - han(first)) / Double(group.count - 1), style.lineHeight)
        }
        if let noticeLine, let firstText = text.first?.first {
            report.info("提示行到正文首行的可见间隔", String(format: "%.1f", firstText.minY - noticeLine.maxY))
        }
        if style.column == nil, let pair = text.last?.suffix(2), pair.count == 2 {
            // The last two lines of the code sample: as many letters, narrow and wide.
            report.check("等宽：两行同样多的 i 和 m 一样宽", pair.last!.width - pair.first!.width, 0, tolerance: 1)
        }
        canvas.crop(CGRect(x: 0, y: 0, width: min(W, 360), height: 160), "top-left")
    }

    /// JSON in the inspector: the Formatted / Raw Text switch on the left edge with its padding, an `l2`
    /// hairline under it, then the text as code.
    private static func measureInspectorJSON(_ canvas: AuditCanvas, bg: RGB) {
        let report = Self.report
        let W = canvas.size.width
        let layout = InspectorLayout.self
        // The switch's pane: its faint fill and hairline, above the line under the row. Every pixel off the
        // ground counts (`relative: 0`), or the bright labels on it would set the threshold above the pane.
        guard let pane = canvas.ink(in: CGRect(x: 2, y: 2, width: W - 4, height: 2 * layout.switchPadding + 26 - 3), bg: bg, minDiff: 8, relative: 0, flatEdges: true) else {
            report.check("切换", nil, layout.inset)
            return
        }
        canvas.mark(pane, .systemTeal)
        report.check("切换 左边", pane.minX, layout.inset)
        report.check("切换 顶", pane.minY, layout.switchPadding)
        // The selected segment ("Formatted"), its fill a step up from the pane's, one gap inside it; its
        // label judged with the other one's, the control's whole line of words.
        let gap = Theme.Radius.control - Theme.Radius.chip
        let paneFill = canvas.color(at: CGPoint(x: pane.minX + gap / 2 + 0.5, y: pane.midY))
        let segment = Self.shape(canvas, row: CGPoint(x: pane.minX + gap + 2, y: pane.midY), column: CGPoint(x: pane.minX + gap + 12, y: pane.midY), outside: paneFill)
        canvas.mark(segment, .systemTeal)
        let segmentFill = canvas.color(at: CGPoint(x: segment.minX + 3, y: segment.midY))
        if let label = canvas.ink(in: segment.rect.insetBy(dx: 4, dy: 2), bg: segmentFill, minDiff: 25) {
            canvas.mark(label, .systemYellow)
            let line = "\(String(localized: "Formatted", bundle: .module)) \(String(localized: "Raw Text", bundle: .module))"
            Self.checkTextMiddle(canvas, "切换 选中项文字", box: label, bg: segmentFill, text: line, font: .systemFont(ofSize: Theme.FontSize.callout, weight: .semibold), reference: segment.midY, against: "选中项中线")
        } else {
            report.check("切换 选中项文字", nil, 0)
        }
        let rule = pane.maxY + layout.switchPadding
        report.info("切换 高", String(format: "%.1f", pane.height))
        // The hairline: one point of `l2` over the ground, right under the row.
        let expected = bg.overlaid(with: NSColor(Theme.Line.l2))
        report.check("切换下的发丝线颜色（coal 上的 l2，色差）", canvas.color(at: CGPoint(x: W / 2, y: rule + 0.5)).distance(to: expected), 0, tolerance: 3)
        let lines = canvas.segments(in: CGRect(x: 2, y: rule + 2, width: W - 4, height: canvas.size.height - rule - 4), axis: .vertical, bg: bg, minDiff: 20, gap: 2)
        lines.forEach { canvas.mark($0, .systemYellow) }
        report.info("JSON 首行可见左边（「{」自带留白）", String(format: "%.1f（起点 %.0f）", lines.first?.minX ?? 0, layout.inset))
        if lines.count >= 2, let first = lines.first, let last = lines.last {
            // Braces both: the first and last lines.
            let pitch = (canvas.textLine(last, bg: bg).baseline - canvas.textLine(first, bg: bg).baseline) / Double(lines.count - 1)
            report.check("JSON 行距（\(lines.count) 行）", pitch, InspectorTextStyle.code.lineHeight)
        }
        canvas.crop(CGRect(x: 0, y: 0, width: min(W, 360), height: 160), "top-left")
    }

    // MARK: Glass

    /// Tern's window glass at its default settings (Clear material, 60% opacity, anthracite), measured
    /// the same way over white, gray and black on 2026-11-23. The panel's glass should look the same.
    private static let ternWindowGlass: [String: RGB] = [
        "白": RGB(r: 0x47, g: 0x48, b: 0x4C), "中灰": RGB(r: 0x2F, g: 0x31, b: 0x36), "黑": RGB(r: 0x13, g: 0x15, b: 0x1B)
    ]

    /// The real glass over a white, a mid-gray and a black desktop. Each window shows above a plain
    /// window of that color and the screen is captured with `screencapture`, so the window server's blur
    /// is in the picture (an off-screen render draws the material as flat gray). The glass is read in an
    /// empty stretch, and the text tiers are checked against it (WCAG contrast).
    @Test func glass() async throws {
        guard let output = try Self.prepare() else { return }
        let report = Self.report
        report.section("玻璃", "真实屏幕截图：窗口放在纯色窗口前，读空白处的玻璃颜色，按 WCAG 算各级文字的对比度。面板对标 Tern 的窗口玻璃；状态菜单不是玻璃，是不透明的 card（ADR 0035），同样实拍，量它的底和凹进的分组。")
        let screenHeight = try #require(NSScreen.screens.first).frame.height
        let backdrops = [("白", NSColor.white), ("中灰", NSColor(white: 0.5, alpha: 1)), ("黑", NSColor.black)]

        /// Shows each backdrop under `window`, photographs `area` (window points, top-left origin) and
        /// returns the colors read in `probes` (same coordinates), one list per backdrop.
        ///
        /// The photograph also takes in a strip of the backdrop above the window. The backdrop is above
        /// other apps' windows and on every Space, but Mission Control, say, still shows something else
        /// there; then the strip isn't one plain gray, and the photograph is retaken a few times. One
        /// that never shows the backdrop is reported and not kept, since it shows whatever else was on
        /// the screen.
        func photograph(_ window: NSWindow, _ name: String, area: CGRect, probes: [CGRect]) async throws -> [(String, [RGB])] {
            let strip: CGFloat = 24
            let shot = CGRect(x: area.minX, y: -strip, width: area.width, height: area.maxY + strip)
            // Away from the window's corners, where its shadow falls off.
            let stripProbes = [0.25, 0.5, 0.75].map {
                CGRect(x: area.minX + area.width * $0 - 4, y: -strip + 4, width: 8, height: 8)
            }
            var colors: [(String, [RGB])] = []
            for (backdropName, color) in backdrops {
                let backdrop = NSWindow(contentRect: window.frame.insetBy(dx: -60, dy: -60), styleMask: .borderless, backing: .buffered, defer: false)
                backdrop.backgroundColor = color
                backdrop.level = NSWindow.Level(rawValue: window.level.rawValue - 1)
                backdrop.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                backdrop.orderFront(nil)
                defer { backdrop.orderOut(nil) }
                let file = output.appendingPathComponent("glass-\(name)-\(backdropName).png")
                var read: [RGB]?
                for attempt in 1...3 where read == nil {
                    try await Task.sleep(for: .milliseconds(attempt == 1 ? 600 : 1500))
                    let screenArea = CGRect(x: window.frame.minX + shot.minX, y: screenHeight - window.frame.maxY + shot.minY, width: shot.width, height: shot.height)
                    let capture = Process()
                    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    capture.arguments = ["-x", "-R\(Int(screenArea.minX)),\(Int(screenArea.minY)),\(Int(screenArea.width)),\(Int(screenArea.height))", file.path]
                    try capture.run()
                    capture.waitUntilExit()
                    let image = try #require(NSImage(contentsOf: file))
                    let canvas = AuditCanvas(name: "glass-read", image: image, size: shot.size, backdrop: .black)
                    let inShot = { (rect: CGRect) in rect.offsetBy(dx: -shot.minX, dy: -shot.minY) }
                    let backdropRead = stripProbes.map { canvas.background(of: inShot($0)) }
                    let plainGray = backdropRead.allSatisfy { c in
                        c.distance(to: backdropRead[0]) <= 4 && max(c.r, c.g, c.b) - min(c.r, c.g, c.b) <= 4
                    }
                    if plainGray {
                        read = probes.map { canvas.background(of: inShot($0)) }
                    } else {
                        try? FileManager.default.removeItem(at: file)
                    }
                }
                if let read {
                    colors.append((backdropName, read))
                } else {
                    report.check("\(name) \(backdropName)色桌面前的实拍（拍了 3 次，纯色窗口都被挡住）", nil, 0)
                }
            }
            return colors
        }
        /// The glass color read in `probe`.
        func photograph(_ window: NSWindow, _ name: String, area: CGRect, probe: CGRect) async throws -> [(String, RGB)] {
            try await photograph(window, name, area: area, probes: [probe]).map { ($0.0, $0.1[0]) }
        }
        let t1 = RGB(NSColor(Theme.Text.t1)), t2 = RGB(NSColor(Theme.Text.t2)), t3 = RGB(NSColor(Theme.Text.t3))
        let lineL1 = NSColor(Theme.Line.l1)
        // Warn colors only icons, so it needs the 3:1 of a graphic, not the 4.5:1 of text.
        let warn = RGB(NSColor(Theme.Semantic.warn))

        // The panel: window glass. Read right of the empty slot at the left end, left of the search field.
        do {
            let root = makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: root) }
            let store = Self.sampleStore(root: root)
            let controller = Self.panelController(store: store)
            controller.show(on: Self.retinaScreen)
            controller.model.pasteDestination = try Self.pastesIntoFinder()
            try await Task.sleep(for: .milliseconds(900))
            let panel = try #require(NSApp.windows.first { $0.isVisible && $0 is PanelWindow })
            let inset = PanelLayout.inset
            let probe = CGRect(x: inset + PanelLayout.toolbarHeight + 24, y: inset + 4, width: 80, height: PanelLayout.toolbarHeight - 8)
            let area = CGRect(x: 0, y: 0, width: panel.frame.width, height: 160)
            // The second card (not selected), in its meta row between the source app's name and the time.
            let metrics = CardMetrics(size: .init(screenHeight: panel.screen?.frame.height ?? 0))
            let second = inset + metrics.width + inset
            let cardTop = inset * 2 + PanelLayout.toolbarHeight
            let cardProbe = CGRect(x: second + metrics.width * 0.4, y: cardTop + metrics.metaSpace + 2, width: metrics.width * 0.2, height: metrics.iconSize - 4)
            let cards = try await photograph(panel, "面板卡片", area: area, probe: cardProbe)
            for (backdrop, card) in cards {
                report.info("卡片 \(backdrop)色桌面前的底色", card.hex)
                report.atLeast("卡片 \(backdrop)色桌面 t1 对比度（改过的名称、正文）", t1.contrast(with: card), 4.5)
                // The glass card's accepted cost (ADR 0019, 0024): over a white desktop the source app's
                // name and the time read at about 3.2:1. The floor catches them getting fainter.
                report.atLeast("卡片 \(backdrop)色桌面 t2 对比度（来源应用名、时间）", t2.contrast(with: card), 2.5)
                report.atLeast("卡片 \(backdrop)色桌面 warn 对比度（截断标记）", warn.contrast(with: card), 3)
            }
            for (backdrop, glass) in try await photograph(panel, "面板", area: area, probe: probe) {
                let tern = try #require(Self.ternWindowGlass[backdrop])
                report.check("面板 \(backdrop)色桌面前 与 Tern 窗口玻璃的色差", glass.distance(to: tern), 0, tolerance: 8)
                report.info("面板 \(backdrop)色桌面前的玻璃", "\(glass.hex)（Tern \(tern.hex)），t3 对比度 \(String(format: "%.1f", t3.contrast(with: glass)))")
                report.atLeast("面板 \(backdrop)色桌面 t1 对比度", t1.contrast(with: glass), 4.5)
                // As Tern's window glass: secondary text keeps 3:1 over a white desktop, not 4.5.
                report.atLeast("面板 \(backdrop)色桌面 t2 对比度", t2.contrast(with: glass), 3)
            }
            controller.hide()
        }

        // The status menu: its opaque `card` ground (ADR 0035), read in the header between the clip
        // count and the show button; and a group sunk into it, read in the group's left padding, left
        // of the icons. Both permissions are missing, so the group has warn icons. Opaque, the menu
        // reads the same before every desktop; it is photographed all the same, as it ships.
        do {
            let (menu, _) = try await Self.showStatusMenu(missing: true, openAtLogin: .needsApproval)
            let content = try #require(menu.contentView)
            let groups = Self.statusMenuGroups(AuditCanvas(name: "status-menu-groups", view: content, backdrop: NSColor(Theme.Surface.card)))
            let card = try #require(groups.first)
            let edge = StatusMenuView.Layout.groupInset
            let probes = [
                CGRect(x: 130, y: 16, width: 90, height: 20),
                CGRect(x: edge + 2, y: card.minY + edge + 1, width: 5, height: card.height - 2 * edge - 2)
            ]
            for (backdrop, colors) in try await photograph(menu, "状态菜单", area: CGRect(origin: .zero, size: menu.frame.size), probes: probes) {
                let (glass, group) = (colors[0], colors[1])
                report.info("状态菜单 \(backdrop)色桌面前", "底 \(glass.hex)，分组卡片 \(group.hex)；t3 在分组卡片上 \(String(format: "%.1f", t3.contrast(with: group)))")
                report.atLeast("状态菜单 \(backdrop)色桌面 t1 对比度", t1.contrast(with: glass), 4.5)
                report.atLeast("状态菜单 \(backdrop)色桌面 t2 对比度（页头数量、页脚）", t2.contrast(with: glass), 4.5)
                report.atLeast("状态菜单 \(backdrop)色桌面 t3 对比度", t3.contrast(with: glass), 3)
                report.atLeast("分组卡片 \(backdrop)色桌面 t1 对比度（标题、开关打开的轨道）", t1.contrast(with: group), 4.5)
                report.atLeast("分组卡片 \(backdrop)色桌面 t2 对比度（说明、图标、箭头）", t2.contrast(with: group), 4.5)
                report.atLeast("分组卡片 \(backdrop)色桌面 warn 对比度（缺权限的图标）", warn.contrast(with: group), 3)
                // A row under the pointer adds `l1` to the card and lifts its gray parts to t1. The
                // pointer can't be put there, so the pane is the photographed card with `l1` laid on it.
                let lifted = group.overlaid(with: lineL1)
                report.info("分组卡片 \(backdrop)色桌面 悬停的行", "\(lifted.hex)（按 l1 叠加计算）；t2 在上面 \(String(format: "%.1f", t2.contrast(with: lifted)))，所以悬停时升到 t1")
                report.atLeast("分组卡片 \(backdrop)色桌面 悬停的行 t1 对比度", t1.contrast(with: lifted), 4.5)
            }
            menu.orderOut(nil)
        }

        // The update pill in the status menu's header: its ember label (`Accent.label`) on its pane
        // (`Control.fill` on the menu's ground), read in the pill's left end, clear of the arrow and the
        // hairline. Under the pointer the pane steps up to `Control.hoverFill`; the pointer can't be put
        // there, so that pane is the ground beside the pill with `hoverFill` laid on it.
        do {
            let (menu, _) = try await Self.showStatusMenu(missing: false, updateVersion: Self.auditUpdateVersion, openAtLogin: .on)
            let content = try #require(menu.contentView)
            let canvas = AuditCanvas(name: "status-menu-update-header", view: content, backdrop: NSColor(Theme.Surface.card))
            let header = Self.statusMenuHeader(canvas, above: try #require(Self.statusMenuGroups(canvas).first))
            let pill = try #require(header.count > 3 ? header[header.count - 2] : nil)
            let text = header[1]
            let probes = [
                CGRect(x: pill.minX + 5, y: pill.midY - 4, width: 4, height: 8),
                CGRect(x: text.maxX + 4, y: pill.midY - 6, width: pill.minX - text.maxX - 8, height: 12)
            ]
            let label = RGB(NSColor(Theme.Control.primaryLabel))
            let hoverFill = NSColor(Theme.Control.hoverFill)
            for (backdrop, colors) in try await photograph(menu, "状态菜单-有更新", area: CGRect(origin: .zero, size: menu.frame.size), probes: probes) {
                let (pane, glass) = (colors[0], colors[1])
                let hover = glass.overlaid(with: hoverFill)
                report.info("更新胶囊 \(backdrop)色桌面前", "胶囊底 \(pane.hex)（旁边的菜单底 \(glass.hex)），悬停 \(hover.hex)（按 hoverFill 叠加计算）")
                report.atLeast("更新胶囊 \(backdrop)色桌面 ember 字对比度", label.contrast(with: pane), 4.5)
                report.atLeast("更新胶囊 \(backdrop)色桌面 ember 字对比度（悬停）", label.contrast(with: hover), 4.5)
            }
            menu.orderOut(nil)
        }

        // Buttons (`ControlButtonStyle`): the primary button's ember label on its neutral pane, at rest
        // and one step up under the pointer, on the opaque surfaces they sit on: the welcome window's,
        // and `card`, which is also the status menu's ground (where the update pill goes). Opaque, they
        // are rendered.
        do {
            let ember = RGB(NSColor(Theme.Control.primaryLabel))
            let probes = ControlButtonProbe<Color>.probes
            let size = ControlButtonProbe<Color>.size
            func record(_ place: String, _ colors: [RGB]) {
                let (rest, hover, bare) = (colors[0], colors[1], colors[2])
                report.info("主按钮 \(place) 按钮底", "\(rest.hex)，悬停 \(hover.hex)；直接放在底上 ember \(String(format: "%.1f", ember.contrast(with: bare)))（\(bare.hex)）")
                report.atLeast("主按钮 \(place) ember 字对比度", ember.contrast(with: rest), 4.5)
                report.atLeast("主按钮 \(place) ember 字对比度（悬停）", ember.contrast(with: hover), 4.5)
            }

            for (place, surface) in [("欢迎窗口 coal", Theme.Surface.coal), ("欢迎窗口权限卡、状态菜单 card", Theme.Surface.card)] {
                let renderer = ImageRenderer(content: ControlButtonProbe(surface: surface))
                renderer.scale = 2
                let image = try #require(renderer.nsImage)
                let canvas = AuditCanvas(name: "button-\(place)", image: image, size: size, backdrop: NSColor(surface))
                record(place, probes.map { canvas.background(of: $0) })
            }
            report.atLeast("欢迎窗口权限卡 warn 对比度（缺权限的图标）", warn.contrast(with: RGB(NSColor(Theme.Surface.card))), 3)
        }
        try report.write(to: output.appendingPathComponent("report.md"))
    }

    // MARK: App icon

    /// `TROVE_AUDIT_ICON` points at an `.icns` made by `scripts/generate-app-icon.sh`.
    @Test func appIcon() throws {
        guard let output = try Self.prepare(), let path = ProcessInfo.processInfo.environment["TROVE_AUDIT_ICON"] else { return }
        let image = try #require(NSImage(contentsOfFile: path))
        let canvas = AuditCanvas(name: "app-icon", image: image, size: CGSize(width: 512, height: 512), backdrop: NSColor(Theme.Surface.coal))
        let report = Self.report
        report.section("应用图标（1024 画布，单位换算成 512pt）", "macOS 图标网格：圆角方形 824/1024，四边各留 100/1024，即 512pt 画布上 412pt、四边各 50pt。")
        let base = canvas.ink(in: CGRect(x: 0, y: 0, width: 512, height: 512), minDiff: 60, relative: 0.5)
        canvas.mark(base, .systemTeal)
        report.check("底板 宽", base?.width, 412)
        report.check("底板 中心 x", base?.midX, 256)
        report.check("底板 中心 y", base?.midY, 256)
        if let base {
            let white = canvas.color(at: CGPoint(x: base.midX, y: base.minY + 12))
            // Only inside the plate, 8pt clear of its rounded edge. The corners are continuous, which
            // reach further in than a circular arc of the same radius (185.4/1024), so the mask uses a
            // larger one.
            let radius = 230.0 / 1024 * 512 - 8
            let plate = base.rect.insetBy(dx: 8, dy: 8)
            let inside: (CGPoint) -> Bool = { p in
                let cx = min(max(p.x, plate.minX + radius), plate.maxX - radius)
                let cy = min(max(p.y, plate.minY + radius), plate.maxY - radius)
                return hypot(p.x - cx, p.y - cy) <= radius && plate.contains(p)
            }
            let art = canvas.ink(in: plate, bg: white, within: inside, minDiff: 40, relative: 0.3)
            canvas.mark(art)
            report.check("画面外框 中心 x（底板中心）", art?.midX, base.midX)
            report.check("画面外框 中心 y（底板中心）", art?.midY, base.midY)
            report.info("画面 到底板四边", String(format: "左 %.1f，右 %.1f，上 %.1f，下 %.1f", (art?.minX ?? 0) - base.minX, base.maxX - (art?.maxX ?? 0), (art?.minY ?? 0) - base.minY, base.maxY - (art?.maxY ?? 0)))
        }
        try canvas.write(to: output)
        try report.write(to: output.appendingPathComponent("report.md"))
    }

    // MARK: Menu-bar icon

    /// The menu-bar icon as the menu bar inks a template image: black at 85% on a light bar, white on a
    /// dark one; at rest and with a new version waiting. Drawn in memory, no window.
    @Test func menuBarIcon() throws {
        guard let output = try Self.prepare() else { return }
        let report = Self.report
        report.section("菜单栏图标", "模板图 \(Int(MenuBarIcon.size))pt 见方，墨迹高 \(Int(MenuBarIcon.inkHeight))，居中；有新版本时右上角加圆点，周围留一圈透明边。依次是浅色菜单栏、深色菜单栏、浅色带圆点、深色带圆点；每格 \(Int(Self.menuBarCell.width))×\(Int(Self.menuBarCell.height))，图标在格子正中。变淡（暂停记录）由系统画，这里画不出来。")
        let bars: [(name: String, bar: NSColor, ink: NSColor)] = [
            ("浅色", NSColor(white: 0.96, alpha: 1), NSColor(white: 0, alpha: 0.85)),
            ("深色", NSColor(white: 0.16, alpha: 1), .white)
        ]
        let cells = [false, true].flatMap { dot in bars.map { (dot: dot, name: $0.name, bar: $0.bar, ink: $0.ink) } }
        let cell = Self.menuBarCell
        let strip = NSImage(size: NSSize(width: cell.width * CGFloat(cells.count), height: cell.height), flipped: true) { _ in
            for (index, entry) in cells.enumerated() {
                let frame = CGRect(x: cell.width * CGFloat(index), y: 0, width: cell.width, height: cell.height)
                entry.bar.setFill()
                frame.fill()
                let icon = MenuBarIcon.image(updateWaiting: entry.dot)
                let tinted = NSImage(size: icon.size, flipped: false) { rect in
                    icon.draw(in: rect)
                    entry.ink.set()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: CGRect(x: frame.midX - MenuBarIcon.size / 2, y: frame.midY - MenuBarIcon.size / 2, width: MenuBarIcon.size, height: MenuBarIcon.size))
            }
            return true
        }
        let canvas = AuditCanvas(name: "menu-bar-icon", image: strip, size: strip.size, backdrop: .white)
        for (index, entry) in cells.enumerated() {
            let frame = CGRect(x: cell.width * CGFloat(index), y: 0, width: cell.width, height: cell.height)
            let slot = CGRect(x: frame.midX - MenuBarIcon.size / 2, y: frame.midY - MenuBarIcon.size / 2, width: MenuBarIcon.size, height: MenuBarIcon.size)
            let bar = RGB(entry.bar)
            let name = entry.name + (entry.dot ? "带圆点" : "")
            // The mark: left of the dot's corner when there is one.
            let markArea = entry.dot ? CGRect(x: slot.minX - 1, y: slot.minY + MenuBarIcon.dot.height + MenuBarIcon.dotRing, width: slot.width + 2, height: slot.height - MenuBarIcon.dot.height - MenuBarIcon.dotRing + 1) : slot.insetBy(dx: -1, dy: -1)
            if !entry.dot, let mark = canvas.ink(in: markArea, bg: bar, minDiff: 20, relative: 0.3) {
                canvas.mark(mark)
                report.check("\(name) 墨迹高", mark.height, MenuBarIcon.inkHeight)
                report.check("\(name) 墨迹中心 x（格子中线）", mark.midX, slot.midX)
                report.check("\(name) 墨迹中心 y（格子中线）", mark.midY, slot.midY)
                report.info("\(name) 墨迹宽", String(format: "%.1f", mark.width))
            } else if !entry.dot {
                report.check("\(name) 墨迹", nil, 0)
            }
            if entry.dot {
                // Across and down the dot's middle, inside its clear ring: the card's outline passes the
                // ring's corners. The image's y runs up, the render's down.
                let dot = MenuBarIcon.dot
                let center = CGPoint(x: slot.minX + dot.midX, y: slot.maxY - dot.midY)
                let reach = dot.width / 2 + MenuBarIcon.dotRing - 0.25
                let across = canvas.ink(in: CGRect(x: center.x - reach, y: center.y - 0.25, width: 2 * reach, height: 0.5), bg: bar, minDiff: 20, relative: 0.3)
                let down = canvas.ink(in: CGRect(x: center.x - 0.25, y: center.y - reach, width: 0.5, height: 2 * reach), bg: bar, minDiff: 20, relative: 0.3)
                canvas.mark(across.flatMap { a in down.map { Box(minX: a.minX, minY: $0.minY, maxX: a.maxX, maxY: $0.maxY) } }, .systemTeal)
                report.check("\(name) 圆点 宽", across?.width, dot.width)
                report.check("\(name) 圆点 高", down?.height, dot.height)
                report.check("\(name) 圆点 右缘（距图标框右边）", across.map { slot.maxX - $0.maxX }, MenuBarIcon.size - dot.maxX)
                report.check("\(name) 圆点 上缘（距图标框上边）", down.map { $0.minY - slot.minY }, MenuBarIcon.size - dot.maxY)
            }
            canvas.crop(frame, "\(index + 1)")
        }
        try canvas.write(to: output)
        try report.write(to: output.appendingPathComponent("report.md"))
    }

    /// A status item's room on the menu bar, for the menu-bar icon's render.
    private static let menuBarCell = CGSize(width: 32, height: 24)

    // MARK: Status menu switches

    /// The status menu's switch rows read as switches to assistive technologies, with the setting as
    /// their value. SwiftUI builds its accessibility tree only once an assistive client asks for it, so
    /// this asks first, as one; that needs the Accessibility permission for whatever runs the audit.
    @Test func statusMenuSwitches() async throws {
        guard let output = try Self.prepare() else { return }
        let report = Self.report
        report.section("状态菜单 · 开关的辅助功能", "开关所在的行对辅助功能是一个开关，值是开或关。")
        guard AXIsProcessTrusted() else {
            report.info("开关的辅助功能状态", "运行测量的终端没有辅助功能权限，没量")
            try report.write(to: output.appendingPathComponent("report.md"))
            return
        }
        let (window, settings) = try await Self.showStatusMenu(missing: false, openAtLogin: .on)
        defer { window.orderOut(nil) }
        let content = try #require(window.contentView)
        // The query is answered on the main thread, so it is made from another one; and only by an app
        // that has finished launching and may have windows. The policy goes back afterwards, so the
        // tests that run after this one see the process as the others do.
        let policy = NSApp.activationPolicy()
        defer { NSApp.setActivationPolicy(policy) }
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        let pid = getpid()
        let error = await Task.detached {
            var windows: CFTypeRef?
            return AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &windows)
        }.value
        try await Task.sleep(for: .milliseconds(300))
        func call(_ element: NSObject, _ name: String) -> Any? {
            let selector = NSSelectorFromString(name)
            return element.responds(to: selector) ? element.perform(selector)?.takeUnretainedValue() : nil
        }
        func elements(under element: NSObject) -> [NSObject] {
            let children = call(element, "accessibilityChildren") as? [NSObject] ?? []
            return children + children.flatMap { elements(under: $0) }
        }
        let all = elements(under: content)
        for (title, isOn) in [(String(localized: "Link Previews", bundle: .module), settings.linkPreviews),
                              (String(localized: "Show in Dock", bundle: .module), settings.showsDockIcon),
                              (String(localized: "Open at Login", bundle: .module), true),
                              (String(localized: "Pause Recording", bundle: .module), false)] {
            let element = all.first { call($0, "accessibilityLabel") as? String == title }
            let role = element.flatMap { call($0, "accessibilityRole") as? String } ?? "—"
            let value = element.flatMap { call($0, "accessibilityValue") as? NSNumber }?.doubleValue
            report.info("开关「\(title)」辅助功能角色", role + (error == .success ? "" : "（查询出错 \(error.rawValue)）"))
            report.check("开关「\(title)」辅助功能值（\(isOn ? "开" : "关")）", role == NSAccessibility.Role.checkBox.rawValue ? value : nil, isOn ? 1 : 0, tolerance: 0)
        }
        try report.write(to: output.appendingPathComponent("report.md"))
    }
}

enum AuditError: Error, CustomStringConvertible {
    /// Trove's strings came out in another language than the audit asked for.
    case language(requested: String, resolved: String)

    var description: String {
        switch self {
        case let .language(requested, resolved):
            "asked for \(requested) copy, Trove's string bundle resolved to \(resolved)"
        }
    }
}

/// A primary `ControlButtonStyle` button over `surface`, a swatch of the hover fill under it and bare
/// surface to the right, for the button contrast in `LayoutAuditTests.glass`.
private struct ControlButtonProbe<Surface: View>: View {
    let surface: Surface

    static var size: CGSize { CGSize(width: 200, height: inset * 2 + ControlButtonStyle.height * 2 + gap) }
    private static var inset: CGFloat { 20 }
    private static var gap: CGFloat { 12 }
    /// The button's pane (in its left padding, clear of the label), the hover swatch, the bare surface.
    static var probes: [CGRect] {
        let h = ControlButtonStyle.height
        return [
            CGRect(x: inset + 3, y: inset + 8, width: 6, height: h - 16),
            CGRect(x: inset + 20, y: inset + h + gap + 8, width: 40, height: h - 16),
            CGRect(x: size.width - 40, y: inset, width: 30, height: h)
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            Button {} label: { Text(verbatim: "Update") }
                .buttonStyle(.control(isPrimary: true))
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .fill(Theme.Control.hoverFill)
                .frame(width: 80, height: ControlButtonStyle.height)
        }
        .padding(Self.inset)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(surface)
    }
}
