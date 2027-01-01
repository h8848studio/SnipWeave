#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in ""|--core) ;; *) exit 2;; esac
for key in CFBundleDisplayName CFBundleName CFBundleExecutable; do
  if [[ "$(plutil -extract "$key" raw Resources/Info.plist)" != SnipWeave ]]; then
    echo "Expected $key to be SnipWeave" >&2
    exit 1
  fi
done
bash Scripts/check-architecture.sh
bash build.sh --tests
app=build/tests/SnipWeave.app/Contents/MacOS/SnipWeave
"$app" --test
bash Scripts/test-wire.sh
if [[ "${1:-}" != --core ]]; then
  for lang in en zh-Hans; do
    "$app" --settings-test -interfaceLanguage "$lang"
    "$app" --render-test -interfaceLanguage "$lang"
  done
  "$app" --local-test
fi
