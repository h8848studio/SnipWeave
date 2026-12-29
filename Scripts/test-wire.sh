#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/cache
run=$(mktemp -d "$PWD/build/wire.XXXXXXXX")
trap 'rm -f "$run/wire"; rmdir "$run"' EXIT
swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "$PWD/build/cache" \
  Sources/{AIClient,AIConfiguration,AIKeySession,LoginItems,VaultWire}.swift \
  Tests/Wire/WireQA.swift -o "$run/wire"
suite="$PWD/Tests/Wire/wire.py"
(cd "$run"; python3 -I "$suite")
