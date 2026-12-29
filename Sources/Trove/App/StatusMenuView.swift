import AppKit
import SwiftUI

/// The status menu's content, laid out like a grouped settings list: a header (Trove's icon, the clip
/// count, the update pill when a new version waits, and a gray icon button that shows the panel), the
/// missing permissions and the settings each in a grouped card, and a footer of two gray text buttons.
/// Nothing in it is ember at rest; ember is only for "now" (docs/DESIGN.md "强调色与着色"), here a new
/// version or a shortcut being recorded.
/// `StatusMenuController` presents it in a borderless drop-down under the menu-bar icon and supplies
/// the snapshot values and actions.
struct StatusMenuView: View {
    @ObservedObject var settings: AppSettings
    /// Whether Trove opens at login: the system's, not a setting of Trove's (docs/adr/menu-bar-and-settings.md).
    @ObservedObject var openAtLogin: OpenAtLogin
    /// Whether recording is paused: the monitor's, for this launch only (docs/adr/capture-and-storage.md).
    @ObservedObject var monitor: ClipboardMonitor
    @ObservedObject var screenshots: ScreenshotWatcher
    let clipCount: Int
    let version: String
    let accessibilityTrusted: Bool
    let clipboardAccessNeedsAction: Bool
    let shortcutRegistered: Bool
    let canCheckForUpdates: Bool
    /// The new version a scheduled check found (`UpdateReminder`), offered as "↑ 更新" in the header;
    /// nil when there's none.
    let updateVersion: String?

    var onShow: () -> Void
    var onClearHistory: () -> Void
    /// Sparkle's check for updates: from the footer, and from the update pill, where it brings the
    /// waiting update's window to the front.
    var onCheckUpdates: () -> Void
    /// Dismiss the status menu (Esc).
    var onClose: () -> Void
    var onGrantAccessibility: () -> Void
    var onAllowClipboardAccess: () -> Void
    var onAllowScreenshotFolder: () -> Void
    var onQuit: () -> Void

    /// One grid for the whole menu (docs/DESIGN.md "对齐"): content keeps `inset` from both menu edges,
    /// group cards keep `groupInset`; icons center on one column and text starts on one line after it,
    /// from the header down to the last row.
    enum Layout {
        static let width: CGFloat = 300
        /// Menu edge to content, on both sides: the header, the rows in the groups, the footer.
        static let inset: CGFloat = 16
        /// Menu edge to a group card. The card's radius (`Radius.control`) is the menu's
        /// (`Radius.panel`) less this, so the two corners are concentric.
        static let groupInset: CGFloat = 8
        /// A group card's edge to its rows' content.
        static let groupPadding: CGFloat = inset - groupInset
        /// Between the groups, and from the last group to the footer.
        static let groupGap: CGFloat = 8
        /// Icons center in this column; text starts `iconGap` after it.
        static let iconColumn: CGFloat = 20
        static let iconGap: CGFloat = 8
        /// A group card's edge to where its rows' text starts, and its hairlines with it.
        static let textStart: CGFloat = groupPadding + iconColumn + iconGap
        /// A one-line row. A row's height comes from its text and this padding above and below it, so a
        /// second line makes it 44; the controls at its end fit inside it.
        static let rowHeight: CGFloat = 36
        static let rowPadding: CGFloat = 7
        /// The header's app icon: its visible rounded square, centered on the icon column.
        static let appIcon: CGFloat = 24
        static let headerPadding: CGFloat = 12
        /// The show button's square (`ToolbarIconButtonStyle`, as tall as the panel's toolbar) is wider
        /// than its glyph: `dock.rectangle` at `title3` inks 18pt of the 28. The square hangs past the
        /// content edge by half the difference, so the glyph's visible edge sits on it (docs/adr/visual.md).
        static let showButtonOverhang: CGFloat = 5
        /// The update pill's arrow to its label.
        static let pillIconGap: CGFloat = 4
        static let footerHeight: CGFloat = 36
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            VStack(spacing: Layout.groupGap) {
                if !accessibilityTrusted || clipboardAccessNeedsAction {
                    permissions
                }
                settingsGroup
            }
            .padding(.horizontal, Layout.groupInset)

