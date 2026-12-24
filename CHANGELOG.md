# Changelog

## 0.9.0 — Unreleased

- Add folder, name template, PNG, JPEG quality and lossless WebP settings for captures and pins.
- Encode saved files on a serial background queue; reduce temporary WebP memory and skip unlikely scroll matches early.
- Add a permission-aware quick guide, shortcut conflict warnings, About and optional manual release checks. No repository is configured by default.
- Build a Universal macOS 14+ app and DMG. Intel device testing and Apple notarization remain pending.

## 0.8.0 — Local preview

First open-source preview. No public binary release yet.

- Separate the shipping app, synthetic test harness, and developer scripts.
- Allow local builds without a personal certificate. Add a verified DMG build and SHA-256 sidecar.
- Use a new bundle identifier, `org.snapbar.SnapBar`. Settings, permissions and login items from private builds are not migrated. Quit older builds before testing to avoid shortcut conflicts.
- Add bilingual documentation, an editor example and a macOS CI workflow.

## 0.7 — Private build

Window selection, selection loupe, pixel nudging, clipboard editing and improved matching near static headers and footers.

## 0.6 — Private build

Preferences, remappable shortcuts, customizable toolbar, backgrounds, floating pin controls, English and Simplified Chinese.

## 0.5 — Private build

On-device OCR, QR reading, color sampling, magnifier annotation and optional session history.

## 0.1–0.4 — Private builds

Area capture, inline annotations, scrolling capture, live preview and reverse trimming.
