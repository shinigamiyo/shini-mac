#!/bin/bash
# Run in a clean checkout after the Notebook build. Never writes to Applications.
set -euo pipefail
app=${1:?pass the built Shini.app}
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
codesign --verify --deep --strict "$app"
python3 Tests/Release/check.py "$app"
mkdir -p out/release.noindex
dest="$PWD/out/release.noindex"
file="Shini-$version-arm64.dmg"
stage=$(mktemp -d "$dest/stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto --noextattr --norsrc --noacl "$app" "$stage/Shini.app"
ln -s /Applications "$stage/Applications"
codesign --verify --deep --strict "$stage/Shini.app"
hdiutil create -quiet -volname "Shini $version" -srcfolder "$stage" -fs HFS+ -format UDZO "$dest/$file"
cd "$dest"
hdiutil verify -quiet "$file"
shasum -a 256 "$file" > "$file.sha256"
shasum -a 256 -c "$file.sha256"
