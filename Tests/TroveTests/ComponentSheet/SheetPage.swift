import AppKit
import SwiftUI
import Testing
@testable import Trove

/// What a component sits on: the surfaces of docs/DESIGN.md "表面" and "玻璃". Off-screen there is no
/// window server to blur the desktop behind the glass, so a glass ground is the material flattened over
/// a dark or a light desktop, under the real `GlassTint`.
enum SheetGround: Hashable {
    /// The desktop itself, behind a window with a material of its own (the notice after the panel).
    case desktop(Desktop)
    case coal
    case card
    /// A status menu group: `sunken` on `card`.
    case sunken
    /// The panel's glass (`windowOpacity`).
    case glass(Desktop)
    /// A clip card on the panel's glass (`glassCard`).
    case glassCard(Desktop)
    /// The notice's glass after the panel has gone (`popOpacity`).
    case popGlass(Desktop)

    enum Desktop: Hashable {
        case dark, light

        /// The material behind the tint, over a black and a white desktop: read off the layout audit's
        /// photographs of the glass (docs/DESIGN.md "玻璃": #A7A2AB over white).
        var material: RGB {
            switch self {
            case .dark: RGB(r: 0x1A, g: 0x14, b: 0x19)
            case .light: RGB(r: 0xA7, g: 0xA2, b: 0xAB)
            }
        }

        var title: String { self == .dark ? "深色桌面" : "浅色桌面" }

        /// The desktop: black or white.
        var color: RGB { self == .dark ? RGB(r: 0, g: 0, b: 0) : RGB(r: 255, g: 255, b: 255) }
    }

    var title: String {
        switch self {
        case .desktop(let desktop): desktop.title
        case .coal: "coal"
        case .card: "card"
        case .sunken: "card 上的 sunken"
        case .glass(let desktop): "玻璃 · \(desktop.title)"
        case .glassCard(let desktop): "玻璃卡片 · \(desktop.title)"
        case .popGlass(let desktop): "提示玻璃 · \(desktop.title)"
        }
    }

    /// The ground flattened to one sRGB color, blended as the screen does: what contrast is judged on.
    var rgb: RGB {
        switch self {
        case .desktop(let desktop): desktop.color
        case .coal: RGB(NSColor(Theme.Surface.coal))
        case .card: RGB(NSColor(Theme.Surface.card))
        case .sunken: RGB(NSColor(Theme.Surface.card)).overlaid(with: NSColor(Theme.Surface.sunken))
        case .glass(let desktop): Self.glass(desktop, Theme.Glass.windowOpacity)
        case .glassCard(let desktop): Self.glass(desktop, Theme.Glass.windowOpacity).overlaid(with: NSColor(Theme.Surface.glassCard))
        case .popGlass(let desktop): Self.glass(desktop, Theme.Glass.popOpacity)
        }
    }

    private static func glass(_ desktop: Desktop, _ opacity: Double) -> RGB {
        desktop.material.overlaid(with: NSColor(Theme.Glass.tint).withAlphaComponent(opacity))
    }

    /// The ground as the app draws it.
    @ViewBuilder var view: some View {
        switch self {
        case .desktop(let desktop): desktop.color.color
        case .coal: Theme.Surface.coal
        case .card: Theme.Surface.card
        case .sunken: Theme.Surface.sunken.background(Theme.Surface.card)
        case .glass(let desktop): GlassTint(opacity: Theme.Glass.windowOpacity).background(desktop.material.color)
        case .glassCard(let desktop):
            Theme.Surface.glassCard.background(GlassTint(opacity: Theme.Glass.windowOpacity)).background(desktop.material.color)
        case .popGlass(let desktop): GlassTint(opacity: Theme.Glass.popOpacity).background(desktop.material.color)
        }
    }
}

extension RGB {
    var color: Color { Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255) }
    /// For CSS.
    var css: String { "rgb(\(Int(r.rounded())), \(Int(g.rounded())), \(Int(b.rounded())))" }
}

/// One column of a specimen table: the component on a ground, at rest or as under the pointer.
struct SheetColumn {
    let ground: SheetGround
    let hovered: Bool

