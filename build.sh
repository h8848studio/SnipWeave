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
archs=(arm64 x86_64)
if [[ "$app" == build/tests/* ]]; then archs=("$(uname -m)"); fi
bins=()
for arch in "${archs[@]}"; do
  swiftc -swift-version 5 -target "$arch-apple-macos14.0" -module-cache-path "$cache" \
    "${flags[@]}" Sources/*.swift -o "$work/SnapBar-$arch"
  bins+=("$work/SnapBar-$arch")
done
lipo -create "${bins[@]}" -output "$bundle/Contents/MacOS/SnapBar"
lipo "$bundle/Contents/MacOS/SnapBar" -verify_arch "${archs[@]}"
if [[ -n "${SNAPBAR_REPOSITORY:-}" && "$app" == build/release/* ]]; then
  [[ "$SNAPBAR_REPOSITORY" =~ ^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_][A-Za-z0-9._-]{0,99}$ ]] || exit 2
  plutil -insert SnapBarRepository -string "$SNAPBAR_REPOSITORY" "$bundle/Contents/Info.plist"
fi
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
