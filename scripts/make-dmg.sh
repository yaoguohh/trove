#!/usr/bin/env bash
# Wrap a built Trove.app into the disk image people download: Trove, which installs itself when opened there
# (Sources/Trove/Install), the Applications folder beside it for dragging, and a link to the page of System
# Settings that lets Trove through when macOS blocks it.
#
# Needs Python 3.11 or later and, for the pinned tool that lays the window out, the network.
#
# Usage: scripts/make-dmg.sh [path-to-Trove.app] [output.dmg]
#        (defaults: .build/Trove.app → dist/Trove.dmg)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$ROOT_DIR/.build/Trove.app}"
OUT="${2:-$ROOT_DIR/dist/Trove.dmg}"

[ -d "$APP" ] || { echo "error: '$APP' not found — run scripts/package-app.sh first." >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

python3 -m venv "$WORK/venv"
"$WORK/venv/bin/pip" install --quiet --disable-pip-version-check --only-binary :all: --require-hashes \
  -r "$ROOT_DIR/scripts/dmg/requirements.txt"
swiftc -o "$WORK/background" "$ROOT_DIR/scripts/dmg/background.swift"
"$WORK/background" "$WORK"
LINK="$WORK/ .inetloc"  # a space: Finder writes the name under the icon, and the background says what it is for
swiftc -o "$WORK/settings-link" "$ROOT_DIR/scripts/dmg/settings-link.swift"
"$WORK/settings-link" "$LINK"

rm -f "$OUT"
"$WORK/venv/bin/dmgbuild" -s "$ROOT_DIR/scripts/dmg/settings.py" \
  -D app="$APP" -D link="$LINK" -D background="$WORK/background.png" "Trove" "$OUT" >/dev/null
echo "$OUT"
