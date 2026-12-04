#!/usr/bin/env bash
# Render Trove's surfaces and measure their alignment and the contrast on the glass (docs/DESIGN.md,
# "对齐" and "玻璃").
#
# Runs the opt-in LayoutAuditTests: the panel, status menu, welcome window, empty panel, peek bubble, app
# icon and menu-bar icon are rendered at 2x and measured by their visible pixels, and the text on the
# panel's glass is checked for contrast over a white, a gray and a black desktop. Runs once per language Trove ships
# (one per .lproj), each into its own subdirectory (en/, zh-Hans/, …) of the output directory: report.md
# plus the renders (plain, `-marked` with the measured boxes, and enlarged close-ups). Prints the rows
# that are off, and exits non-zero if there are any. The windows appear on screen for a moment, so
# the screen must be unlocked; switching apps or clicking meanwhile doesn't disturb the measurement.
# Everything is measured on 2x displays only, since a 1x display rounds text and shapes to whole points:
# the panel on each of them (each may get its own card size), the rest on the built-in one. The glass
# check photographs the real screen with `screencapture`, which needs Screen Recording permission for
# the terminal running this; a photograph that Mission Control or the like covers is retaken.
#
# Usage: scripts/audit-layout.sh [output-directory]   (defaults to .build/layout-audit)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT_DIR/.build/layout-audit}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

# The icon as scripts/package-app.sh makes it: measured on its own, and shown in the welcome window.
bash "$ROOT_DIR/scripts/generate-app-icon.sh" "$OUT/Trove.icns"

cd "$ROOT_DIR"
swift build --build-tests
BUNDLE="$(swift build --show-bin-path)/Trove_Trove.bundle"
STRINGS="$(mktemp -d)"
trap 'rm -r "$STRINGS"' EXIT

off=0
for lproj in "$BUNDLE"/Contents/Resources/*.lproj; do
  language="$(basename "$lproj" .lproj)"
  # Trove's string bundle with this language only, also as its development language, so it resolves
  # to it whatever the system's languages are. (Swift Testing's runner otherwise holds every bundle to
  # English.) The debug build's `Bundle.module` looks in PACKAGE_RESOURCE_BUNDLE_PATH first.
  mkdir "$STRINGS/$language"
  cp -R "$BUNDLE" "$STRINGS/$language/"
  find "$STRINGS/$language/Trove_Trove.bundle/Contents/Resources" -name '*.lproj' ! -name "$language.lproj" \
    -prune -exec rm -r {} +
  /usr/libexec/PlistBuddy -c "Set :CFBundleDevelopmentRegion $language" \
    "$STRINGS/$language/Trove_Trove.bundle/Contents/Info.plist"
  PACKAGE_RESOURCE_BUNDLE_PATH="$STRINGS/$language" TROVE_AUDIT_LANGUAGE="$language" \
    TROVE_LAYOUT_AUDIT="$OUT/$language" TROVE_AUDIT_ICON="$OUT/Trove.icns" \
    swift test --skip-build --filter LayoutAuditTests
  echo "Report ($language): $OUT/$language/report.md"
  if grep -E '\| (✗|⚠️) \|$' "$OUT/$language/report.md"; then
    echo "error: the rows above ($language) are off their line." >&2
    off=1
  fi
done
[[ $off -eq 0 ]] || exit 1
echo "Everything is on its line."
