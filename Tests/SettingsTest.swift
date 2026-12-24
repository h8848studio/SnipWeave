import AppKit
import SwiftUI

@MainActor func testSettings() {
  for choice: String? in [nil, "system"] {
    for code in ["zh", "zh-Hans-CN", "zh-Hant-TW", "zh-HK"] {
      precondition(!UILanguage.usesEnglish(choice, preferred: code))
    }
    for code: String? in ["en-JP", "ja-JP", "fr-FR", nil] {
      precondition(UILanguage.usesEnglish(choice, preferred: code))
    }
  }
  precondition(!UILanguage.usesEnglish("zh-Hans", preferred: "en"))
  precondition(UILanguage.usesEnglish("en", preferred: "zh"))
  precondition(Bundle.main.bundleIdentifier == "studio.h8848.snipweave.Tests")
  precondition(Chord.standard.map { $0.label } == ["⇧⌘A", "⇧⌘S"])
  precondition(!Chord(key: 1, mods: 0).valid)
  precondition(Chord(key: 122, mods: 0).valid)
  precondition(app.applyKeys([Chord.standard[0], Chord.standard[0]]) != nil)
  let configured = Canvas.ordered(
    ["背景", "矩形", "矩形", "不存在"], hidden: ["长截图", "画笔"], stitched: false)
  precondition(
    configured.prefix(2) == ["背景", "矩形"] && !configured.contains("画笔")
      && !configured.contains("长截图"))
  precondition(configured.suffix(2) == ["取消", "复制"])
  precondition(Canvas.toolNames.allSatisfy { UILanguage.translations[$0] != nil })
  precondition(Backdrop.names.allSatisfy { UILanguage.translations[$0] != nil })
  if let lang = UserDefaults.standard.string(forKey: UILanguage.key), ["en", "zh-Hans"].contains(lang) {
    precondition(L("偏好设置…") == (lang == "en" ? "Settings…" : "偏好设置…"))
  }
  let source = PreferencesView.sample
  precondition(Backdrop().draw(source) === source)
  for i in 1..<Backdrop.names.count {
    let result = Backdrop(style: i).draw(source)!
    precondition(result.width == source.width + 96 && result.height == source.height + 96)
    let alpha = NSBitmapImageRep(cgImage: result).colorAt(x: 0, y: 0)!.alphaComponent
    precondition(i == 6 ? alpha < 0.01 : alpha > 0.99)
  }
  guard let display = NSScreen.main else { fatalError("No screen") }
  let pin = FloatingShot(source, scale: 2, display: display, offset: 0)
  let area = display.visibleFrame
  pin.resize(0.6, in: area)
  precondition(abs(pin.zoom - 0.6) < 0.01)
  let m = pin.context()
  pin.command(m.item(withTag: 60)!)
  precondition(pin.alphaValue > 0.59 && pin.alphaValue < 0.61)
  let level = pin.level
  pin.command(m.item(withTag: 3)!)
  precondition(level != pin.level)
  let rect = NSRect(x: 0, y: 0, width: 768, height: 492)
  let window = PreferencesWindow(
    contentRect: rect, styleMask: [.titled, .closable], backing: .buffered, defer: false)
  let model = PreferencesModel()
  model.window = window
  let guide = NSHostingView(rootView: StartGuide())
  precondition(guide.fittingSize.width == 570 && guide.fittingSize.height < 620)
  model.conflicts = [0,1]
  for i in 0..<6 {
    let ui = NSHostingView(rootView: PreferencesView(model: model, page: i))
    window.contentView = ui
    ui.layoutSubtreeIfNeeded()
    precondition(ui.fittingSize.width == 768 && ui.fittingSize.height == 492)
    if let directory = ProcessInfo.processInfo.environment["SNIPWEAVE_SETTINGS_PREVIEW"] {
      let rep = ui.bitmapImageRepForCachingDisplay(in: ui.bounds)!
      ui.cacheDisplay(in: ui.bounds, to: rep)
      try! rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: directory + "/prefs-\(i).png"))
    }
  }
  let icon = Bundle.main.url(forResource: "SnipWeaveBlue", withExtension: "icns")!
  precondition(NSImage(contentsOf: icon) != nil)
  print("PASS: settings, shortcuts, toolbar, backgrounds, pins, icon")
}
