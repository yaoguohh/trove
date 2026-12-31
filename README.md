# Trove

**English** · [中文](README.zh-Hans.md)

[![Release](https://github.com/yaoguohh/trove/actions/workflows/release.yml/badge.svg)](https://github.com/yaoguohh/trove/actions/workflows/release.yml)
[![Latest release](https://img.shields.io/github/v/release/yaoguohh/trove)](https://github.com/yaoguohh/trove/releases/latest)
[![License: MIT](https://img.shields.io/github/license/yaoguohh/trove)](LICENSE)
![Platform: macOS 14+, Apple Silicon and Intel](https://img.shields.io/badge/platform-macOS%2014%2B%20%C2%B7%20Apple%20Silicon%20%2B%20Intel-blue)

**Trove** keeps a trove of everything you copy — a keyboard-first, local-first macOS clipboard
manager. A floating panel of visual clip cards you summon, filter, preview, and paste, built
natively in Swift / AppKit + SwiftUI.

## Features

- Menu bar app — no Dock icon by default
- Visual horizontal timeline of clipboard history (text, links, images, code, email)
- **Keyboard-first**: the search field is always focused, so you just type to filter; ←/→ navigate the cards and Return pastes — no clicking, no lost first keystroke
- **Search the text in images**: words in a copied screenshot or photo find it too, read on your Mac by the system's own text recognition
- Global hotkey (default `⇧⌘V`), re-recordable right from the menu-bar menu
- **Space** peeks the selected card (`⌘Y` while the search has text, where Space types); tap the peek (or right-click **Preview**) to open a full-size inspect window with Keep-on-Top
- **Rich inspect window**: natively selectable text (⌘C / right-click Copy), pretty-printed JSON; a single URL opens in your default browser
- **⌘Z restores a just-deleted clip** — multi-level undo
- Handles huge clips gracefully — display & search stay snappy, large content spills to sidecar files
- **Rename** any clip inline in its header (the name is searchable too)
- **Pin** a clip to keep it first; put it in a **pinboard** — each gets its own color — to group it. The two are independent, and either keeps the clip from being cleared
- Pinboards reorder with home-screen-style dragging; make one from the **⋯** menu or a card's **Move to Pinboard** menu and name it right in its chip
- Dock-style translucent glass panel in a single dark "anthracite" palette — one accent, three surface tiers, hairline edges
- Right-click the menu-bar icon for a compact menu — shortcut, link previews, Show in Dock, Open at Login, Record Screenshot Files, and Pause Recording, all inline (no separate Preferences window)
- **Screenshots saved as files** (`⇧⌘3`, `⇧⌘4`) can join the history too: off by default, turn on **Record Screenshot Files** in the menu-bar menu; the files stay where they are
- Link title + favicon previews with local metadata caching (off by default — turn on **Link Previews** in the menu-bar menu; fetching tells the link's site that you copied it)
- In-app auto-updates via [Sparkle](https://sparkle-project.org)
- A welcome window on first launch; granting Accessibility is a drag of Trove's icon into the list System Settings opens, guided by [PermissionFlow](https://github.com/jaywcjlove/PermissionFlow). Once it's granted, **Try It** walks you through a first round: copy something, then press the shortcut in that app
- After `⌘C` or right-click **Copy**, a short **Copied** notice shows where the panel was; when Return can only copy, it says **Copied. Press ⌘V to paste.**
- History keeps 500 clips by default (`defaults write io.github.yaoguohh.trove Trove.maxItems 1000` to change, 50–5000), not counting pinned clips and clips in a pinboard, which are never aged out

## Keyboard

Summon with `⇧⌘V`, then it's all keyboard:

| Key | Action |
|---|---|
| *type* | Filter the history (the search field is always focused) |
| `←` / `→` | Move the card selection. While searching, `←` on the first card moves the caret into the text; the arrows then move the caret, and from the end of the text `→` moves the selection again |
| `⌘←` / `⌘→` | Jump a screenful at a time |
| `Return` | Paste the selected clip; the toolbar's right end says where (“Paste to [icon] Notes ↩”, or “Copy Only ↩” without Accessibility) |
| `Space` | Quick-look peek bubble for the selected card, with an empty search; once the search has text, Space types |
| `⌘Y` | Peek the selected card, also while searching |
| `⌘C` | Copy the selected clip without pasting it (selected search text is copied as usual) |
| `⌘P` | Pin or unpin the selected clip |
| `⌘R` | Rename the selected clip |
| `⌘1`–`⌘9` | Paste the card with that number: hold `⌘` and the cards in view show theirs |
| `⌦` / `⌘⌫` | Delete the selected clip (or text, with the caret inside the search text) |
| `⌘Z` | Restore the clip you just deleted (with an empty search, or while the panel offers “Undo”) |
| `⌫` | In an empty search, clear the type |
| `Esc` | One step back at a time: dismiss the peek → clear the search → clear the type → leave the pinboard → close the panel |

Mouse: left-click the menu-bar icon to open or close the panel, right-click it for the menu, ⌥-click it to pause or resume recording (the icon dims while paused). Roll the mouse wheel down to move toward older clips, whatever the scroll direction setting; on a trackpad, swipe either way. Hover a card for the **✎ rename** button; right-click a card for **Copy / Preview / Rename / Pin / Move to Pinboard / Delete** (a card in a pinboard also has **Remove from Pinboard** there), and a pinboard for **Rename / Color / Delete Pinboard**. Drag a card out to drop its content into another app.

## Install

Download the latest `Trove.dmg` from the [Releases](https://github.com/yaoguohh/trove/releases)
page, open it, and double-click Trove inside: it offers to install itself in `Applications`. To update
an installed Trove by hand, do the same — the running one quits by itself and your history stays.

Dragging it into `Applications` works too, but Finder won't replace a Trove that is running: quit it
first (right-click the menu-bar icon → **Quit**).

### First launch (important)

Trove is currently **not notarized by Apple** (no paid Developer account yet), so on first launch
macOS Gatekeeper will block it. This is a **one-time** step:

1. Double-click Trove — macOS says "Trove" Not Opened (on macOS 14, that it "cannot be opened"). Close that message.
2. In the disk image's window, double-click the gear icon and choose **Open**: System Settings opens at
   **Privacy & Security → Security**. Click **“Open Anyway”** next to Trove and confirm with your password.

(Terminal alternative, before opening the disk image: `xattr -d com.apple.quarantine ~/Downloads/Trove.dmg`.)

After that one approval, **Gatekeeper won't block updates made from inside Trove** — Sparkle downloads
them over its own connection and they never get quarantined.

Trove asks for two permissions. On first launch a welcome window lists both with their status, and
the menu-bar menu shows a warning row while either is missing:

- **Accessibility** — named **Device Control and Data Access** from macOS 27 (System Settings →
  Privacy & Security) — lets Trove put the clip you choose into the app you were in, by sending it
  `⌘V`. Without it, choosing a clip only copies it to the clipboard. **Allow** in the welcome window
  (or **Turn On Auto-Paste** in the menu) opens that page with a small panel beside it: drag Trove's
  icon into the list.
- **Paste from Other Apps** (macOS 15.4 and later, System Settings → Privacy & Security): allow
  Trove there, or macOS asks every time Trove records a copy — and Trove records nothing when it is
  denied. The menu's **Allow Clipboard Access** row opens that page.

Turning on **Record Screenshot Files** makes macOS ask once more, for the folder screenshots are saved
to (the Desktop by default).

## Privacy

Everything stays on your Mac.

- **What is kept**: text and images you copy, with the name of the app you copied from; with **Record
  Screenshot Files** on, new screenshots too (no other file in that folder is opened). Anything
  marked as concealed or transient — password managers, text expanders — is skipped before it is
  read. The text in copied images is read on your Mac too, and kept so the search can find them.
- **Where**: `~/Library/Application Support/Trove/` — `history.json`, plus `images/` and `texts/`
  for images and very large text. It is not encrypted. Deleting a clip keeps its files until the
  undo history (25 deletes) moves past it; **Clear History** removes every clip that isn't pinned or
  in a pinboard, and its files, at once.
- **Network**: Trove goes online for two things only. *Update checks* (Sparkle) ask GitHub whether
  a newer version exists. *Link previews*, off by default, fetch a copied link's page title and
  icon — the query and fragment are stripped first, but the site learns the link was copied, and a
  one-time link whose token is in the path could be used up. Their cache lives in
  `~/Library/Caches/Trove/`.
- **Removing everything**: quit Trove, then delete `~/Library/Application Support/Trove/` and
  `~/Library/Caches/Trove/`.

## Updates

Trove checks for updates automatically in the background and via **menu bar → “Check for
Updates”**, using Sparkle with EdDSA-signed appcasts (independent of Apple notarization). When a
background check finds a new version, no window pops up: the menu-bar icon gets a dot, an **↑ Update**
button appears at the top of the menu-bar menu (right-click the icon), and clicking it shows the update.

Can't find the icon — a full menu bar can hide it? Open Trove again from `Applications`: the same menu appears.

## Build (from source)

```bash
swift build
swift test
```

See [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) for running a full build locally, and
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for how the code is organized (both in Chinese).

## Package a signed `.app`

```bash
bash scripts/package-app.sh        # → .build/Trove.app
```

Environment variables (all optional for local dev):

| Variable | Purpose |
|---|---|
| `TROVE_SU_PUBLIC_KEY` | Sparkle EdDSA **public** key → `SUPublicEDKey` in Info.plist (required for release builds) |
| `TROVE_SU_FEED_URL` | Appcast URL → `SUFeedURL` (defaults to the latest GitHub Release's `appcast.xml`) |
| `TROVE_CODESIGN_IDENTITY` | A real signing identity; without it the app is ad-hoc signed |
| `TROVE_MARKETING_VERSION` / `TROVE_BUILD_VERSION` | Version and build number; default to the latest tag + `-dev` and the commit count |

The app is a universal binary (Apple Silicon and Intel).

## Releasing

See [RELEASE.md](RELEASE.md) for the full maintainer runbook (one-time Sparkle key setup, per-release
build → appcast → GitHub Release steps, and the hard constraints to never break).

## License

[MIT](LICENSE) © 2026 yaoguohh
