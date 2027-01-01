<p align="center"><img src="Resources/SnipWeave.png" width="92" alt=""></p>
<h1 align="center">SnipWeave</h1>
<p align="center"><strong>Scrolled too far? Scroll back to trim.</strong><br>A native Mac screenshot tool with inline annotation, double-click copy and on-device OCR.</p>

<p align="center"><a href="https://github.com/h8848studio/SnipWeave/releases"><strong>Download &amp; checksum</strong></a> · <a href="README.zh-CN.md">简体中文</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="LICENSE">MIT</a></p>

![Scroll down to extend a 420 px capture to 1,380 px, then back up to trim it to 1,060 px](docs/demos/scroll.gif)

**⇧⌘S** selects a scrolling region. Scroll down slowly to stitch. The green outline tracks your position; it turns orange when you scroll back up to trim. Choose **Finish & Edit** to annotate the entire image.

| Annotate in place · ⇧⌘A | Magnify a detail · M |
| --- | --- |
| ![Draw a box, arrow and numbered marker inside the capture](docs/demos/annotate.gif) | ![Drag a 2× magnifier over a chart label](docs/demos/magnify.gif) |
| Mark up the selection and double-click a blank spot to copy. | Highlight a number without cropping away the chart. |

<sub>Animations use synthetic data rendered with the app’s own views, not a desktop recording.</sub>

## Try it

