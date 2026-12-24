#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in
  "") app=build/release/SnapBar.app; flags=(-O);;
  --tests) app=build/tests/SnapBar.app; flags=(-O -D SNAPBAR_TESTS Tests/*.swift);;
  *) echo "Usage: bash build.sh [--tests]" >&2; exit 2;;
esac
mkdir -p build/cache
# Always assemble a fresh bundle; never copy test code or an old signature.
work=$(mktemp -d "$PWD/build/assemble.XXXXXXXX")
bundle="$work/SnapBar.app"
mkdir -p "$bundle/Contents/"{MacOS,Resources} "$work/SnapBar.iconset"
cache="$PWD/build/cache"
swift -module-cache-path "$cache" Scripts/Icon.swift "$work/SnapBar.iconset"
iconutil -c icns "$work/SnapBar.iconset" -o "$bundle/Contents/Resources/SnapBarBlue.icns"
cp Resources/Info.plist "$bundle/Contents/"
plutil -lint "$bundle/Contents/Info.plist"
swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "$cache" \
  "${flags[@]}" Sources/*.swift -o "$bundle/Contents/MacOS/SnapBar"
if [[ "$app" == build/tests/* ]]; then
  plutil -replace CFBundleIdentifier -string org.snapbar.SnapBar.Tests "$bundle/Contents/Info.plist"
fi
identity=${SNAPBAR_SIGN_IDENTITY:--}
codesign --force --sign "$identity" --timestamp=none "$bundle"
codesign --verify --strict "$bundle"
mkdir -p "$(dirname "$app")"
if [[ -e "$app" ]]; then mv "$app" "$work/previous.app"; fi
mv "$bundle" "$app"
# The temporary directory contains only products of this build and the prior output.
rm -rf "$work"
echo "Built $app"