    static func rest(on ground: SheetGround) -> SheetColumn { SheetColumn(ground: ground, hovered: false) }
    static func hovered(on ground: SheetGround) -> SheetColumn { SheetColumn(ground: ground, hovered: true) }

    /// At rest and hovered, on each of `grounds`.
    static func restAndHover(on grounds: [SheetGround]) -> [SheetColumn] {
        grounds.flatMap { [rest(on: $0), hovered(on: $0)] }
    }

    /// At rest only, on each of `grounds`.
    static func rest(on grounds: [SheetGround]) -> [SheetColumn] { grounds.map(rest(on:)) }
}

/// One row of a specimen table: a variant of the component.
struct SheetRow {
    let title: String
    let view: AnyView

    init<V: View>(_ title: String, @ViewBuilder _ view: () -> V) {
        self.title = title
        self.view = AnyView(view())
    }
}

/// The component sheet as an HTML page: sections of specimen tables, each cell a 2x render of real
/// components (`render`), and token tables whose values are read from `Theme` as the page is made.
@MainActor
final class SheetPage {
    let directory: URL
    let language: String
    private var html: [String] = []
    private var toc: [(id: String, title: String)] = []
    private var images = 0

    init(directory: URL, language: String) {
        self.directory = directory
        self.language = language
    }

    func section(_ title: String, _ note: String? = nil) {
        let id = "s\(toc.count + 1)"
        toc.append((id, title))
        html.append("<h2 id=\"\(id)\">\(escape(title))</h2>")
        if let note { html.append("<p class=\"note\">\(note)</p>") }
    }

    func heading(_ title: String, _ note: String? = nil) {
        html.append("<h3>\(escape(title))</h3>")
        if let note { html.append("<p class=\"note\">\(note)</p>") }
    }

    func raw(_ text: String) { html.append(text) }

    /// A table of a component's variants (rows) on its grounds, at rest and hovered (columns).
    func specimens(_ title: String, _ note: String? = nil, columns: [SheetColumn], rows: [SheetRow]) async throws {
        heading(title, note)
        var head1 = "<tr><th></th>"
        var groups: [(SheetGround, Int)] = []
        for column in columns {
            if let last = groups.last, last.0 == column.ground { groups[groups.count - 1].1 += 1 } else { groups.append((column.ground, 1)) }
        }
        for (ground, span) in groups { head1 += "<th colspan=\"\(span)\">\(escape(ground.title))</th>" }
        head1 += "</tr>"
        var head2 = "<tr><th></th>"
        let showsStates = columns.contains(where: \.hovered)
        for column in columns { head2 += "<th class=\"state\">\(showsStates ? (column.hovered ? "悬停" : "静止") : "")</th>" }
        head2 += "</tr>"
        var body = ""
        for row in rows {
            body += "<tr><th class=\"row\">\(escape(row.title))</th>"
            for column in columns {
                let cell = row.view
                    .padding(12)
                    .background(column.ground.view)
                    .environment(\.drawsHovered, column.hovered)
                    .environment(\.sheetGround, column.ground)
                body += "<td>\(try await image(cell))</td>"
            }
            body += "</tr>"
        }
        html.append("<table class=\"specimens\">\(head1)\(showsStates ? head2 : "")\(body)</table>")
    }

    /// `view` rendered, as an `<img>` at its size in points.
    func image<V: View>(_ view: V) async throws -> String {
        images += 1
        let name = String(format: "%03d.png", images)
        let size = try await Self.render(view, to: directory.appendingPathComponent(name))
        return "<img src=\"\(name)\" width=\"\(Int(size.width.rounded()))\" height=\"\(Int(size.height.rounded()))\" alt=\"\">"
    }

