# Contributing

Use a Mac with macOS 14 or later and the Xcode toolchain. No third-party package manager is required.

1. Build with `bash build.sh`. Quit other copies before opening the app.
2. Run `bash Scripts/test.sh` in a logged-in graphical session. The tests use generated images and an isolated pasteboard. They do not take screenshots of your desktop.
3. For UI changes, check both English and Simplified Chinese, and describe manual tests in your pull request. Use only synthetic or sanitized examples. Do not include personal data, credentials, signing files, screenshots of private apps or generated builds.
4. For capture changes, check Retina scaling, multiple displays, cancellation and export. Test scrolling down, back up, then down again with a stationary header. A failed match should leave the accepted image intact.

The workflow builds the test executable and runs core stitching, export and layout checks, then builds and verifies a DMG. It does not post artifacts or create releases. GUI and OCR checks are local.

## Source map

- Sources/main.swift: app lifecycle, menus, capture and scroll control.
- Sources/Canvas.swift, Edit.swift, Toolbar.swift and CaptureTools.swift: selection, editing and export.
- Sources/Join.swift, Preview.swift and LongEditor.swift: matching, preview and full-image editing.
- Sources/Language.swift: UI translations. Keep stored tool identifiers stable.
- Resources/Info.plist: version and bundle metadata. Scripts/Icon.swift generates the app icon.

To reproduce the example, pass `SNIPWEAVE_EDITOR_EXAMPLE="$PWD/docs/images/editor.png"` to `bash Scripts/test.sh`. Review the generated image before committing.

Keep changes focused. Bug reports should include macOS and SnipWeave versions, reproduction steps, expected behavior and actual behavior. Never post secrets or unredacted captures.

## Preview builds

The release script builds both arm64 and x86_64. Test builds use the host architecture. Confirm both slices with `lipo -archs build/release/SnipWeave.app/Contents/MacOS/SnipWeave`. Verify actual capture on separate hardware before claiming compatibility.

The default build has no update endpoint. Only once the release repository is confirmed, pass `SNIPWEAVE_REPOSITORY=OWNER/REPO` to the build or package script. Do not include a URL, token or credentials. The app performs a user-initiated, unauthenticated [latest stable release query](https://docs.github.com/en/rest/releases/releases#get-the-latest-release) and accepts numeric tags such as v1.2.3. It never installs updates.

Sources/WebP.swift implements a small [lossless WebP encoder](https://www.rfc-editor.org/rfc/rfc9649.html#section-3) with fixed prefix codes and repeated-pixel runs. Exercise boundary sizes, cross-tile ordering and alpha in Tests/ExportTest.swift.