            footer
                .padding(.top, Layout.groupGap)
        }
        .frame(width: Layout.width)
        // As tall as the content wants: the controller sizes the window to the view's fitting size,
        // which is otherwise the smallest it can be, and a row with a second line would be squeezed
        // back to `rowHeight`.
        .fixedSize(horizontal: false, vertical: true)
        // Tern's `popIn` for the content; the window only fades (`NSWindow.fadeIn`).
        .popIn(nudge: -Theme.Motion.Nudge.small)
        // Opaque `card`, not glass (docs/adr/menu-bar-and-settings.md): the same before every desktop, with its groups sunk into
        // it. Glass lightened to match would let a light desktop push it lighter still, past what the
        // ember of the update pill can stand out on.
        .background(Theme.Surface.card)
        // Round the whole thing: the borderless panel has no chrome of its own, and its window shadow
        // follows this rounded opaque shape.
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                .strokeBorder(Theme.Line.l2, lineWidth: 1)
        }
        // Esc dismisses the menu. A borderless panel doesn't close on Esc for free; this routes the cancel
        // command. While the shortcut recorder is recording, its local key monitor eats Esc first
        // (monitors run ahead of the responder chain), so Esc cancels recording rather than closing.
        .onExitCommand { onClose() }
    }

    // MARK: Header

    /// The summon shortcut as key-cap symbols, e.g. "⇧⌘V".
    private var shortcutKeys: String { settings.shortcut.symbols.joined() }

    private var header: some View {
        HStack(spacing: Layout.iconGap) {
            // Wider than the icon column; centered on it like every row icon below.
            AppIconImage(image: NSApp.applicationIconImage, size: Layout.appIcon)
                .frame(width: Layout.iconColumn)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "Trove")
                    .font(.system(size: Theme.FontSize.body, weight: .semibold))
                    .foregroundStyle(Theme.Text.t1)
                Text(clipCount == 1
                     ? String(localized: "1 clip kept", bundle: .module)
                     : String(format: String(localized: "%lld clips kept", bundle: .module), clipCount))
                    .font(.system(size: Theme.FontSize.subheadline))
                    .foregroundStyle(Theme.Text.t2)
            }
            Spacer(minLength: Layout.iconGap)
            // The header's trailing controls, right to left: showing the panel, then (when a new version
            // waits) the update pill, the menu's one ember (docs/adr/distribution.md).
            if let updateVersion {
                Button(action: onCheckUpdates) {
                    HStack(spacing: Layout.pillIconGap) {
                        let update = String(localized: "Update", bundle: .module)
                        Image(systemName: "arrow.up")
                        Text(verbatim: update)
                            .inkCentered(update, font: ControlButtonStyle.font)
                    }
                }
                .buttonStyle(.control(isPrimary: true, shape: .capsule))
                .help(String(localized: "Update to v\(updateVersion)", bundle: .module))
            }
            Button(action: onShow) {
                Image(systemName: "dock.rectangle")
            }
            .buttonStyle(.toolbarIcon)
            .help(String(localized: "Show Trove (\(shortcutKeys))", bundle: .module))
            .accessibilityLabel(String(localized: "Show Trove", bundle: .module))
            .padding(.trailing, -Layout.showButtonOverhang)
        }
        .padding(.horizontal, Layout.inset)
        .padding(.vertical, Layout.headerPadding)
    }

    // MARK: Permissions

    /// Each missing permission on its own row, straight to where it is granted. Only the icon carries
    /// `warn` (docs/DESIGN.md "语义色").
    private var permissions: some View {
        MenuGroup {
            if !accessibilityTrusted {
                MenuRow(action: onGrantAccessibility) {
                    RowLabel(
                        icon: "lock.shield.fill", warn: true,
                        title: String(localized: "Turn On Auto-Paste", bundle: .module),
                        detail: String(localized: "Needs \(PermissionGuide.accessibilityName)", bundle: .module)
                    )
                    Spacer(minLength: Layout.iconGap)
                    RowChevron()
                }
            }
            if !accessibilityTrusted && clipboardAccessNeedsAction {
                rowHairline
            }
            if clipboardAccessNeedsAction {
                MenuRow(action: onAllowClipboardAccess) {
                    RowLabel(
                        icon: "doc.on.clipboard.fill", warn: true,
                        title: String(localized: "Allow Clipboard Access", bundle: .module),
                        detail: String(localized: "Allow Trove in Paste from Other Apps", bundle: .module)
                    )
                    Spacer(minLength: Layout.iconGap)
                    RowChevron()
                }
            }
        }
    }

    // MARK: Settings

    private var settingsGroup: some View {
        MenuGroup {
            shortcutRow
            rowHairline
            toggleRow(icon: "link", title: String(localized: "Link Previews", bundle: .module), isOn: $settings.linkPreviews)
            rowHairline
            // Not `dock.rectangle`: the header's show button has it.
            toggleRow(
                icon: "dock.arrow.up.rectangle", title: String(localized: "Show in Dock", bundle: .module),
                isOn: $settings.showsDockIcon
            )
            rowHairline
            if openAtLogin.presentation != .hidden {
                openAtLoginRow
                rowHairline
            }
            screenshotFilesRow
            rowHairline
            // Beside clearing the history: both are about what Trove keeps.
            toggleRow(icon: "pause.circle", title: String(localized: "Pause Recording", bundle: .module), isOn: Binding(
                get: { monitor.isPaused },
                set: { monitor.setPaused($0) }
            ))
            rowHairline
            MenuRow(action: onClearHistory) {
                RowLabel(icon: "trash", title: String(localized: "Clear History", bundle: .module))
                Spacer(minLength: Layout.iconGap)
            }
        }
    }

    private var shortcutRow: some View {
        HStack(spacing: Layout.iconGap) {
            RowLabel(
                icon: "command", warn: !shortcutRegistered,
                title: String(localized: "Shortcut", bundle: .module),
                // Another app already owns this combination; the panel can't be summoned with it.
                detail: shortcutRegistered ? nil : String(localized: "In use by another app", bundle: .module)
            )
            Spacer(minLength: Layout.iconGap)
            ShortcutRecorder(settings: settings)
        }
        .menuRowFrame()
    }

    /// A switch while the menu can change the login item. When only System Settings can (the system
    /// waits for the user's approval, or the change from the menu didn't take), the row has no switch:
    /// like a missing permission's row, it says why and leads there.
    @ViewBuilder private var openAtLoginRow: some View {
        let title = String(localized: "Open at Login", bundle: .module)
        switch openAtLogin.presentation {
        case .hidden:
            EmptyView()
        case .toggle(let isOn):
            toggleRow(icon: "power", title: title, isOn: Binding(
                get: { isOn },
                set: { if $0 != isOn { openAtLogin.click() } }
            ))
        case .needsApproval, .changeFailed:
            MenuRow(action: openAtLogin.click) {
                RowLabel(
                    icon: "power", warn: true, title: title,
                    detail: openAtLogin.presentation == .needsApproval
                        ? String(localized: "Needs approval in Login Items", bundle: .module)
                        : String(localized: "Couldn't change it. Try Login Items.", bundle: .module)
                )
                Spacer(minLength: Layout.iconGap)
                RowChevron()
            }
        }
    }

    /// A switch, or, when the user hasn't let Trove into the folder, a row to System Settings: the system
    /// asks only once.
    @ViewBuilder private var screenshotFilesRow: some View {
        let icon = "camera.viewfinder"
        let title = String(localized: "Record Screenshot Files", bundle: .module)
        if screenshots.accessDenied {
            MenuRow(action: onAllowScreenshotFolder) {
                RowLabel(
                    icon: icon, warn: true, title: title,
                    detail: String(localized: "Needs approval in Files & Folders", bundle: .module)
                )
                Spacer(minLength: Layout.iconGap)
                RowChevron()
            }
        } else {
            toggleRow(icon: icon, title: title, isOn: $settings.recordsScreenshotFiles)
        }
    }

    /// The whole row flips the setting. It reads as a switch to assistive technologies: its value is
    /// whether it is on.
    private func toggleRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        MenuRow {
            isOn.wrappedValue.toggle()
        } content: {
            RowLabel(icon: icon, title: title)
            Spacer(minLength: Layout.iconGap)
            MiniSwitch(isOn: isOn.wrappedValue)
        }
        // Assistive technologies get a standard switch: its title, on or off, and flipping it flips
        // the setting.
        .accessibilityRepresentation {
            Toggle(title, isOn: isOn)
        }
    }

    /// Between two rows of a group: from where the text starts to where the content ends, as in the
    /// welcome window's permission card.
    private var rowHairline: some View {
        Rectangle().fill(Theme.Line.l1).frame(height: 1)
            .padding(.leading, Layout.textStart)
            .padding(.trailing, Layout.groupPadding)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 0) {
            // The two ends are judged each on its own words (`inkCentered`).
            if canCheckForUpdates {
                let check = "v\(version) · " + String(localized: "Check for Updates", bundle: .module)
                Button(action: onCheckUpdates) {
                    Text(verbatim: check).inkCentered(check, font: TextButtonStyle.font)
                }
                .buttonStyle(.text)
            } else {
                // A development build can't check for updates: only the version.
                Text(verbatim: "v\(version)")
                    .inkCentered("v\(version)", font: TextButtonStyle.font)
                    .modifier(TextButtonText(hovering: false))
            }
            Spacer(minLength: Layout.iconGap)
            Button(action: onQuit) {
                let quit = String(localized: "Quit", bundle: .module)
                Text(verbatim: quit).inkCentered(quit, font: TextButtonStyle.font)
            }
            .buttonStyle(.text)
        }
        // A text button's hover pane reaches past its text; the text stays on the content edges.
        .padding(.horizontal, Layout.inset - TextButtonStyle.padding)
        .frame(height: Layout.footerHeight)
        .overlay(alignment: .top) {
            // Full width: it sets the footer apart from the groups.
            Rectangle().fill(Theme.Line.l1).frame(height: 1)
        }
    }
}

