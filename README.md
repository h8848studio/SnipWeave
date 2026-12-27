<p align="center"><img src="Resources/SnipWeave.png" width="92" alt=""></p>
<h1 align="center">SnipWeave</h1>
<p align="center"><strong>Scrolled too far? Scroll back to trim.</strong><br>A native Mac screenshot tool with inline annotation, double-click copy and on-device OCR.</p>

<p align="center"><a href="https://github.com/h8848studio/SnipWeave/releases/tag/v0.9.7"><strong>Download v0.9.7 preview &amp; checksum</strong></a> · <a href="README.zh-CN.md">简体中文</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="LICENSE">MIT</a></p>

![Scroll down to extend a 420 px capture to 1,380 px, then back up to trim it to 1,060 px](docs/demos/scroll.gif)

**⇧⌘S** selects a scrolling region. Scroll down slowly to stitch. The green outline tracks your position; it turns orange when you scroll back up to trim. Choose **Finish & Edit** to annotate the entire image.

| Annotate in place · ⇧⌘A | Magnify a detail · M |
| --- | --- |
| ![Draw a box, arrow and numbered marker inside the capture](docs/demos/annotate.gif) | ![Drag a 2× magnifier over a chart label](docs/demos/magnify.gif) |
| Mark up the selection and double-click a blank spot to copy. | Highlight a number without cropping away the chart. |

<sub>Animations use synthetic data rendered with the app’s own views, not a desktop recording.</sub>

## Try it

**New in v0.9.7 (Build 35):** Undo the last trim while capturing a scrolling page. SnipWeave now handles sparse pages and larger scrolls better, keeps the selection border out of the image, and leaves Esc to the other app when you switch away. Both editors now offer Frosted Glass alongside Pixelate.

**Long-image OCR** now checks overlapping sections for missed lines. Select an area and press **O**. Copy the first result immediately, or wait while SnipWeave checks for skipped lines. If the result changes, choose **Show original** to compare it with the first OCR pass. Check numbers and URLs against the screenshot before using them.

**Apple silicon only (M1 or later, ARM64) · macOS 14+.** Apple has not notarized this preview, so macOS may block it.

