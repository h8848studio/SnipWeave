#!/bin/bash
# Opt-in on a Mac with the release identity. Never use the production service name.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
f=9A2E43F9F221E5618ECF3CF1B48BE1C564DBBEDD
[[ "${SNIPWEAVE_SIGN_IDENTITY:-}" == "$f" ]] || { echo "Pinned signing identity required" >&2; exit 1; }
/usr/bin/python3 -I Scripts/build_load.py
mkdir -p local
run=$(mktemp -d "$PWD/local/keychain-qa.XXXXXXXX")
echo "Test directory: $run"
id=studio.h8848.snipweave.UpgradeQA-$(uuidgen)
echo "$id" > "$run/id"
sed "s/studio.h8848.snipweave/$id/g" Sources/keychain/VaultWire.swift >"$run/VaultWire.swift"
app="$run/Client.app"
d="$app/Contents/XPCServices/SnipWeaveKeychain.xpc/Contents"
bin="$app/Contents/MacOS/Client"
mkdir -p "$d/MacOS" "$app/Contents/MacOS"
sed "s/studio.h8848.snipweave/$id/g" KeychainService/Info.plist >"$d/Info.plist"
sed -e "s/studio.h8848.snipweave/$id/g" -e 's/SnipWeave/Client/g' Resources/Info.plist >"$app/Contents/Info.plist"
compile() {
  swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "$run/cache" \
    -D SNIPWEAVE_VAULT -Osize -whole-module-optimization "$run/VaultWire.swift" "$@"
}
sign() {
  codesign --force --sign "$f" --options runtime --timestamp=none "$1"
  codesign --verify --deep --strict "$1"
  codesign -dvvv "$1" 2>&1 | grep '^CDHash='
}
client() {
  compile Sources/ai/AIConfiguration.swift Sources/ai/AIKeySession.swift Tests/Keychain/Client.swift "$@" -o "$bin"
  sign "$app"
}
compile -D SNIPWEAVE_VAULT_SERVER -module-name SnipWeaveKeychain Sources/keychain/LoginItems.swift \
  KeychainService/Service.swift -o "$d/MacOS/SnipWeaveKeychain"
sign "${d%/Contents}"
client -module-name Before
"$bin" write
cleanup() {
  plutil -replace CFBundleIdentifier -string "$id" "$app/Contents/Info.plist"
  sign "$app"
  "$bin" clean
}
trap cleanup EXIT
"$bin" restart
plutil -replace CFBundleVersion -string 9999 "$app/Contents/Info.plist"
client -module-name After
"$bin" upgrade
plutil -replace CFBundleIdentifier -string "$id.Other" "$app/Contents/Info.plist"
sign "$app"
"$bin" deny
plutil -replace CFBundleIdentifier -string "$id" "$app/Contents/Info.plist"
sign "$app"
"$bin" expire
