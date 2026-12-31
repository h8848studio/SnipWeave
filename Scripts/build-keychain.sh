#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest="$1/Contents/XPCServices/SnipWeaveKeychain.xpc"
mkdir -p "$(dirname "$dest")"
if [[ -n "${SNIPWEAVE_KEYCHAIN_BUNDLE:-}" ]]; then
  ditto "$SNIPWEAVE_KEYCHAIN_BUNDLE" "$dest"
else
  mkdir -p "$dest/Contents/MacOS"
  cp KeychainService/Info.plist "$dest/Contents/"
  swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "$2" \
    -Osize -whole-module-optimization -module-name SnipWeaveKeychain \
    -D SNIPWEAVE_VAULT -D SNIPWEAVE_VAULT_SERVER \
    Sources/keychain/VaultWire.swift Sources/keychain/LoginItems.swift KeychainService/Service.swift \
    -o "$dest/Contents/MacOS/SnipWeaveKeychain"
  codesign --force --sign "$3" --options runtime --timestamp=none "$dest"
fi
codesign --verify --strict -R="identifier \"studio.h8848.snipweave.Keychain\" and certificate leaf = H\"$3\"" "$dest"
hash=$(codesign -dvvv "$dest" 2>&1 | sed -n 's/^CDHash=//p')
echo "SnipWeaveKeychain CDHash=$hash"
[[ -n "$hash" && "$hash" == "$(cat KeychainService/CDHash)" ]] || {
  echo "Unexpected Keychain service. Reuse the pinned signed XPC via SNIPWEAVE_KEYCHAIN_BUNDLE." >&2
  exit 1
}
