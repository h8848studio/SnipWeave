#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Pin the public signing identity. Never silently ship an ad hoc build.
fingerprint=9A2E43F9F221E5618ECF3CF1B48BE1C564DBBEDD
suffix=""
case "${1:-}" in
  "")
    if [[ "${SNIPWEAVE_SIGN_IDENTITY:-}" != "$fingerprint" ]]; then
      echo "Release requires the pinned SNIPWEAVE_SIGN_IDENTITY. For local testing use --preview." >&2
      exit 1
    fi ;;
  --preview) suffix="-preview" ;;
  *) echo "Usage: bash Scripts/package.sh [--preview]" >&2; exit 2 ;;
esac
bash build.sh
app=build/release/SnipWeave.app
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
mkdir -p dist
stage=$(mktemp -d "$PWD/build/staging.noindex/dmg.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto --norsrc "$app" "$stage/SnipWeave.app"
codesign --verify --strict --deep --all-architectures "$stage/SnipWeave.app"
if [[ -z "$suffix" ]]; then
  test -d "$stage/SnipWeave.app/Contents/XPCServices/SnipWeaveKeychain.xpc"
fi
if [[ -z "$suffix" ]]; then
  codesign --verify --strict -R="identifier \"studio.h8848.snipweave\" and certificate leaf = H\"$fingerprint\"" "$stage/SnipWeave.app"
fi
ln -s /Applications "$stage/Applications"
file="SnipWeave-$version-arm64${suffix}.dmg"
hdiutil create -ov -format UDZO -fs HFS+ -volname "SnipWeave $version" -srcfolder "$stage" "dist/$file"
hdiutil verify "dist/$file"
cd dist
shasum -a 256 "$file" > "$file.sha256"
shasum -a 256 -c "$file.sha256"
