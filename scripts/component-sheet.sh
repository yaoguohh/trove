#!/usr/bin/env bash
# Draw Trove's component sheet (docs/DESIGN.md "组件样张"): the tokens, read from Theme as the page is
# made, and the components in their states on the grounds they sit on, as an HTML page of 2x renders.
#
# Runs the opt-in ComponentSheetTests once per language Trove ships (one per .lproj), each into its own
# subdirectory (en/, zh-Hans/, …) of the output directory. Everything is drawn off-screen: no window
# shows and nothing on the screen is captured; the cards hold a made-up sample, never the user's
# history or clipboard.
#
# Usage: scripts/component-sheet.sh [output-directory]   (defaults to .build/component-sheet)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT_DIR/.build/component-sheet}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

# The icon as scripts/package-app.sh makes it, for the status menu's header and the welcome window.
bash "$ROOT_DIR/scripts/generate-app-icon.sh" "$OUT/Trove.icns"

cd "$ROOT_DIR"
swift build --build-tests
BUNDLE="$(swift build --show-bin-path)/Trove_Trove.bundle"
STRINGS="$(mktemp -d)"
trap 'rm -r "$STRINGS"' EXIT

source "$ROOT_DIR/scripts/language-bundle.sh"
languages=()
for lproj in "$BUNDLE"/Contents/Resources/*.lproj; do
  languages+=("$(basename "$lproj" .lproj)")
done
links=""
for language in "${languages[@]}"; do
  language_bundle "$BUNDLE" "$language" "$STRINGS/$language"
  # A fresh directory, so no picture from an earlier, longer sheet stays behind.
  rm -rf "${OUT:?}/${language:?}"
  PACKAGE_RESOURCE_BUNDLE_PATH="$STRINGS/$language" TROVE_RENDER_LANGUAGE="$language" \
    TROVE_RENDER_ICON="$OUT/Trove.icns" TROVE_COMPONENT_SHEET="$OUT/$language" \
    TROVE_SHEET_LANGUAGES="${languages[*]}" \
    swift test --skip-build --filter ComponentSheetTests
  links+="<li><a href=\"$language/index.html\">$language</a></li>"
done
cat > "$OUT/index.html" <<EOF
<!doctype html>
<meta charset="utf-8">
<title>Trove 组件样张</title>
<style>body { background: #0b0c0f; color: #c9ccd4; font: 14px -apple-system, "PingFang SC", sans-serif; padding: 32px; } a { color: #d4d8e4; }</style>
<h1>Trove 组件样张</h1>
<ul>$links</ul>
EOF
echo "Component sheet: $OUT/index.html"
