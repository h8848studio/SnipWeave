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
  precondition(Set(Canvas.toolNames).isSubset(of: Set(LegacyTools.mapping.values)))
  testLocalization()
  let configured = Canvas.ordered(
    LegacyTools.normalized(["背景", "tool.rectangle", "矩形", "不存在"]),
    hidden: LegacyTools.normalized(["长截图", "画笔"]), stitched: false)
  precondition(
    configured.prefix(2) == ["tool.background", "tool.rectangle"] && !configured.contains("tool.pen")
      && !configured.contains("tool.scroll"))
  precondition(configured.suffix(2) == ["tool.cancel", "tool.copy"])
  precondition(Canvas.toolNames.allSatisfy { L($0) != $0 })
  precondition(Backdrop.names.allSatisfy { L($0) != $0 })
  if let lang = UserDefaults.standard.string(forKey: UILanguage.key), ["en", "zh-Hans"].contains(lang) {
    let url = Bundle.main.resourceURL!.appendingPathComponent("\(lang).lproj/ScreenRecording.strings")
    let entries = (try! NSString(contentsOf: url, encoding: String.Encoding.utf8.rawValue)).propertyListFromStringsFileFormat() as! [String: String]
    precondition(Set(entries.keys) == Set(RecordingCopy.allCases.map { $0.rawValue }))
    for key in RecordingCopy.allCases {
      precondition(!key.text.isEmpty && key.text == entries[key.rawValue])
    }
    let dialog = RecordingPermissionController.captureAccessAlert()
    let english = lang == "en"
    precondition(L("ai.key") == "API Key")
    precondition(L("ai.protocol") == (english ? "API format" : "接口类型"))
    precondition(L("ai.openAI") == (english ? "OpenAI compatible" : "OpenAI 兼容"))
    precondition(L("ai.claude") == (english ? "Claude compatible" : "Claude 兼容"))
    let steps = dialog.informativeText.components(separatedBy: "\n\n")
    precondition(steps.count == 3)
    precondition(dialog.messageText == (english ? "Screen Recording Access Required" : "截图需要屏幕录制权限"))
    precondition(steps[0].contains(english ? "Privacy & Security" : "隐私与安全性"))
    precondition(steps[1].contains(english ? "Applications" : "应用程序"))
    precondition(steps[1].contains("−") && steps[1].contains("+"))
    precondition(steps[2].contains(english ? "temporary history" : "临时截图历史"))
    precondition(dialog.buttons.map { $0.title } == (english
      ? ["System Settings…", "Restart SnipWeave", "Cancel"] : ["系统设置…", "重启 SnipWeave", "取消"]))
    precondition(dialog.buttons.last?.keyEquivalent == "\u{1b}")
    dialog.layout()
    print("PASS capture access alert", lang, dialog.window.frame.size)
    precondition(L("menu.settings") == (lang == "en" ? "Settings…" : "偏好设置…"))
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
  for i in 0..<7 {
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
  let stored = AIConfiguration(enabled: true, base: "https://api.deepseek.com/v1", model: "deepseek-flash")
  var form = AISettingsForm(AIProfiles(stored))
  form.keyPresence = [.openAI: true, .claude: false]
  for example in ["openAI", "replacement", "claude"] {
    if example == "replacement" { form.draft.base = AIProvider.openAI.base }
    if example == "claude" { form.select(.claude) }
    let section = VStack(alignment: .leading, spacing: PanelStyle.spacing) {
      Text(L("ai.title")).font(.title2.bold())
      AISettings(form: form)
    }.padding(PanelStyle.margin).frame(width: 593, alignment: .topLeading)
      .background(Color(nsColor: PanelStyle.background)).id(example)
    let ui = NSHostingView(rootView: section)
    window.contentView = ui
    ui.layoutSubtreeIfNeeded()
    precondition(ui.fittingSize.height <= 492)
    if let directory = ProcessInfo.processInfo.environment["SNIPWEAVE_SETTINGS_PREVIEW"] {
      ui.setFrameSize(ui.fittingSize)
      ui.layoutSubtreeIfNeeded()
      let rep = ui.bitmapImageRepForCachingDisplay(in: ui.bounds)!
      ui.cacheDisplay(in: ui.bounds, to: rep)
      try! rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: directory + "/ai-\(example).png"))
    }
  }
  print("PASS AI format UI fits settings: OpenAI compatible, replacement notice, Claude compatible")
  testKeychainWindowReturn()
  let icon = Bundle.main.url(forResource: "SnipWeaveBlue", withExtension: "icns")!
  precondition(NSImage(contentsOf: icon) != nil)
  print("PASS: settings, shortcuts, toolbar, backgrounds, pins, icon")
}

// Simulate the window transitions only. No access to credentials, network or
// the system authentication dialog is required to exercise these paths.
@MainActor private func testKeychainWindowReturn() {
  let old = app.preferences
  let w = PreferencesWindow(contentRect: NSRect(x: 0, y: 0, width: 768, height: 492),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
  w.isReleasedWhenClosed = false
  w.animationBehavior = .none
  app.preferences = w
  defer { w.close(); app.preferences = old }
  let model = PreferencesModel()
  model.window = w
  let original = NSHostingView(rootView: PreferencesView(model: model, page: 6))
  w.contentView = original
  w.orderFront(nil)
  func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.08)) }

  let recover = w.beginKeychainInteraction()
  w.orderOut(nil)
  precondition(!w.isVisible)
  recover()
  settle()
  precondition(w.isVisible && w.contentView === original && !w.awaitingKeychain)

  let reopen = w.beginKeychainInteraction()
  w.orderOut(nil)
  app.showPreferences()
  reopen()
  settle()
  precondition(w.isVisible && w.contentView === original)

  let capture = w.beginKeychainInteraction()
  capture()
  w.hideForCapture()
  settle()
  precondition(!w.isVisible && !w.awaitingKeychain)

  w.orderFront(nil)
  let close = w.beginKeychainInteraction()
  w.close()
  close()
  settle()
  precondition(!w.isVisible && !w.awaitingKeychain)
  print("PASS Keychain window return, same AI view, capture and manual close")
}