/// A group sunk into the menu's ground (`sunken`) with an `l1` hairline, as the lines between its rows
/// (docs/adr/menu-bar-and-settings.md). Its rows' hover fills are clipped to its corners.
private struct MenuGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        VStack(spacing: 0) { content }
            .background(Theme.Surface.sunken)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Theme.Line.l1, lineWidth: 1) }
    }
}

private extension View {
    /// A row in a group: content on the menu's grid, at least `rowHeight` tall (the text column adds
    /// `rowPadding` above and below itself).
    func menuRowFrame() -> some View {
        padding(.horizontal, StatusMenuView.Layout.groupPadding)
            .frame(maxWidth: .infinity, minHeight: StatusMenuView.Layout.rowHeight, alignment: .leading)
    }
}

/// The icon column and the text after it: a title, and under it a detail line when there is one.
/// Under the pointer (`MenuRow`) the gray parts step up to `t1` (docs/DESIGN.md "悬停"); a `warn` icon
/// keeps its color, since only icons carry it.
private struct RowLabel: View {
    let icon: String
    var warn = false
    let title: String
    var detail: String?
    @Environment(\.menuRowLifted) private var lifted

    static let titleFont = NSFont.systemFont(ofSize: Theme.FontSize.body)

    var body: some View {
        HStack(spacing: StatusMenuView.Layout.iconGap) {
            Image(systemName: icon)
                .font(.system(size: Theme.FontSize.body))
                .foregroundStyle(warn ? Theme.Semantic.warn : lifted ? Theme.Text.t1 : Theme.Text.t2)
                .frame(width: StatusMenuView.Layout.iconColumn)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                if let detail {
                    // Half of a block the icon centers on: stays as set.
                    titleText
                    Text(detail)
                        .font(.system(size: Theme.FontSize.subheadline))
                        .foregroundStyle(lifted ? Theme.Text.t1 : Theme.Text.t2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    // One line on the icon: centered on what it reads as.
                    titleText.inkCentered(title, font: Self.titleFont)
                }
            }
            .padding(.vertical, StatusMenuView.Layout.rowPadding)
        }
        // The text takes the room it needs before the spacer; it wraps only when the row has none left.
        .layoutPriority(1)
    }

