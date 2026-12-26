#!/bin/bash
# Build the full local runtime in a separate bundle. No installation or release.
set -euo pipefail
name="Shini Light"
identifier="com.shinigamiyo.shini.light"
output="out/build.noindex/light"
app="$output/$name.app"
icon=Packaging/Light.icns
font_license=ChatUI/studio/fonts/LICENSE

test -s "$icon" || { echo "Missing $icon" >&2; exit 1; }
test -s "$font_license" || { echo "Missing $font_license" >&2; exit 1; }
mkdir -p "$output"
if [[ -e "$app" || -L "$app" ]]; then
    [[ ! -L "$app" && "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == "$identifier" ]] ||
        { echo "Refusing to replace an unknown app at $app" >&2; exit 1; }
fi

stage=$(mktemp -d "$output/.build.XXXXXXXX")
cleanup() {
    if [[ -d "$stage/previous.app" && ! -e "$app" ]]; then
        mv "$stage/previous.app" "$app" || return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
plist="$stage/Info.plist"
cp Packaging/Info.plist "$plist"
plutil -replace CFBundleIdentifier -string "$identifier" "$plist"
plutil -replace CFBundleName -string "$name" "$plist"
plutil -insert CFBundleDisplayName -string "$name" "$plist"
plutil -replace CFBundleExecutable -string "$name" "$plist"

# Cache only the pinned runtimes. Light never stages a Shini.app with
# the production bundle ID, even during the intermediate Lite build.
bash Packaging/Speech/fetch.sh
make public-notebook SIGN_IDENTITY=- PROFILE_FLAGS="-D SHINI_LIGHT" \
    SHERPA_DIR=out/sherpa/lib SHERPA_LICENSES=out/sherpa/licenses \
    LITE=out/light LITE_INFO="$plist" LITE_ICON="$icon" LITE_EXEC="$name" INTER_LICENSE="$font_license" \
    LITE_APP="$stage/Lite.app" SPEECH_APP="$stage/$name.app"

candidate="$stage/$name.app"
cmp "$plist" "$candidate/Contents/Info.plist"
cmp "$icon" "$candidate/Contents/Resources/Shini.icns"
cmp "$font_license" "$candidate/Contents/Resources/Inter-LICENSE"
test -x "$candidate/Contents/MacOS/$name"
for helper in ShiniSpeech ShiniText; do test -x "$candidate/Contents/Helpers/$helper"; done
# public-notebook already checks all nested binaries. Only the app itself
# should have this identifier, not the speech or text helpers.
codesign --verify --strict -R="identifier \"$identifier\"" "$candidate"
# Keep the previous Light build usable throughout compilation.
if [[ -d "$app" ]]; then mv "$app" "$stage/previous.app"; fi
mv "$candidate" "$app"
echo "Built $app"
