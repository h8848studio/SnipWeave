<p align="center"><img src="Resources/SnipWeave.png" width="108" alt="SnipWeave"></p>

# SnipWeave

**H8848 Studio** · Small tools. High standards.

**Capture and annotate without leaving the screen.** SnipWeave is a native macOS menu bar app for area captures, scrolling screenshots and quick edits. It runs locally, with no account or third-party packages.

English · [简体中文](README.zh-CN.md) · [Changes](CHANGELOG.md) · [Contributing](CONTRIBUTING.md)

![SnipWeave editor annotating a sample chart with a rectangle, arrow and numbered marker](docs/images/editor.png)

## Try it

**0.9.0 preview · Apple silicon only (M1 or later, ARM64) · macOS 14+**. Build from source on a Mac with Xcode and the Swift toolchain. From the repository root:

```sh
bash build.sh
open build/release/SnipWeave.app
```

[Download the ARM64 DMG and SHA-256 checksum](https://github.com/h8848studio/SnipWeave/releases/tag/v0.9.0) · This preview is not notarized by Apple.

Quit older copies first. Look for the framed **S** in the menu bar. Grant SnipWeave screen recording permission in **System Settings → Privacy & Security** and reopen it if prompted. Manual scrolling does not require Accessibility access.

| Action | Default |
| --- | --- |
| Capture an area or visible window | ⇧⌘A, then drag or click |
| Move the selection | Arrow keys, or Shift + arrows for 10 pixels |
| Capture scrolling content | ⇧⌘S, then drag |
| Select or adjust an annotation | V |
| Read text / QR code | O / Q |
| Pick a color / draw a magnifier | P / M |
| Copy / save / cancel | Double-click or Return / ⌘S / Esc |

**Scrolling:** Select just the moving content, excluding fixed bars. Wait for the preview, then scroll down slowly. Scroll back up to trim. Choose **Finish & Edit** to annotate the full image. Repetitive rows, animation, blank areas and fast jumps can cause mismatches. If the height stops growing, scroll back slightly. Check the result before sharing. The limit is 32,000 pixels high or 45 megapixels.

**Already have an image?** Choose **Edit Clipboard Image…**. Pin the result above other windows, add a background, or copy the edited image. In **Settings** you can change capture shortcuts, reorder tools, customize backgrounds and choose English, Simplified Chinese or the system default.

## Saving files

**Settings → Export** sets the initial folder, filename template and default format for screenshots and pins. For example, `SnipWeave-{date}-{time}-{width}x{height}` uses the local date and time and final pixel dimensions. SnipWeave adds the extension. Confirm the name and destination in the save dialog. Copying always uses PNG.

- **PNG** (default) preserves transparency.
- **JPEG** has adjustable quality and flattens transparent regions onto white.
- **Lossless WebP** preserves transparency, with a maximum of 16,384 pixels per side. Oversized captures offer PNG instead. This simple encoder favors flat UI areas; photos or gradients may be larger than PNG.

## Privacy and limitations

- No background update polling. The default build has no repository configured and does not check online. In a configured build, **Check for Updates…** requests the latest stable release from GitHub only when you click it. No image data is included. Downloads and installation are manual.
- Screen capture, OCR, QR decoding and stitching run on the Mac. SnipWeave does not send screenshots to a server or automatically open decoded links.
- Clipboard editing reads an image only on request. Copying replaces the current clipboard. Optional history starts off and lives in memory until disabled or the app quits.
- Window selection captures the **visible rectangle**, not covered content. Pixelation is not secure redaction. Remove sensitive material before sharing.

## Development

```sh
bash Scripts/test.sh --core   # synthetic stitching tests
bash Scripts/test.sh          # also exercises UI and Vision in a graphical session
bash Scripts/package.sh       # builds a DMG and SHA-256 file in dist/
```

Tests and releases target arm64 only. Intel Macs are not supported. Physical multi-monitor testing is still pending.

The default build uses an ad hoc signature, not Developer ID or Apple notarization. A rebuild may require renewed screen recording permission. Set `SNIPWEAVE_SIGN_IDENTITY` to an existing local code signing identity to use it instead. The packaging script does not notarize, upload or publish anything. Do not replace an existing installation without backing it up.

[MIT license](LICENSE)

---

<p align="center"><img src="docs/brand/H8848-Studio.png" width="228" alt="H8848 Studio"></p>