    private var titleText: some View {
        Text(title)
            .font(Font(Self.titleFont))
            .foregroundStyle(Theme.Text.t1)
    }
}

/// The trailing mark of a row that leads somewhere else; `t1` under the pointer, like the row's label.
private struct RowChevron: View {
    @Environment(\.menuRowLifted) private var lifted

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: Theme.FontSize.subheadline, weight: .semibold))
            .foregroundStyle(lifted ? Theme.Text.t1 : Theme.Text.t2)
    }
}

/// Whether the pointer is over the `MenuRow` a view is in.
private struct MenuRowLiftedKey: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var menuRowLifted: Bool {
        get { self[MenuRowLiftedKey.self] }
        set { self[MenuRowLiftedKey.self] = newValue }
    }
}

/// A row in a group that does something when clicked. It has no pane of its own, so under the pointer
/// an `l1` one appears and its gray parts step up to `t1` (docs/DESIGN.md "悬停"): on the pane, `t2`
/// would fall under 4.5:1 over a white desktop.
private struct MenuRow<Content: View>: View {
    var action: () -> Void
    @ViewBuilder var content: Content
    @Hovering private var hovering

    var body: some View {
        Button(action: action) {
            HStack(spacing: StatusMenuView.Layout.iconGap) { content }
                .environment(\.menuRowLifted, hovering)
                .menuRowFrame()
                .background(hovering ? Theme.Line.l1 : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .onHover { hovering = $0 }
        .animation(Theme.Motion.ease, value: hovering)
    }
}

/// A small switch drawn on the row (the row owns the click). On is the bright end of the neutral
/// ladder, not ember: a `t1` track under a `coal` knob (docs/DESIGN.md "强调色与着色"). Off stays back
/// with the row's other gray parts: an `l3` track under a `t2` knob (docs/adr/menu-bar-and-settings.md).
struct MiniSwitch: View {
    let isOn: Bool

    var body: some View {
        // The colors ease and the knob slides: under reduced motion the knob lands at once while the
        // colors still fade.
        Capsule()
            .fill(isOn ? Theme.Text.t1 : Theme.Line.l3)
            .animation(Theme.Motion.ease, value: isOn)
            .frame(width: 26, height: 15)
            .overlay(
                Circle().fill(isOn ? Theme.Surface.coal : Theme.Text.t2)
                    .animation(Theme.Motion.ease, value: isOn)
                    .padding(2),
                alignment: isOn ? .trailing : .leading
            )
            .animation(Theme.Motion.out(), value: isOn)
    }
}

