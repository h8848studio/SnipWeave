# Contributing

Use an Apple silicon Mac with macOS 14 or later and the Xcode toolchain. No third-party package manager is required.

1. Build with `bash build.sh`. Quit other copies before opening the app.
2. Run `bash Scripts/test.sh` in a logged-in graphical session. The tests use generated images and an isolated pasteboard. They do not take screenshots of your desktop.
3. For UI changes, check both English and Simplified Chinese, and describe manual tests in your pull request. Use only synthetic or sanitized examples. Do not include personal data, credentials, signing files, screenshots of private apps or generated builds.
4. For capture changes, check Retina scaling, multiple displays, cancellation and export. Test scrolling down, back up, then down again with a stationary header. A failed match should leave the accepted image intact.

The workflow builds the test executable and runs the core stitching suite, then builds and verifies a DMG. It does not post artifacts or create releases. GUI and OCR checks are local.

## Source map

- Sources/main.swift: app lifecycle, menus, capture and scroll control.
- Sources/Canvas.swift, Edit.swift, Toolbar.swift and CaptureTools.swift: selection, editing and export.
- Sources/Join.swift, Preview.swift and LongEditor.swift: matching, preview and full-image editing.
- Sources/Language.swift: UI translations. Keep stored tool identifiers stable.
- Resources/Info.plist: version and bundle metadata. Scripts/Icon.swift generates the app icon.

To reproduce the example, pass `SNAPBAR_EDITOR_EXAMPLE="$PWD/docs/images/editor.png"` to `bash Scripts/test.sh`. Review the generated image before committing.

Keep changes focused. Bug reports should include macOS and SnapBar versions, reproduction steps, expected behavior and actual behavior. Never post secrets or unredacted captures.
