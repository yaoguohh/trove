#!/usr/bin/env bash
# Fail when the localizations drift from the code:
#   - every .lproj defines exactly the same keys;
#   - every key is used in Sources (no stale strings);
#   - every user-facing literal in Sources has a key;
#   - every literal is looked up in Trove's string bundle (`bundle: .module`). A lookup without it
#     reads the app's main bundle, which has no strings, and silently shows the English key.
# Copy is read only two ways: `Text("…", bundle: .module)` and `String(localized: "…", bundle: .module)`.
# Initializers that take a key but no bundle (Label, Button, Toggle, Menu, .help, …) get a
# `String(localized:bundle:)` instead.
# Interpolated keys are compared with their placeholders normalized: "Pinboard \(n)" ≙ "Pinboard %lld".
# Literals that must not be translated use `Text(verbatim:)`, which this check ignores.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SOURCES="$ROOT_DIR/Sources/Trove"
TMP="$(mktemp -d)"
trap 'rm -f "$TMP"/*; rmdir "$TMP"' EXIT

strings_keys() {
  grep -oE '^"[^"]+"' "$1" | sed -E 's/^"//; s/"$//; s/%(lld|ld|d|@)/%/g' | sort -u
}

# A string literal, escapes and interpolations included.
LITERAL='"([^"\\]|\\.)+"'

# Every lookup of a literal key, with what follows the literal.
grep -rhoE "(\\bText\\(|String\\(localized:) *$LITERAL(, *bundle: *\\.module)?" "$SOURCES" --include='*.swift' \
  > "$TMP/lookups" || true
sed -E 's/^[^"]*"//; s/"(, *bundle: *\.module)?$//; s/\\\([^)]*\)/%/g; s/%(lld|ld|d|@)/%/g' "$TMP/lookups" \
  | sort -u > "$TMP/code"

status=0

# Lookups that read the main bundle: no `bundle: .module`, or a key passed straight to an initializer
# that has no bundle parameter.
{
  grep -rnoE "(\\bText\\(|String\\(localized:) *$LITERAL(, *bundle: *\\.module)?" "$SOURCES" --include='*.swift' \
    | grep -vE ', *bundle: *\.module$' || true
  grep -rnE "(\\b(Label|Button|Toggle|Menu|Picker|TextField|SecureField|Section)|\\.(help|navigationTitle|accessibilityLabel|accessibilityHint))\\( *$LITERAL" \
    "$SOURCES" --include='*.swift' || true
} | sed "s|^$ROOT_DIR/||" > "$TMP/unbundled"
if [[ -s "$TMP/unbundled" ]]; then
  echo "error: copy not read from Trove's string bundle (use Text(\"…\", bundle: .module) or String(localized: \"…\", bundle: .module)):" >&2
  sed 's/^/  /' "$TMP/unbundled" >&2
  status=1
fi

reference=""
for lproj in "$SOURCES"/Localization/*.lproj; do
  name="$(basename "$lproj")"
  strings_keys "$lproj/Localizable.strings" > "$TMP/$name"
  if [[ -z "$reference" ]]; then
    reference="$name"
  elif ! diff -q "$TMP/$reference" "$TMP/$name" >/dev/null; then
    echo "error: $name and $reference define different keys:" >&2
    diff "$TMP/$reference" "$TMP/$name" >&2 || true
    status=1
  fi
done

unused="$(comm -23 "$TMP/$reference" "$TMP/code")"
missing="$(comm -13 "$TMP/$reference" "$TMP/code")"
if [[ -n "$unused" ]]; then
  echo "error: keys no code uses:" >&2
  echo "$unused" | sed 's/^/  /' >&2
  status=1
fi
if [[ -n "$missing" ]]; then
  echo "error: literals without a localization key:" >&2
  echo "$missing" | sed 's/^/  /' >&2
  status=1
fi
if [[ $status -eq 0 ]]; then
  echo "Localizations match the code ($(wc -l < "$TMP/code" | tr -d ' ') keys)."
fi
exit $status
