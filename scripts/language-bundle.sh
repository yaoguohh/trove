# Sourced by the scripts that render Trove in each of its languages (audit-layout.sh,
# component-sheet.sh).
#
# language_bundle <built Trove_Trove.bundle> <language> <directory>
#   Copies Trove's string bundle into <directory> with that language only, also as its development
#   language, so it resolves to it whatever the system's languages are. (Swift Testing's runner otherwise
#   holds every bundle to English.) Run the tests with PACKAGE_RESOURCE_BUNDLE_PATH=<directory>: the debug
#   build's `Bundle.module` looks there first. Name the language in TROVE_RENDER_LANGUAGE, which the
#   tests check (`RenderSetup`).
language_bundle() {
  local bundle="$1" language="$2" directory="$3"
  mkdir -p "$directory"
  cp -R "$bundle" "$directory/"
  find "$directory/Trove_Trove.bundle/Contents/Resources" -name '*.lproj' ! -name "$language.lproj" \
    -prune -exec rm -r {} +
  /usr/libexec/PlistBuddy -c "Set :CFBundleDevelopmentRegion $language" \
    "$directory/Trove_Trove.bundle/Contents/Info.plist"
}
