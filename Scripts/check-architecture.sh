#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Inspect both real build inputs rather than a second glob.
set --
source Scripts/sources.sh
release=${#sources[@]}
for path in "${sources[@]}"; do
  case "$path" in
    Sources/main.swift|Sources/*/*.swift) ;;
    *) echo "Unexpected production source: $path" >&2; exit 1 ;;
  esac
done
source Scripts/sources.sh --tests
for path in "${sources[@]}"; do
  case "$path" in
    Tests/Wire/*|Tests/Keychain/*|KeychainService/*)
      echo "Standalone target leaked into app: $path" >&2; exit 1 ;;
  esac
done
printf '%s\n' "${sources[@]}" | awk -F/ 'seen[tolower($NF)]++ {print "Duplicate Swift basename: " $NF; bad=1} END {exit bad}'
for path in Sources/{capture/CaptureSession,scroll-capture/ScrollSession,editor/EditorDocument,editor/AnnotationRenderer,ai/AIRequestSession}.swift; do
  test -s "$path"
  if grep -En '(^|[^a-zA-Z0-9_])((app|NSApp)\.|(NSView|NSWindow|Canvas)([^a-zA-Z0-9_]|$))' "$path"; then
    echo "Controller dependency in $path" >&2; exit 1
  fi
done
echo "PASS source layout: $release production, $(( ${#sources[@]} - release )) test sources"
