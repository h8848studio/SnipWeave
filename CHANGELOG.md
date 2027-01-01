# Changelog

## 1.0.1 — Stable (Build 59)

- Fix update checks: compare numeric versions first, then the build number in the official release title for matching versions. Both 1.0.0 builds can discover this new version.
- Extend regression coverage for pending saves, history clearing, display capture and late AI responses. No new features.

## 1.0.0 — History fix (Build 58)

- Clearing or disabling history invalidates pending history entries without cancelling the file save. Use the `build58` DMG. The original tag and Build 57 downloads are unchanged.

## 1.0.0 — Stable (Build 57)

- Protect new captures from late frames after cancellation. Keep the last good stitch when sampling is interrupted.
- Separate editing history from rendering. Wait for pending exports before quitting.
- Isolate local OCR and optional AI requests per selection. Retain the macOS 15 startup fix.
- Long captures support up to 64,000 pixels in height or 90 megapixels, whichever comes first. Oversized WebP exports offer PNG instead.
- Apple silicon, macOS 14+. Fixed self-signature, not Developer ID signed or notarized.

## 0.9.9 — Public preview (Build 56)

- Fix a launch crash during local OCR warm-up on macOS 15. Older systems now let Vision choose the compute device for the second recognition pass. OCR and missed-line recovery remain enabled.

## 0.9.8 — Public preview (Build 54)

### Text recognition and translation

- Press **O** to recognize text on your Mac. AI is off by default. With a vision model configured, choose **AI OCR** for one capture or explicitly set it as the default. If automatic AI OCR fails, the panel returns to local recognition without resending the image.
- **Text Translation** detects the source locally and translates Chinese to English or English to Simplified Chinese. Other supported languages default to the app language. Right-click to preselect a target. Changing a language alone never sends a request. The panel reuses a translation for the same language pair.
- **⌘C** copies selected text, or copies the whole result and closes the capture if nothing is selected. When changing languages, the previous translation stays labeled and cannot be copied as the new result.
- AI OCR and translation send the entire rendered selection, including annotations and off-screen parts of long captures, to the configured provider. The provider may retain images and charge for requests.

### Settings and upgrades

- Use OpenAI-compatible Chat Completions or Claude-compatible Messages. Each format keeps its own settings and endpoint-bound Keychain entry. Switching tabs or testing a connection does not activate a profile. Turning AI off retains both profiles; clearing settings removes them from this Mac.
- Verify Keychain access in Settings, not while capturing. A saved key appears masked. A connection test sends a generated color swatch, not your capture.
- **Build 52:** Fix layout constraint conflicts and window focus warnings in the recognition and translation panel.
- **Build 53:** Use a separately versioned, signed Keychain helper in fixed-signature builds to reduce repeated authorization after app updates. Existing testers may need to authorize each previously saved key once. Credentials are cached in memory for up to five minutes per endpoint.
- **Build 54:** Keep the same AI settings view after authorization. If access is denied, retry from Settings without losing your place. Do not reopen a window the user closed or minimized.
- Hide Clear History when capture history is disabled.

## 0.9.7 — Public preview (Build 35)

- Allow Esc while scrolling inside the selection. Release the temporary shortcut when leaving the selection or switching apps.
- Seed the first strip from the clean display snapshot and draw the border outside the crop.
- Sample more frequently during motion and verify larger jumps using distinct image fragments.
- Undo the last continuous upward trim during scrolling capture. Stop sampling
  on restore to prevent the next frame from trimming the image again.
- Compare distinctive edges on sparse pages and reject ambiguous motion.
- Choose pixelation or frosted glass for each mask in both editors.
- Explain screen capture permission and local processing in both READMEs.

## 0.9.6 — Public preview (Build 30)

- Move English and Simplified Chinese interface text into language packs.
  Preserve toolbar order and hidden tools saved by earlier versions.
- Recover from a stalled capture request so the next shortcut can work.
  Keep the stitched image available when scrolling capture times out.
