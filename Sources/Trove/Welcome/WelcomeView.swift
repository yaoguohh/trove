import AppKit
import SwiftUI

/// The welcome window's content: Trove's icon and a headline, four lines on how Trove is used (fresh
/// install only; once Accessibility is granted, two steps to try it in their place), then the two
/// permissions with their live state and the action that fixes each.
struct WelcomeView: View {
    let reason: WelcomeController.Reason
    /// The summon shortcut as key-cap symbols, e.g. "⇧⌘V".
    let shortcut: String
    @ObservedObject var status: PermissionStatus
    @ObservedObject var tryIt: TryItProgress
    var onGrantAccessibility: () -> Void
    var onOpenClipboardSettings: () -> Void
    var onDone: () -> Void

    /// The window's grid (docs/DESIGN.md "对齐"). Feature tiles and the permission card share the left
    /// edge, and feature text and permission text start on one line: the permission icon column is the
    /// tile's width less the card's padding.
    enum Layout {
        static let width: CGFloat = 440
        /// Window edge to content on the sides and at the bottom.
        static let inset: CGFloat = 28
        /// Title bar to the icon: the view starts under the transparent title bar.
        static let top: CGFloat = 40
        static let sectionGap: CGFloat = 24
        static let appIcon: CGFloat = 52
        static let tile: CGFloat = 30
        static let iconGap: CGFloat = 12
        static let cardPadding: CGFloat = 12
        static let permissionIcon: CGFloat = tile - cardPadding
        /// Between the usage lines, and between the steps to try.
        static let rowGap: CGFloat = 16
        /// "Try It" to its first step.
        static let tryItGap: CGFloat = 12
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.sectionGap) {
            header
            if reason == .firstLaunch {
                // The steps take the usage lines' place: both stay laid out, so the window keeps its height
                // when one fades into the other. The steps are shorter, so they sit in the middle of the
                // place, not at its top with a gap under them.
                ZStack(alignment: .leading) {
                    features
                        .opacity(showsTryIt ? 0 : 1)
                        .accessibilityHidden(showsTryIt)
                    tryItSteps
                        .opacity(showsTryIt ? 1 : 0)
                        .accessibilityHidden(!showsTryIt)
                }
                .animation(Theme.Motion.ease(Theme.Motion.Duration.appear), value: showsTryIt)
            }
            permissions
            HStack {
                Spacer()
                // Return goes to whichever button looks primary: "Allow" while Accessibility is missing,
                // then "Done". "Later" answers Esc.
                Button(action: onDone) {
                    let label = status.accessibilityGranted ? String(localized: "Done", bundle: .module) : String(localized: "Later", bundle: .module)
                    Text(verbatim: label).inkCentered(label, font: ControlButtonStyle.font)
                }
                .buttonStyle(.control(isPrimary: status.accessibilityGranted))
                .keyboardShortcut(status.accessibilityGranted ? .defaultAction : .cancelAction)
            }
        }
        .padding(.horizontal, Layout.inset)
        .padding(.top, Layout.top)
        .padding(.bottom, Layout.inset)
        .frame(width: Layout.width)
        .background(Theme.Surface.coal)
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 6) {
            AppIconImage(image: NSApp.applicationIconImage, size: Layout.appIcon)
                .padding(.bottom, 10)
            Text(reason == .firstLaunch ? String(localized: "Welcome to Trove", bundle: .module) : String(localized: "Turn On Auto-Paste", bundle: .module))
                .font(.system(size: Theme.FontSize.title2, weight: .bold))
                .foregroundStyle(Theme.Text.t1)
            Text(reason == .firstLaunch
                 ? String(localized: "Everything you copy, one shortcut away.", bundle: .module)
                 : String(localized: "This clip is on the clipboard, so ⌘V pastes it. Once Trove has access, choosing a card pastes it for you.", bundle: .module))
                .font(.system(size: Theme.FontSize.body))
                .foregroundStyle(Theme.Text.t2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: How Trove is used

    private var features: some View {
        VStack(alignment: .leading, spacing: Layout.rowGap) {
            feature(icon: "keyboard",
                    title: String(localized: "Press \(shortcut) in any app", bundle: .module),
                    detail: String(localized: "Your clipboard history opens over the app you're in.", bundle: .module))
            feature(icon: "return",
                    title: String(localized: "Choose a card to paste it", bundle: .module),
                    detail: String(localized: "Return or a click puts it into the field you were typing in.", bundle: .module))
            feature(icon: "pin.fill",
                    title: String(localized: "Pin what you reuse", bundle: .module),
                    detail: String(localized: "Pinned clips come first. Pinned clips and clips in a pinboard are never cleared.", bundle: .module))
            feature(icon: "menubar.rectangle",
                    title: String(localized: "Right-click the menu bar icon", bundle: .module),
                    detail: String(localized: "Settings, updates and Quit are there.", bundle: .module))
        }
    }

    /// A neutral tile: the window's one ember is its primary button.
    private func feature(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: Layout.iconGap) {
            Image(systemName: icon)
                .font(.system(size: Theme.FontSize.body, weight: .semibold))
                .foregroundStyle(Theme.Text.t2)
                .frame(width: Layout.tile, height: Layout.tile)
                .background(Theme.Line.l1, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: Theme.FontSize.body, weight: .semibold)).foregroundStyle(Theme.Text.t1)
                Text(detail).font(.system(size: Theme.FontSize.callout)).foregroundStyle(Theme.Text.t2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Try it

    /// A fresh install, once Auto-Paste works: the moment to try the whole thing.
    private var showsTryIt: Bool {
        Self.showsTryIt(reason: reason, accessibilityGranted: status.accessibilityGranted)
    }

    static func showsTryIt(reason: WelcomeController.Reason, accessibilityGranted: Bool) -> Bool {
        reason == .firstLaunch && accessibilityGranted
    }

    private var tryItSteps: some View {
        VStack(alignment: .leading, spacing: Layout.tryItGap) {
            Text("Try It", bundle: .module)
                .font(.system(size: Theme.FontSize.callout, weight: .semibold))
                .foregroundStyle(Theme.Text.t2)
            VStack(alignment: .leading, spacing: Layout.rowGap) {
                step(1, done: tryIt.copied,
                     title: String(localized: "Copy some text in any app", bundle: .module),
                     detail: String(localized: "It goes into your clipboard history on its own.", bundle: .module))
                step(2, done: tryIt.summoned,
                     title: String(localized: "Then press \(shortcut) there", bundle: .module),
                     detail: String(localized: "What you copied is the first card. Return pastes it into that app.", bundle: .module))
            }
        }
    }

    /// A usage line's tile and type, numbered; done, the number gives way to a checkmark and the tile
    /// steps up the ladder. Neutral like the usage lines: the window's one ember is its primary button.
    private func step(_ number: Int, done: Bool, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: Layout.iconGap) {
            ZStack {
                if done {
                    DrawnCheckmark()
                        .foregroundStyle(Theme.Text.t1)
                } else {
                    Text(verbatim: "\(number)")
                        .foregroundStyle(Theme.Text.t2)
                        .transition(.opacity)
                }
            }
            .font(.system(size: Theme.FontSize.body, weight: .semibold))
            .frame(width: Layout.tile, height: Layout.tile)
            .background(done ? Theme.Line.l2 : Theme.Line.l1, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .animation(Theme.Motion.ease, value: done)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: Theme.FontSize.body, weight: .semibold)).foregroundStyle(Theme.Text.t1)
                Text(detail).font(.system(size: Theme.FontSize.callout)).foregroundStyle(Theme.Text.t2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? Text("Done", bundle: .module) : Text(verbatim: ""))
    }

    // MARK: Permissions

    private var permissions: some View {
        VStack(spacing: 0) {
            permissionRow(
                icon: "lock.shield.fill",
                title: PermissionGuide.accessibilityName,
                detail: String(localized: "Lets Trove paste into the app you were in.", bundle: .module),
                granted: status.accessibilityGranted,
                action: String(localized: "Allow", bundle: .module),
                isPrimary: true,
                perform: onGrantAccessibility
            )
            if ClipboardAccessPermission.isAvailable {
                // Starts where the text does and stops at the card's padding, like the rows' content.
                Rectangle().fill(Theme.Line.l2).frame(height: 1)
                    .padding(.leading, Layout.cardPadding + Layout.permissionIcon + Layout.iconGap)
                    .padding(.trailing, Layout.cardPadding)
                permissionRow(
                    icon: "doc.on.clipboard.fill",
                    title: String(localized: "Paste from Other Apps", bundle: .module),
                    detail: String(localized: "Allow Trove here, or macOS asks before each copy is recorded.", bundle: .module),
                    granted: status.clipboardAllowed,
                    action: String(localized: "Open Settings", bundle: .module),
                    isPrimary: false,
                    perform: onOpenClipboardSettings
                )
            }
        }
        .background(Theme.Surface.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Line.l2, lineWidth: 1)
        }
    }

    private static let allowedFont = NSFont.systemFont(ofSize: Theme.FontSize.callout, weight: .medium)

    private func permissionRow(
        icon: String,
        title: String,
        detail: String,
        granted: Bool,
        action: String,
        isPrimary: Bool,
        perform: @escaping () -> Void
    ) -> some View {
        HStack(spacing: Layout.iconGap) {
            Image(systemName: icon)
                .font(.system(size: Theme.FontSize.body, weight: .semibold))
                .foregroundStyle(granted ? Theme.Text.t3 : Theme.Semantic.warn)
                .frame(width: Layout.permissionIcon)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: Theme.FontSize.body, weight: .medium)).foregroundStyle(Theme.Text.t1)
                Text(detail).font(.system(size: Theme.FontSize.callout)).foregroundStyle(Theme.Text.t2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Layout.iconGap)
            if granted {
                let allowed = String(localized: "Allowed", bundle: .module)
                // The words are centered on what they read as; the checkmark stays.
                Label {
                    Text(verbatim: allowed).inkCentered(allowed, font: Self.allowedFont)
                } icon: {
                    DrawnCheckmark()
                }
                .font(Font(Self.allowedFont))
                .foregroundStyle(Theme.Text.t2)
            } else {
                Button(action: perform) {
                    Text(verbatim: action).inkCentered(action, font: ControlButtonStyle.font)
                }
                    .buttonStyle(.control(isPrimary: isPrimary))
                    .keyboardShortcut(isPrimary ? .defaultAction : nil)
            }
        }
        .padding(Layout.cardPadding)
        .animation(Theme.Motion.ease, value: granted)
    }
}

/// A checkmark that draws itself in as it appears: SF Symbols' Draw On from macOS 26, a fade before that
/// and under reduced motion. Its place is held from the start, so nothing around it moves.
private struct DrawnCheckmark: View {
    @State private var drawn = false

    var body: some View {
        ZStack {
            Image(systemName: "checkmark").hidden()
            if drawn {
                mark
            }
        }
        .onAppear {
            // On the next turn, or the insertion lands with the view and nothing plays.
            DispatchQueue.main.async {
                withAnimation(Theme.Motion.ease(Theme.Motion.Duration.slow)) { drawn = true }
            }
        }
    }

    @ViewBuilder private var mark: some View {
        if #available(macOS 26, *), !Theme.Motion.reduce {
            Image(systemName: "checkmark").transition(.symbolEffect(.drawOn))
        } else {
            Image(systemName: "checkmark").transition(.opacity)
        }
    }
}