    /// Renders `view` into an sRGB bitmap at 2x and writes it as a PNG. The view sits in a window that is
    /// never ordered in, so nothing shows on the screen; being in a window is what makes SwiftUI run its
    /// `onAppear`, and entrances (`popIn`, `fadeIn`) are let land before the picture is taken. Drawn into
    /// an sRGB context, translucent fills blend as the app's windows do; a cached bitmap blends in Generic
    /// RGB and comes out lighter. The material views are hidden: with no window server compositing, they
    /// have nothing to blur, and every glass ground paints its material flattened instead (`SheetGround`).
    static func render<V: View>(_ view: V, to url: URL) async throws -> CGSize {
        let host = NSHostingView(rootView: view.transaction { $0.disablesAnimations = true })
        host.appearance = NSAppearance(named: .darkAqua)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil }
        for _ in 0..<2 {
            window.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(40))
        }
        hideMaterials(in: host)
        let size = host.bounds.size
        let scale: CGFloat = 2
        let context = try #require(CGContext(
            data: nil, width: Int((size.width * scale).rounded()), height: Int((size.height * scale).rounded()),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.scaleBy(x: scale, y: scale)
        host.displayIgnoringOpacity(host.bounds, in: NSGraphicsContext(cgContext: context, flipped: false))
        let rep = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
        return size
    }

    private static func hideMaterials(in view: NSView) {
        for sub in view.subviews {
            if sub is NSVisualEffectView { sub.isHidden = true }
            hideMaterials(in: sub)
        }
    }

    func write(languages: [String]) throws {
        let switcher = languages.map { other in
            other == language ? "<b>\(other)</b>" : "<a href=\"../\(other)/index.html\">\(other)</a>"
        }.joined(separator: " · ")
        let contents = toc.map { "<a href=\"#\($0.id)\">\(escape($0.title))</a>" }.joined(separator: "")
        let page = """
        <!doctype html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <title>Trove 组件样张 · \(language)</title>
        <style>
        :root { color-scheme: dark; }
        body { margin: 0; background: #0b0c0f; color: #c9ccd4; font: 13px/1.6 -apple-system, "PingFang SC", sans-serif; }
        header { position: sticky; top: 0; z-index: 1; background: #0b0c0fee; border-bottom: 1px solid #22252c; padding: 10px 32px; }
        header h1 { display: inline; font-size: 15px; margin: 0 16px 0 0; }
        nav a { color: #9ca3b5; margin-right: 14px; text-decoration: none; }
        nav a:hover { color: #fff; }
        main { padding: 8px 32px 64px; }
        h2 { font-size: 18px; margin: 40px 0 4px; padding-top: 8px; border-top: 1px solid #22252c; }
        h3 { font-size: 14px; margin: 28px 0 4px; }
        p.note { color: #8a90a0; margin: 0 0 10px; max-width: 980px; }
        code { font: 12px ui-monospace, Menlo, monospace; color: #b8bdca; }
        table { border-collapse: separate; border-spacing: 6px 6px; margin-left: -6px; }
        th { font-weight: 500; color: #8a90a0; text-align: left; vertical-align: middle; font-size: 12px; }
        th.row { padding-right: 10px; white-space: nowrap; }
        th.state { font-weight: 400; color: #6b7080; }
        td { vertical-align: middle; }
        td img { display: block; }
        table.tokens td, table.tokens th { padding: 2px 10px 2px 0; }
        .swatch { width: 92px; height: 30px; border-radius: 6px; display: flex; align-items: center; justify-content: center; font: 600 12px -apple-system, "PingFang SC", sans-serif; }
        .ratio { font: 11px ui-monospace, Menlo, monospace; color: #8a90a0; text-align: center; }
        .ratio.low { color: #f27169; }
        .ratio.mid { color: #efb146; }
        </style>
        </head>
        <body>
        <header><h1>Trove 组件样张</h1><span>\(switcher)</span><nav>\(contents)</nav></header>
        <main>
        \(html.joined(separator: "\n"))
        </main>
        </body>
        </html>
        """
        try page.write(to: directory.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
    }

    private func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}

private struct SheetGroundKey: EnvironmentKey {
    static let defaultValue = SheetGround.coal
}

extension EnvironmentValues {
    /// The ground of the specimen cell a view is drawn in, for a specimen that brings its own backing.
    var sheetGround: SheetGround {
        get { self[SheetGroundKey.self] }
        set { self[SheetGroundKey.self] = newValue }
    }
}
