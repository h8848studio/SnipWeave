#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
/usr/bin/python3 -I Scripts/build_load.py
mkdir -p build/cache
run=$(mktemp -d "$PWD/build/wire.XXXXXXXX")
trap 'rm -f "$run/wire"; rmdir "$run"' EXIT
swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "$PWD/build/cache" \
  Sources/ai/{AIClient,AIConfiguration,AIKeySession}.swift Sources/keychain/{LoginItems,VaultWire}.swift \
  Tests/Wire/WireQA.swift -o "$run/wire"
suite="$PWD/Tests/Wire/wire.py"
(cd "$run"; python3 -I "$suite")
