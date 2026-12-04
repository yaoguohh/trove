#!/usr/bin/env bash
# Make Trove.icns at the given path. The icon is drawn by scripts/generate-app-icon.swift from the mark's
# shapes in Sources/Trove/Design/TroveMark.swift, which the menu-bar icon draws from too; the two files are
# compiled together, since a script run by `swift` alone can't use another file.
#
# Usage: scripts/generate-app-icon.sh <output.icns>
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT="${1:?usage: generate-app-icon.sh <output.icns>}"
WORK="$(mktemp -d)"
trap 'rm -r "$WORK"' EXIT

swiftc -parse-as-library -o "$WORK/generate-app-icon" \
  "$ROOT_DIR/scripts/generate-app-icon.swift" "$ROOT_DIR/Sources/Trove/Design/TroveMark.swift"
"$WORK/generate-app-icon" "$OUTPUT"
