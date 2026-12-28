#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in
  "") app=build/release/SnipWeave.app; flags=(-O);;
  --tests) app=build/tests/SnipWeave.app; flags=(-O -D SNIPWEAVE_TESTS Tests/*.swift);;
  *) echo "Usage: bash build.sh [--tests]" >&2; exit 2;;
esac
mkdir -p build/cache
# Always assemble a fresh bundle; never copy test code or an old signature.
work=$(mktemp -d "$PWD/build/assemble.XXXXXXXX")
bundle="$work/SnipWeave.app"
mkdir -p "$bundle/Contents/"{MacOS,Resources} "$work/SnipWeave.iconset"
cache="$PWD/build/cache"
swift -module-cache-path "$cache" Scripts/Icon.swift "$work/SnipWeave.iconset"
iconutil -c icns "$work/SnipWeave.iconset" -o "$bundle/Contents/Resources/SnipWeaveBlue.icns"
cp Resources/Info.plist "$bundle/Contents/"
for table in {en,zh-Hans}.lproj/{Localizable,ScreenRecording}.strings OCRRules.plist LegacyTools.plist; do
  plutil -lint "Resources/$table"
  mkdir -p "$bundle/Contents/Resources/$(dirname "$table")"
  cp "Resources/$table" "$bundle/Contents/Resources/$table"
done
plutil -lint "$bundle/Contents/Info.plist"
binary="$bundle/Contents/MacOS/SnipWeave"
identity=${SNIPWEAVE_SIGN_IDENTITY:--}
signFlags=(--timestamp=none)
if [[ "$app" == build/release/* && "$identity" == 9A2E43F9F221E5618ECF3CF1B48BE1C564DBBEDD ]]; then
  flags+=(-D SNIPWEAVE_VAULT)
  signFlags+=(--options runtime)
  bash Scripts/build-keychain.sh "$bundle" "$cache" "$identity"
fi
swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "$cache" \
  "${flags[@]}" Sources/*.swift -o "$binary"
if [[ "$(lipo -archs "$binary")" != arm64 ]]; then
  echo "Expected an arm64-only SnipWeave executable" >&2
  exit 1
fi
if [[ -n "${SNIPWEAVE_REPOSITORY:-}" && "$app" == build/release/* ]]; then
  [[ "$SNIPWEAVE_REPOSITORY" =~ ^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_][A-Za-z0-9._-]{0,99}$ ]] || exit 2
  plutil -insert SnipWeaveRepository -string "$SNIPWEAVE_REPOSITORY" "$bundle/Contents/Info.plist"
fi
if [[ "$app" == build/tests/* ]]; then
  plutil -replace CFBundleIdentifier -string studio.h8848.snipweave.Tests "$bundle/Contents/Info.plist"
fi
codesign --force --sign "$identity" "${signFlags[@]}" "$bundle"
codesign --verify --deep --strict "$bundle"
mkdir -p "$(dirname "$app")"
if [[ -e "$app" ]]; then mv "$app" "$work/previous.app"; fi
mv "$bundle" "$app"
# The temporary directory contains only products of this build and the prior output.
rm -rf "$work"
echo "Built $app"