- Explain how to grant screen recording access or repair a stale permission
  entry in English and Simplified Chinese. The alert opens recording settings
  directly without issuing another permission request.
- Keep the same bundle ID and pin the release signing certificate. Upgrading
  from the ad hoc v0.9.5 build may require granting screen recording access
  again. The preview is not notarized.

## 0.9.5 — Public preview

- Keep the annotation toolbar visible while drawing. Move it out of the
  way temporarily when it overlaps the selection and a stroke comes close.
- Retry transient scrolling capture failures twice. If sampling stops, keep
  the captured portion available for editing instead of discarding it.
- Invalidate display filters on wake. Keep area selection available when
  only window discovery fails, and relocate interrupted scroll controls
  to a connected screen.
- Recover missing OCR rows from overlapping long-image tiles without
  another Vision pass.

## 0.9.4 — Public preview

- Warm up on-device OCR in the background using synthetic text, prefer CPU
  execution where supported, and show a copyable first pass before line
  recovery. Keep the preview if recovery times out. Show tile progress on
  long images and cancel pending updates when leaving the panel.

- Detect missing text regions independently and rescan neighboring gaps
  together. Use automatic language detection with the newer Vision API on
  macOS 15+ for recovery, retaining the macOS 14 fallback. Avoid full-page
  second passes on dense captures. Add a timeout and delayed alternate scan.
- Join adjacent field labels and values. Choose Show original to review the
  first OCR pass before corrections or recovered lines.

- Prepare the annotation toolbar on the selected display during an area drag.
  Build color and stroke controls only when opened.
- Retry empty or failed OCR tiles locally with automatic language detection.
  Enlarge small selections and pad their edges on retry. Distinguish empty results
  from recognition errors in the results panel.

## 0.9.3 — Public preview

- Reuse display filters until a screen change or capture error. Refresh window targets on each area capture.
- Prepare hidden windows during capture and build editing tools only on selection. No background recording.

### Included from 0.9.2 (local only)

- Skip the menu dismissal delay for area and scrolling hotkeys.
- Capture displays concurrently before showing overlays. Reuse one visible-window list for area selection.

## 0.9.1 — Public preview

- Choose a display after triggering area or scrolling capture. Start a selection on one display to dismiss the others, or press Esc before selecting to cancel everywhere.
- Use the selected display’s scale, window targets and capture filter for editing and scrolling. Each selection stays on one display.
- Add regression tests for both directions on a two-display setup.

## 0.9.0 — Public preview

- Introduce SnipWeave by H8848 Studio with bundle ID `studio.h8848.snipweave`. Previous settings, permissions and login items do not migrate automatically.
- Add folder, name template, PNG, JPEG quality and lossless WebP settings for captures and pins.
- Encode saved files on a serial background queue; reduce temporary WebP memory and skip unlikely scroll matches early.
- Add a permission-aware quick guide, shortcut conflict warnings, About and optional manual release checks. No repository is configured by default.
- Ship an Apple silicon–only DMG (arm64, macOS 14+). This preview is not notarized.

## 0.8.0 — Local preview

First open-source preview. No public binary release yet.

- Separate the shipping app, synthetic test harness, and developer scripts.
- Allow local builds without a personal certificate. Add a verified DMG build and SHA-256 sidecar.
- Separate the public preview identity from the private build. Settings, permissions and login items from private builds are not migrated. Quit older builds before testing to avoid shortcut conflicts.
- Add bilingual documentation, an editor example and a macOS CI workflow.

## 0.7 — Private build

Window selection, selection loupe, pixel nudging, clipboard editing and improved matching near static headers and footers.

## 0.6 — Private build

Preferences, remappable shortcuts, customizable toolbar, backgrounds, floating pin controls, English and Simplified Chinese.

## 0.5 — Private build

On-device OCR, QR reading, color sampling, magnifier annotation and optional session history.

## 0.1–0.4 — Private builds

Area capture, inline annotations, scrolling capture, live preview and reverse trimming.