**v1.0.0 (Build 58)** prevents a pending save from adding a screenshot back after you clear or disable history. Choose the DMG with `build58` in its name. Scroll back to trim a long capture, undo a trim, or keep the last good image if a display disconnects. Local OCR works without an API key. [Download the Apple silicon release](https://github.com/h8848studio/SnipWeave/releases/tag/v1.0.0).

**Local OCR:** Select an area and press **O** to read text on your Mac. No key needed. For Chinese ↔ English translation, configure a vision model in **Settings → AI** and choose **Text Translation**. Only AI OCR and translation send the full selection to your provider.

**Long-image OCR** checks overlapping sections for missed lines. Select an area and press **O**. Copy the first result immediately, or wait while SnipWeave checks for skipped lines. If the result changes, choose **Show original text** to compare. **⌘C** copies selected text; with nothing selected it copies everything and closes the capture, just like Return. Check numbers and URLs against the screenshot before using them.

**Apple silicon only (M1 or later, ARM64) · macOS 14+.** Apple has not notarized this release, so macOS may block it.

Install via the [Homebrew tap](https://github.com/h8848studio/homebrew-tap). If you installed manually, quit the app and move the old copy out of Applications first.

```sh
brew install --cask h8848studio/tap/snipweave
```

Already installed via Homebrew? Run `brew update && brew upgrade --cask snipweave`.

**If macOS blocks launch:** Homebrew can finish installing even if macOS cannot verify the app. This is separate from screen recording access. Check the source and SHA-256 before deciding whether to open it. Do not disable Gatekeeper.

### Upgrading to v1.0.0

v1.0.0 keeps the bundle ID and fixed self-signed certificate used in v0.9.6–v0.9.9. You can keep using the existing tools without configuring AI. If you’re upgrading from the ad hoc signed v0.9.5 DMG, macOS may ask for screen recording access again. This release is not signed with an Apple Developer ID or notarized.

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

**Scrolling:** Select just the moving content, excluding fixed bars. Wait for the preview, then scroll down slowly. Scroll back up to trim. Choose **Finish & Edit** to annotate the full image. Repetitive rows, animation, blank areas and fast jumps can cause mismatches. If the height stops growing, scroll back slightly. Check the result before sharing. Scrolling captures are limited to 64,000 pixels in height and 90 megapixels in total, whichever comes first. Use PNG for very long captures.

**Esc and Undo Trim:** Press **Esc** to discard the capture while scrolling inside the selection. After switching apps, scroll in the selection again or click the capture bar’s status text to resume using Esc. Scroll up too far? Click **Undo Trim** before scrolling down again, or click the status text on the left of the capture bar and press **⌘Z**. This restores the entire last trim and stops sampling. Click **Finish & Edit** to keep it. In the editor, **⌘Z** still undoes annotations.

**Masks:** Click **Pixelate** to choose **Pixelate** or **Frosted Glass** for the next area. Neither effect securely redacts sensitive information.

**Already have an image?** Choose **Edit Clipboard Image…**. Pin the result above other windows, add a background, or copy the edited image. In **Settings** you can change capture shortcuts, reorder tools, customize backgrounds and choose English, Simplified Chinese or the system default.

## Saving files

**Settings → Export** sets the initial folder, filename template and default format for screenshots and pins. For example, `SnipWeave-{date}-{time}-{width}x{height}` uses the local date and time and final pixel dimensions. SnipWeave adds the extension. Confirm the name and destination in the save dialog. Copying always uses PNG.

- **PNG** (default) preserves transparency.
- **JPEG** has adjustable quality and flattens transparent regions onto white.
- **Lossless WebP** preserves transparency, with limits of 16,384 pixels per side and 64 megapixels overall. Oversized captures offer PNG instead. This simple encoder favors flat UI areas; photos or gradients may be larger than PNG.

## Optional AI · v0.9.8

**Off by default.** Local OCR needs no key. In **Settings → AI**, enable AI, choose an API format, enter the base URL, a vision-capable model ID and the corresponding API key, then click **Save and activate**.

**Configuration examples** (select a service for its docs; these examples are not a list of tested models)

| Service | API format | Base URL | Example model |
| --- | --- | --- | --- |
| [OpenAI](https://developers.openai.com/api/docs/models/gpt-5.4-mini) | OpenAI compatible | `https://api.openai.com/v1` | `gpt-5.4-mini` |
| [DeepSeek](https://api-docs.deepseek.com/guides/vision/) | OpenAI compatible | `https://api.deepseek.com/v1` | `deepseek-flash` |
| [Kimi](https://platform.kimi.ai/docs/guide/use-kimi-vision-model) | OpenAI compatible | `https://api.moonshot.ai/v1` | `kimi-k3.1-pro` |
| [Gemini](https://ai.google.dev/gemini-api/docs/openai) | OpenAI compatible | `https://generativelanguage.googleapis.com/v1beta/openai` | `gemini-helium` |
| [Claude](https://platform.claude.com/docs/en/build-with-claude/vision) | Claude compatible | `https://api.anthropic.com/v1` | `claude-opus-5-6` |

Use a model and URL available to your account. Enter just the base URL; SnipWeave appends `/chat/completions` or `/messages`. For example, choose **OpenAI compatible** for DeepSeek and use your DeepSeek key, not an OpenAI account. **Test connection** sends a generated blue square, not a screenshot. The provider may charge for the test.

Press **O** after selecting a region or finishing a scrolling capture. **Text Recognition** starts with **Local OCR**, even after you save a key. Switch to **AI OCR** for this selection, or save **AI OCR** as the default in **Settings → AI**. With that default, opening text recognition sends the selection immediately. If the automatic AI request fails, the panel returns to local OCR.

**Text Translation** detects the source on your Mac. Chinese translates to English, and English to Simplified Chinese. Other supported languages translate into SnipWeave’s interface language. Right-click **Text Translation** to choose a different target for this capture. If the source is unclear or mixed, or matches the target, choose a target before sending. Changing a menu alone makes no request. The panel reuses translations by language pair; click **Translate** for an uncached pair.

AI OCR and translation send the entire rendered selection, including annotations and off-screen parts of a long capture, to the configured service. Large images may be resized or declined. Cancellation cannot recall a sent request. Check important text against the original.

If you tested v0.9.8 before Build 53 and saved keys, macOS may ask once per saved key to allow **SnipWeaveKeychain**, SnipWeave’s bundled Keychain service. After choosing **Always Allow** for that item, you normally won’t need to approve every app update. Authorization alone does not close Settings or send an image.

**Switching services.** Each API format keeps one profile. Switching tabs or testing a connection does not activate a service. Choose **Save and activate** to switch. Saving a different URL under the same format replaces that profile without reusing the old key for the new address. Only use trusted HTTPS endpoints. HTTP is allowed only for keyless loopback connections.

**Keychain.** Keys are stored in this Mac’s Keychain and bound to the API format and endpoint. Saving a new key, switching services or re-enabling AI verifies access without sending a test request. OCR and translation only read the key silently. To renew access, click **Authorize Keychain** in **Settings → AI**. The in-memory cache lasts up to five minutes per endpoint.

**Disable or clear?** Turning AI off keeps your settings. **Clear settings…** turns it off, removes both local keys and resets both profiles. It does not revoke keys at the provider. Check your provider’s image retention and billing policies before use.

[Roadmap](ROADMAP.md)

## Privacy and limitations

**Why does a screenshot tool need Screen Recording?** macOS requires this permission to read the visible screen, even for one screenshot. On a capture request, SnipWeave takes a still image of each available display so you can select a region. During scrolling capture it samples the selected area to stitch the image. It does not record audio. Only AI OCR (including when set as the default) and translation send the selection to your provider. If you copy or save an image, your clipboard or folder sync settings still apply.

- No background update polling. The default build has no repository configured and does not check online. In a configured build, **Check for Updates…** requests the latest stable release from GitHub only when you click it. No image data is included. Downloads and installation are manual.
- Screen capture, Apple Vision OCR, QR decoding and stitching run on the Mac. Decoded links do not open automatically.
- Clipboard editing reads an image only on request. Copying replaces the current clipboard. Optional history starts off and lives in memory until disabled or the app quits.
- Window selection captures the **visible rectangle**, not covered content. Neither pixelation nor frosted glass is secure redaction. Remove sensitive material before sharing.

## Development

```sh
bash Scripts/test-wire.sh     # only the 22 loopback cases (Python 3); included in both suites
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
