#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash build.sh
app=build/release/SnipWeave.app
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
mkdir -p dist
stage=$(mktemp -d "$PWD/build/dmg.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto --norsrc "$app" "$stage/SnipWeave.app"
codesign --verify --strict --all-architectures "$stage/SnipWeave.app"
ln -s /Applications "$stage/Applications"
file="SnipWeave-$version-universal.dmg"
hdiutil create -ov -format UDZO -fs HFS+ -volname "SnipWeave $version" -srcfolder "$stage" "dist/$file"
hdiutil verify "dist/$file"
cd dist
shasum -a 256 "$file" > "$file.sha256"
shasum -a 256 -c "$file.sha256"
