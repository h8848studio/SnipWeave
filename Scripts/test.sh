#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in ""|--core) ;; *) exit 2;; esac
bash build.sh --tests
app=build/tests/SnapBar.app/Contents/MacOS/SnapBar
"$app" --test
if [[ "${1:-}" != --core ]]; then
  for lang in en zh-Hans; do
    "$app" --settings-test -interfaceLanguage "$lang"
    "$app" --render-test -interfaceLanguage "$lang"
  done
  "$app" --local-test
fi