Install via the [Homebrew tap](https://github.com/h8848studio/homebrew-tap). If you installed manually, quit the app and move the old copy out of Applications first.

```sh
brew install --cask h8848studio/tap/snipweave
```

Already installed via Homebrew? Run `brew update && brew upgrade --cask snipweave`.

**If macOS blocks launch:** Homebrew can finish installing even if macOS cannot verify the app. This is separate from screen recording access. Check the source and SHA-256 before deciding whether to open it. Do not disable Gatekeeper.

### Upgrading to v0.9.7

v0.9.7 keeps the bundle ID and fixed self-signed certificate used in v0.9.6. If you’re upgrading from the ad hoc signed v0.9.5 DMG, macOS may ask for screen recording access again. This preview is not signed with an Apple Developer ID or notarized.

1. Save any temporary captures you need, then quit SnipWeave from the menu bar.
2. **DMG:** replace SnipWeave in Applications and eject the disk image. **Homebrew:** run the upgrade command above instead. Don't use both methods or delete your preferences.
3. Open SnipWeave from Applications and try **⇧⌘A** (or your custom shortcut). If asked, enable SnipWeave under **System Settings → Privacy & Security → Screen & System Audio Recording**, then quit and reopen the app.
4. If the switch is on but capture still fails, quit all copies of SnipWeave. In the same recording settings, select **SnipWeave only**, click **−** to remove its permission entry, then click **+** and choose **Applications → SnipWeave.app**. Enable it, reopen the app and test again. Simply toggling the switch may not work. Restart your Mac only if the problem persists.

Alternatively, install Xcode and build from the repository root:

```sh
bash build.sh
open build/release/SnipWeave.app
```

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

**Multiple displays:** Press ⇧⌘A or ⇧⌘S on one display, then move to another before dragging. The first mouse press locks the capture to that display and dismisses the other overlays. A selection cannot span displays. Press Esc before selecting to cancel everywhere.

**Scrolling:** Select just the moving content, excluding fixed bars. Wait for the preview, then scroll down slowly. Scroll back up to trim. Choose **Finish & Edit** to annotate the full image. Repetitive rows, animation, blank areas and fast jumps can cause mismatches. If the height stops growing, scroll back slightly. Check the result before sharing. The limit is 32,000 pixels high or 45 megapixels.

**Esc and Undo Trim:** Press **Esc** to discard the capture while scrolling inside the selection. After switching apps, scroll in the selection again or click the capture bar’s status text to resume using Esc. Scroll up too far? Click **Undo Trim** before scrolling down again, or click the status text on the left of the capture bar and press **⌘Z**. This restores the entire last trim and stops sampling. Click **Finish & Edit** to keep it. In the editor, **⌘Z** still undoes annotations.

**Masks:** Click **Pixelate** to choose **Pixelate** or **Frosted Glass** for the next area. Neither effect securely redacts sensitive information.

**Already have an image?** Choose **Edit Clipboard Image…**. Pin the result above other windows, add a background, or copy the edited image. In **Settings** you can change capture shortcuts, reorder tools, customize backgrounds and choose English, Simplified Chinese or the system default.

## Saving files

**Settings → Export** sets the initial folder, filename template and default format for screenshots and pins. For example, `SnipWeave-{date}-{time}-{width}x{height}` uses the local date and time and final pixel dimensions. SnipWeave adds the extension. Confirm the name and destination in the save dialog. Copying always uses PNG.

- **PNG** (default) preserves transparency.
- **JPEG** has adjustable quality and flattens transparent regions onto white.
- **Lossless WebP** preserves transparency, with a maximum of 16,384 pixels per side. Oversized captures offer PNG instead. This simple encoder favors flat UI areas; photos or gradients may be larger than PNG.

## Privacy and limitations

**Why does a screenshot tool need Screen Recording?** macOS requires this permission to read the visible screen, even for one screenshot. On a capture request, SnipWeave takes a still image of each available display so you can select a region. During scrolling capture it samples the selected area to stitch the image. It does not record audio or upload your screenshots. If you copy or save an image, your clipboard or folder sync settings still apply.

- No background update polling. The default build has no repository configured and does not check online. In a configured build, **Check for Updates…** requests the latest stable release from GitHub only when you click it. No image data is included. Downloads and installation are manual.
- Screen capture, OCR, QR decoding and stitching run on the Mac. SnipWeave does not send screenshots to a server or automatically open decoded links.
- Clipboard editing reads an image only on request. Copying replaces the current clipboard. Optional history starts off and lives in memory until disabled or the app quits.
- Window selection captures the **visible rectangle**, not covered content. Neither pixelation nor frosted glass is secure redaction. Remove sensitive material before sharing.

## Development

```sh
bash Scripts/test.sh --core   # synthetic stitching tests
bash Scripts/test.sh          # also exercises UI and Vision in a graphical session
bash Scripts/package.sh --preview       # builds a DMG and SHA-256 file in dist/
```

Tests and releases target arm64 only. Intel Macs are not supported.

Release packaging (without `--preview`) requires the pinned certificate fingerprint in `SNIPWEAVE_SIGN_IDENTITY`. Preview packages use a separate `-preview.dmg` filename. The default preview build uses an ad hoc signature, not Developer ID or Apple notarization. A rebuild may require renewed screen recording permission. Set `SNIPWEAVE_SIGN_IDENTITY` to an existing local code signing identity to use it instead. The packaging script does not notarize, upload or publish anything. Do not replace an existing installation without backing it up.

[Contributing](CONTRIBUTING.md) · [MIT license](LICENSE)

## Community

[LINUX DO](https://linux.do/) · Sincerity, kindness, unity, and professionalism.

---

<p align="center"><img src="docs/brand/H8848-Studio.png" width="228" alt="H8848 Studio"></p>
