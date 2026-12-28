import AppKit

private func expectAIError<T>(_ expected: AIError, _ operation: () throws -> T) {
  do {
    _ = try operation()
    preconditionFailure("Unexpected success \(expected)")
  } catch { precondition(error as? AIError == expected) }
}

private func testKeyDraft() {
  var form = AIConfiguration()
  form.enabled = true
  var key = AIKeyDraft()
  key.edit("dummy", for: form)
  form.model = "test"
  form.base += "/chat/completions/"
  precondition(!key.needsConfirmation(for: try! form.validated()))
  form.base = "https://"
  expectAIError(.address) { try form.validated() }
  form.base = "https://api.deepseek.com/v1"
  let target = try! form.validated()
  precondition(key.value == "dummy" && key.needsConfirmation(for: target))
  // Cancel, change the URL, and ensure a stale confirmation can't approve the new address.
  form.base += "/other"
  precondition(!key.approve(target, current: form))
  precondition(key.needsConfirmation(for: try! form.validated()))
  form.base = target.base + "/"
  precondition(key.approve(target, current: form))
  precondition(!key.needsConfirmation(for: target) && key.value == "dummy")
  form.provider = .claude
  precondition(key.needsConfirmation(for: try! form.validated()))
  key.edit("", for: form)
  precondition(key.value.isEmpty && !key.needsConfirmation(for: target))
  form.base = ""
  key.edit("replacement", for: form)
  precondition(key.needsConfirmation(for: target))
  print("PASS AI key draft: key first, URL edits, changed protocol, stale approval, clear")
}

private func testSavedKeyDisplay() {
  for provider in AIProvider.allCases {
    let stored = AIConfiguration(enabled: true, provider: provider, base: provider.base, model: "test")
    var form = AISettingsForm(AIProfiles(stored))
    precondition(form.keyMask.isEmpty)
    form.keyPresence[provider] = true
    precondition(form.keyMask == "••••••••" && form.typedKey.value.isEmpty && form.status == .saved)
    form.draft.model = "new"
    form.draft.base += provider.route
    precondition(form.keyMask == "••••••••" && form.status == .edited)
    form.draft.base = "https://other.invalid/v1"
    precondition(form.keyMask.isEmpty && form.status == .missingKey)
    form.draft.base = "https://"
    precondition(form.keyMask.isEmpty)
    form.draft.base = "http://localhost:8080"
    precondition(form.keyMask.isEmpty)
    form.draft = stored
    form.select(provider == .openAI ? .claude : .openAI)
    precondition(form.keyMask.isEmpty && form.typedKey.value.isEmpty)
    form.select(provider)
    form.typedKey.edit("fixture-replacement", for: stored)
    precondition(form.status == .edited && form.keyMask.isEmpty)
    form.typedKey.edit("", for: stored)
    precondition(form.status == .saved && form.keyMask == "••••••••")
    form.keyPresence[provider] = false
    precondition(form.keyMask.isEmpty && form.status == .missingKey)
  }
  print("PASS AI saved mask: both providers, endpoint scope, blank draft, replace, revert and removal")
}

private func testProfileSwitching() {
  let first = AIConfiguration(enabled: true, base: "https://api.deepseek.com/v1", model: "deepseek-flash", target: .japanese)
  var ui = AISettingsForm(AIProfiles(first))
  ui.keyPresence = [.openAI: true, .claude: false]
  precondition(ui.status == .saved)
  let legacy = try! JSONEncoder().encode(first)
  precondition(!String(decoding: legacy, as: UTF8.self).contains("preferAI"))
  precondition(!(try! JSONDecoder().decode(AIConfiguration.self, from: legacy)).aiFirst)
  ui.edit(\.aiFirst, value: true, for: .openAI)
  precondition(ui.status == .edited && !ui.profiles.active.aiFirst)
  ui.select(.claude)
  precondition(!ui.draft.aiFirst)
  ui.select(.openAI)
  precondition(ui.draft.aiFirst)
  ui.edit(\.aiFirst, value: false, for: .openAI)
  precondition(ui.status == .saved)
  ui.select(.claude)
  precondition(ui.draft.base == AIProvider.claude.base && ui.draft.model.isEmpty && ui.status == .missingKey)
  precondition(ui.profiles.active == first)
  ui.select(.openAI)
  precondition(ui.draft == first && ui.status == .saved)
  ui.typedKey.edit("dummy-open", for: ui.draft)
  ui.draft.base = "https://different.invalid/v1"
  ui.draft.model = "unsaved"
  let edited = ui.draft
  ui.select(.claude)
  precondition(ui.typedKey.value.isEmpty && ui.status == .missingKey)
  ui.draft.model = "claude-test"
  ui.draft.target = .german
  ui.typedKey.edit("dummy-claude", for: ui.draft)
  let second = ui.draft
  ui.select(.openAI)
  ui.edit(\.target, value: .french, for: .claude)
  ui.edit(\.model, value: "late-model", for: .claude)
  precondition(ui.draft == edited && ui.profiles.active == first)
  ui.select(.claude)
  precondition(ui.draft.target == .french && ui.draft.model == "late-model")
  ui.edit(\.model, value: second.model, for: .claude)
  ui.edit(\.target, value: second.target, for: .claude)
  print("PASS AI settings: delayed language and model edits stay with originating provider")
  for _ in 0..<5 {
    ui.select(.openAI)
    precondition(ui.draft == edited && ui.typedKey.value == "dummy-open")
    precondition(ui.typedKey.needsConfirmation(for: edited))
    ui.select(.claude)
    precondition(ui.draft == second && ui.typedKey.value == "dummy-claude")
    precondition(!ui.typedKey.needsConfirmation(for: second) && ui.profiles.active == first)
  }
  ui.didSave(second)
  precondition(ui.status == .saved && ui.profiles.active == second)
  ui.select(.openAI)
  precondition(ui.draft == edited && ui.typedKey.value == "dummy-open")
  ui.discardKeys()
  ui.select(.claude)
  precondition(ui.typedKey.value.isEmpty)
  ui.select(.openAI)
  precondition(ui.typedKey.value.isEmpty)
  var reopened = AISettingsForm(ui.profiles)
  reopened.keyPresence = [.openAI:true, .claude:true]
  reopened.select(.openAI)
  precondition(reopened.draft == first && reopened.status == .edited)
  precondition(reopened.profiles.active == second)
  reopened.didSave(first)
  precondition(reopened.profiles.active == first && reopened.status == .saved)
  print("PASS AI settings: switch round trips, draft isolation, address approval, one active provider")
}

private func testFormatSettings() {
  let stored = AIConfiguration(enabled: true, base: "https://api.deepseek.com/v1", model: "deepseek-flash")
  let archive = try! JSONEncoder().encode(AIProfiles(stored))
  let profiles = try! JSONDecoder().decode(AIProfiles.self, from: archive)
  var form = AISettingsForm(profiles)
  form.keyPresence = [.openAI: true, .claude: false]
  precondition(AIProvider.allCases == [.openAI, .claude])
  precondition(form.draft == stored && form.status == .saved && form.canSubmit && !form.keyMask.isEmpty)
  form.select(.claude)
  precondition(form.draft.base == AIProvider.claude.base && form.keyMask.isEmpty && !form.canSubmit)
  form.draft.base = ""
  form.draft.model = "vision"
  precondition(!form.canSubmit)
  form.draft.base = "http://localhost:8080/v1"
  precondition(form.canSubmit)
  form.draft.base = "https://example.invalid/v1"
  precondition(!form.canSubmit)
  form.typedKey.edit("test-claude", for: form.draft)
  precondition(form.canSubmit)
  form.select(.openAI)
  precondition(form.draft == stored && form.typedKey.value.isEmpty && !form.keyMask.isEmpty)
  for base in [AIProvider.openAI.base, "https://api.deepseek.com.example.invalid/v1"] {
    form.draft.base = base
    precondition(form.replacesSavedService && !form.canSubmit && form.status == .missingKey && form.keyMask.isEmpty)
    precondition(String(format: L("ai.replaceNote"), form.saved.serviceName).contains("api.deepseek.com"))
  }
  form.draft.base = stored.endpoint + "/"
  precondition(!form.replacesSavedService && form.canSubmit && form.status == .saved)
  form.draft.model = " "
  precondition(!form.canSubmit)
  form.select(.claude)
  precondition(form.typedKey.value == "test-claude" && form.profiles.active == stored)
  form.discardKeys()
  precondition(!form.canSubmit && form.typedKey.value.isEmpty)
  print("PASS two API formats: Build 50 profile, draft isolation, address binding, required fields and replacement notice")
}

func testAIProtocol() {
  testFormatSettings()
  testKeyDraft()
  testSavedKeyDisplay()
  testProfileSwitching()
  let stored = AIConfiguration(enabled: true, base: "https://stub.invalid/v1", model: "stub")
  var edit = stored
  func status(_ input: String = "", _ hasKey: Bool = true) -> AIConfiguration.FormStatus {
    edit.formStatus(saved: stored, hasSavedKey: hasKey, input: input)
  }
  precondition(status() == .saved && status("dummy") == .edited)
  edit.base += "/"
  precondition(status() == .saved && status("", false) == .missingKey)
  edit.model = "new-model"
  precondition(status() == .edited)
  edit.model = stored.model
  precondition(status() == .saved)
  edit.base = "https://another.invalid/v1"
  precondition(status() == .missingKey && status("dummy") == .edited)
  edit.base = "http://localhost:8000/v1"
  precondition(status("", false) == .edited)
  edit.enabled = false
  precondition(status() == .off)
  let empty = AIConfiguration()
  precondition(!empty.canClear(saved: empty, hasSavedKey: false, input: ""))
  precondition(empty.canClear(saved: stored, hasSavedKey: false, input: ""))
  precondition(empty.canClear(saved: empty, hasSavedKey: true, input: ""))
  precondition(empty.canClear(saved: empty, hasSavedKey: false, input: "dummy"))
  print("PASS AI form: unchanged save, edits, revert, keyless, disabled, reset eligibility")
  var config = AIConfiguration()
  precondition(!config.enabled)
  let png = try! AIClient.png(nil)
  let tall = CGContext(data: nil, width: 32, height: 9000, bitsPerComponent: 8, bytesPerRow: 0,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.makeImage()!
  expectAIError(.tooLarge) { try AIClient.png(tall) }
  expectAIError(.disabled) { try AIClient.request(config, key: "dummy", operation: .ocr, png: png) }
  config.enabled = true
  expectAIError(.model) { try config.validated() }
  config.model = "vision-test"
  for bad in ["http://example.org/v1", "https://user:key@example.org", "https://a/?key=s",
              "https://a/#fragment", "file:///tmp/x", "https://a/../b", "http://localhost.example.org"] {
    config.base = bad
    expectAIError(.address) { try config.validated() }
  }
  config.base = "http://127.0.0.1:11434/v1/"
  expectAIError(.invalidKey) { try config.authorize("sample") }
  let loopback = try! AIClient.request(config, key: "", operation: .ocr, png: png)
  precondition(loopback.url?.absoluteString == "http://127.0.0.1:11434/v1/chat/completions")
  precondition(loopback.value(forHTTPHeaderField: "Authorization") == nil)
  for provider in AIProvider.allCases {
    config.provider = provider
    config.base = provider.base + provider.route + "/"
    config.target = .japanese
    expectAIError(.missingKey) { try config.authorize("") }
    expectAIError(.invalidKey) { try config.authorize("abc\r\nother: header") }
    let req = try! AIClient.request(config, key: "mock-secret", operation: .translate, png: png)
    let open = provider == .openAI
    let normalized = try! config.validated()
    precondition((try! normalized.validated()) == normalized)
    precondition(req.httpMethod == "POST" && req.url?.absoluteString == provider.base + provider.route)
    precondition(req.value(forHTTPHeaderField: "Authorization") == (open ? "Bearer mock-secret" : nil))
    precondition(req.value(forHTTPHeaderField: "x-api-key") == (open ? nil : "mock-secret"))
    precondition(req.value(forHTTPHeaderField: "anthropic-version") == (open ? nil : "2023-06-01"))
    let body = try! JSONSerialization.jsonObject(with: req.httpBody!) as! AIClient.JSON
    let message = (body["messages"] as! [AIClient.JSON])[0]
    let parts = message["content"] as! [AIClient.JSON]
    precondition((parts[1]["text"] as! String).contains("tag ja"))
    precondition((parts[1]["text"] as! String).contains("Detect the source language"))
    var manual = config
    manual.source = .korean
    let override = try! AIClient.request(manual, key: "mock-secret", operation: .translate, png: png)
    precondition(String(decoding: override.httpBody!, as: UTF8.self).contains("source language tag ko."))
    let restored = try! JSONDecoder().decode(AIConfiguration.self, from: JSONEncoder().encode(manual))
    precondition(restored == config && restored.source == nil)
    precondition(body["model"] as? String == config.model)
    if open {
      let url = (parts[0]["image_url"] as! AIClient.JSON)["url"] as! String
      precondition(url == "data:image/png;base64," + png.base64EncodedString())
    } else {
      let source = parts[0]["source"] as! AIClient.JSON
      precondition(source["data"] as? String == png.base64EncodedString())
    }
    let data = Data((open ? #"{"choices":[{"message":{"content":"  00A\nB"}}]}"#
                          : #"{"content":[{"type":"thinking","text":"skip"},{"type":"text","text":"  00A\nB"}]}"#).utf8)
    let output = try! AIClient.result(data, status: 200, provider: provider)
    precondition(output == "  00A\nB")
  }
  for (status, issue) in [(301, AIError.redirect), (401, .auth), (404, .notFound), (429, .limited),
                          (413, .tooLarge), (504, .timeout), (503, .server), (200, .response)] {
    expectAIError(issue) { try AIClient.result(Data(), status: status, provider: .openAI) }
  }
  expectAIError(.truncated) {
    try AIClient.result(Data(#"{"stop_reason":"max_tokens"}"#.utf8), status: 200, provider: .claude)
  }
  expectAIError(.refused) {
    try AIClient.result(Data(#"{"choices":[{"message":{"refusal":"no"}}]}"#.utf8), status: 200, provider: .openAI)
  }
  print("PASS AI default off, HTTPS, request formats, prompts, parsing, failure handling")
}

// Every URL is intercepted locally. No real API endpoint or credential is used.
private final class AIFixture: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    let url = request.url!
    precondition(url.host == "stub.invalid")
    let claude = url.path == "/v1/messages"
    precondition(claude || url.path == "/v1/chat/completions")
    precondition(request.value(forHTTPHeaderField: claude ? "x-api-key" : "Authorization")
                 == (claude ? "not-a-key" : "Bearer not-a-key"))
    let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
    client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    let raw = claude ? #"{"content":[{"type":"text","text":"translated"}]}"#
                     : #"{"choices":[{"message":{"content":"transcribed"}}]}"#
    client!.urlProtocol(self, didLoad: Data(raw.utf8))
    client!.urlProtocolDidFinishLoading(self)
  }
}

@MainActor func testAIOverlay(_ host: NSView, _ canvas: Canvas, _ page: CGImage) async throws {
  precondition(Bundle.main.bundleIdentifier == "studio.h8848.snipweave.Tests")
  let defaults = UserDefaults.standard
  let old = defaults.object(forKey: AIConfiguration.storage)
  defer { defaults.set(old, forKey: AIConfiguration.storage) }
  defaults.removeObject(forKey: AIConfiguration.storage)
  precondition(!AIConfiguration.load().enabled)
  let local = ResultOverlay(host: host, canvas: canvas, image: page, qr: false)
  precondition(local.ai == nil)
  local.job?.cancel()
  local.show("Local text", qr: false)
  let copy = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0,
    windowNumber: host.window!.windowNumber, context: nil, characters: "c", charactersIgnoringModifiers: "c",
    isARepeat: false, keyCode: 8)!
  var writes = [String]()
  local.copyText = { writes.append($0); return true }
  local.output.setSelectedRange(NSRange(location: 0, length: 5))
  precondition(local.output.performKeyEquivalent(with: copy))
  precondition(writes == ["Local"] && local.superview != nil)
  local.output.setSelectedRange(NSRange(location: 0, length: 0))
  precondition(local.performKeyEquivalent(with: copy))
  precondition(writes == ["Local", "Local text"] && local.superview == nil)
  print("PASS smart copy: selection stays open, unselected Cmd+C copies all and closes")
  var cfg = AIConfiguration(enabled: true, base: "https://stub.invalid/v1", model: "fixture")
  try cfg.persist()
  let qr = ResultOverlay(host: host, canvas: canvas, image: page, qr: true)
  precondition(qr.ai == nil)
  qr.dismiss()
  if let appearance = ProcessInfo.processInfo.environment["SNIPWEAVE_PANEL_APPEARANCE"] {
    NSApp.appearance = NSAppearance(named: appearance == "light" ? .aqua : .darkAqua)
    host.window?.appearance = NSApp.appearance
  }
  func snapshot(_ name: String, view: NSView? = nil) throws {
    guard let folder = ProcessInfo.processInfo.environment["SNIPWEAVE_AI_PREVIEW"] else { return }
    host.layoutSubtreeIfNeeded()
    let area = view ?? host
    let rep = area.bitmapImageRepForCachingDisplay(in: area.bounds)!
    area.cacheDisplay(in: area.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
  }
  func select(_ control: NSSegmentedControl, _ index: Int) {
    precondition(!control.isHiddenOrHasHiddenAncestor && control.isEnabled(forSegment: index))
    control.selectedSegment = index
    precondition(control.sendAction(control.action, to: control.target))
  }
  func press(_ bar: AIControls, _ index: Int) {
    if index == 2 {
      select(bar.modes, 1)
    } else {
      if bar.modes.selectedSegment != 0 { select(bar.modes, 0) }
      if bar.methods.selectedSegment != index { select(bar.methods, index) }
    }
    precondition(bar.modes.selectedSegment == (index == 2 ? 1 : 0))
    precondition(bar.translationRow.isHidden == (index != 2))
    precondition(bar.recognitionRow.isHidden == (index == 2))
  }
  func languageMenu(_ bar: AIControls, _ index: Int) -> LanguagePicker? {
    let modes = bar.modes
    let point = NSPoint(x: modes.bounds.width * (CGFloat(index) + 0.5) / 2, y: modes.bounds.midY)
    let click = NSEvent.mouseEvent(with: .rightMouseDown, location: modes.convert(point, to: nil),
      modifierFlags: [], timestamp: 0, windowNumber: host.window!.windowNumber, context: nil,
      eventNumber: 0, clickCount: 1, pressure: 1)!
    return (modes as? ReadingModes)?.targetPicker(for: click)
  }
  let localFixture = "The library opens at noon on Sunday."
  func prepare(_ run: @escaping AIControls.Run) -> ResultOverlay {
    let panel = ResultOverlay(host: host, canvas: canvas, image: page, qr: false, runAI: run)
    panel.job?.cancel()
    panel.show(localFixture, qr: false, raw: "Raw text")
    precondition(panel.ai?.modes.segmentCount == 2 && panel.ai?.methods.segmentCount == 2 && panel.ai?.operation == nil)
    return panel
  }
  for provider in AIProvider.allCases {
    cfg.provider = provider
    try cfg.persist()
    var requests: [AIOperation] = []
    let panel = prepare { config, op, image in
      requests.append(op)
      let options = URLSessionConfiguration.ephemeral
      options.protocolClasses = [AIFixture.self]
      let client = AIClient(session: URLSession(configuration: options))
      return try await client.run(config, operation: op, image: image, draftKey: "not-a-key")
    }
    let ai = panel.ai!
    precondition(ai.translationRow.isHidden && ai.modes.selectedSegment == 0)
    precondition(!ai.recognitionRow.subviews.contains { $0 is NSTextField })
    precondition(ai.methods.frame.minX == ai.sourceMenu.frame.minX)
    precondition(ai.methods.accessibilityLabel() == L("ai.method"))
    precondition(panel.title.isHidden && panel.output.accessibilityLabel() == L("ai.local"))
    precondition(panel.rawButton.superview === ai.recognitionRow && !panel.rawButton.isHidden)
    precondition(ai.methods.frame.maxX + 8 <= panel.rawButton.frame.minX)
    let resultTop = panel.output.enclosingScrollView!.frame.maxY
    precondition(resultTop == ai.contentTop - 10)
    let originalPanel = panel.title.superview
    try snapshot("local")
    precondition(requests.isEmpty && panel.copyButton.isEnabled)
    let index = provider == .openAI ? 1 : 2
    press(ai, index)
    precondition(ai.job != nil && !panel.copyButton.isEnabled && panel.rawButton.isHidden)
    precondition(!ai.modes.isEnabled(forSegment: 1) && !ai.methods.isEnabled(forSegment: 1) && ai.modes.isEnabled(forSegment: 0))
    panel.updateProgress(.preview("Background OCR"))
    precondition(!panel.title.isHidden && panel.title.stringValue == L(index == 1 ? "ai.working" : "ai.translating"))
    precondition(panel.output.enclosingScrollView?.isHidden == true && !panel.copyButton.isEnabled)
    try snapshot("busy")
    await ai.job?.value
    precondition(requests == [index == 1 ? .ocr : .translate])
    let expected = index == 1 ? "transcribed" : "translated"
    precondition(panel.output.string == expected && panel.copyButton.isEnabled)
    precondition(panel.title.isHidden && panel.output.enclosingScrollView?.isHidden == false)
    precondition(panel.output.enclosingScrollView!.frame.maxY == resultTop)
    if index == 1 { precondition(panel.output.accessibilityLabel() == L("ai.ocr")) }
    precondition(panel.title.superview === originalPanel && panel.subviews.count == 1)
    try snapshot(provider.rawValue)
    panel.show("The library will be open tomorrow.", qr: false, raw: "Raw result")
    precondition(panel.output.string == expected && panel.rawButton.isHidden)
    let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                  timestamp: 0, windowNumber: host.window!.windowNumber, context: nil,
                                  characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                  isARepeat: false, keyCode: 53)!
    panel.output.keyDown(with: escape)
    precondition(ai.modes.selectedSegment == 0 && ai.translationRow.isHidden)
    precondition(panel.output.string == "The library will be open tomorrow." && !panel.rawButton.isHidden)
    panel.rawButton.state = .on
    panel.toggleRaw()
    precondition(panel.title.isHidden && panel.output.enclosingScrollView!.frame.maxY == resultTop)
    press(ai, index)
    precondition(ai.job == nil && panel.output.string == expected && requests.count == 1 && panel.title.isHidden)
    press(ai, 0)
    precondition(panel.output.string == "Raw result" && panel.copyButton.isEnabled)
    panel.dismiss()
  }
  print("PASS one-click AI OCR and translation in one panel, local OCR isolation, raw text and cache")
  let statusPanel = prepare { _, _, _ in fatalError("Local status must not send a request") }
  let staleProgress = Task { @MainActor in
    statusPanel.updateProgress(.scanning(1, 2))
    statusPanel.updateProgress(.preview("Stale preview"))
  }
  staleProgress.cancel()
  await staleProgress.value
  precondition(statusPanel.title.isHidden && statusPanel.output.string == localFixture)
  print("PASS cancelled OCR progress cannot reintroduce a status or change the result")
  statusPanel.updateProgress(.scanning(1, 2))
  precondition(!statusPanel.title.isHidden && statusPanel.title.stringValue.contains("1/2"))
  statusPanel.updateProgress(.preview("Draft"))
  precondition(!statusPanel.title.isHidden && statusPanel.title.stringValue == L("scan.checking"))
  precondition(statusPanel.output.enclosingScrollView!.frame.maxY < statusPanel.title.frame.minY)
  statusPanel.show("Final", qr: false)
  precondition(statusPanel.title.isHidden && statusPanel.rawButton.isHidden)
  statusPanel.show("", qr: false, errorCode: 42)
  precondition(!statusPanel.title.isHidden && statusPanel.title.stringValue == L("scan.failed"))
  statusPanel.show("", qr: false)
  precondition(!statusPanel.title.isHidden && statusPanel.title.stringValue == L("scan.noText"))
  statusPanel.dismiss()
  print("PASS OCR headings hidden on success, original toggle aligned, progress and failures visible")
  var priorityCalls = 0
  cfg.aiFirst = true
  try cfg.persist()
  for fail in [false, true] {
    let priority = ResultOverlay(host: host, canvas: canvas, image: page, qr: false) { input, op, _ in
      priorityCalls += 1
      precondition(input.aiFirst && op == .ocr)
      if fail { throw AIError.accessRequired }
      return "AI first"
    }
    priority.job?.cancel()
    let controls = priority.ai!
    precondition(controls.operation == .ocr && controls.methods.selectedSegment == 1)
    await controls.job?.value
    priority.show("Local backup", qr: false)
    precondition(priority.copyButton.isEnabled)
    if fail {
      precondition(controls.operation == nil && controls.methods.selectedSegment == 0 && !priority.title.isHidden)
      precondition(priority.output.string == "Local backup" && priority.title.stringValue.contains(AIError.accessRequired.message))
    } else {
      precondition(priority.output.string == "AI first" && priority.title.isHidden)
      press(controls, 0)
      precondition(priority.output.string == "Local backup")
    }
    priority.dismiss()
  }
  precondition(priorityCalls == 2)
  cfg.aiFirst = false
  try cfg.persist()
  print("PASS opt-in default OCR, late local backup, silent fallback without retries")
  var targets = [TranslationTarget]()
  var ocrCount = 0
  let langPanel = prepare { request, op, _ in
    if op == .ocr { ocrCount += 1; return "OCR" }
    precondition(op == .translate)
    targets.append(request.target)
    let wire = try AIClient.request(request, key: "fixture", operation: op, png: AIClient.png(nil))
    precondition(String(decoding: wire.httpBody!, as: UTF8.self).contains("tag " + request.target.rawValue + "."))
    return request.target.title
  }
  let bar = langPanel.ai!
  let menu = bar.language
  let choices = TranslationTarget.allCases
  precondition(Array(menu.itemTitles.prefix(choices.count)) == choices.map(\.title))
  precondition(bar.target == .simplified && menu.titleOfSelectedItem == TranslationTarget.simplified.title)
  langPanel.show("123.00", qr: false)
  precondition(menu.titleOfSelectedItem == L("ai.chooseTarget") && bar.translationRow.bounds.contains(menu.frame))
  precondition(bar.translationRow.isHidden && !bar.frame.intersects(bar.translationRow.frame))
  precondition(languageMenu(bar, 0) == nil)
  let preflight = languageMenu(bar, 1)!
  precondition(preflight === menu && preflight.itemTitles.prefix(choices.count).elementsEqual(choices.map(\.title)))
  preflight.selectItem(at: choices.firstIndex(of: .french)!)
  precondition(preflight.sendAction(preflight.action, to: preflight.target))
  precondition(bar.target == .french && bar.translationRow.isHidden && bar.job == nil && targets.isEmpty)
  precondition(bar.modes.selectedSegment == 0 && langPanel.output.string == "123.00")
  print("PASS language controls only in translation; context menu preselects without sending")
  func choose(_ choice: TranslationTarget) {
    menu.selectItem(at: choices.firstIndex(of: choice)!)
    precondition(menu.sendAction(menu.action, to: menu.target))
    precondition(bar.target == choice && menu.titleOfSelectedItem == choice.title)
  }
  for (i, choice) in choices.enumerated() {
    choose(choice)
    precondition(targets.count == i && bar.job == nil)
    if i == 0 {
      precondition(langPanel.output.string == "123.00")
    } else {
      precondition(langPanel.output.string == choices[i-1].title && !langPanel.title.isHidden)
      precondition(langPanel.title.stringValue.contains(choices[i-1].title) && !langPanel.copyButton.isEnabled)
    }
    if i == 0 { press(bar, 2) } else {
      precondition(!bar.apply.isHidden)
      bar.apply.performClick(nil)
    }
    precondition(!menu.isEnabled && !bar.translationRow.isHidden && bar.apply.isHidden)
    precondition(languageMenu(bar, 1) == nil)
    await bar.job?.value
    precondition(menu.isEnabled && targets.last == choice && langPanel.output.string == choice.title)
    precondition(langPanel.title.stringValue.contains(choice.title) && langPanel.copyButton.isEnabled)
    if choice == .traditional { try snapshot("target") }
  }
  choose(.japanese)
  precondition(bar.job == nil && bar.apply.isHidden && langPanel.output.string == TranslationTarget.japanese.title)
  press(bar, 1)
  await bar.job?.value
  choose(.english)
  precondition(langPanel.output.string == "OCR")
  press(bar, 2)
  precondition(bar.job == nil && langPanel.output.string == TranslationTarget.english.title)
  precondition(ocrCount == 1 && targets == choices && AIConfiguration.load() == cfg)
  select(bar.modes, 0)
  precondition(bar.methods.selectedSegment == 1 && bar.job == nil && langPanel.output.string == "OCR")
  precondition(ocrCount == 1 && targets == choices)
  langPanel.dismiss()
  let narrow = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: 465))
  let small = ResultOverlay(host: narrow, canvas: canvas, image: page, qr: false) { _,_,_ in fatalError() }
  let compact = small.ai!
  precondition(compact.target == nil && compact.translationRow.bounds.contains(compact.language.frame))
  precondition(!compact.translationRow.frame.intersects(compact.frame))
  precondition(compact.translationRow.isHidden && !compact.apply.frame.intersects(compact.language.frame))
  precondition(compact.translationRow.bounds.contains(compact.sourceMenu.frame))
  precondition(!compact.sourceMenu.frame.intersects(compact.language.frame))
  precondition(compact.recognitionRow.bounds.contains(compact.methods.frame))
  precondition(compact.modes.segmentDistribution == .fillEqually)
  precondition(compact.apply.title == L("ai.applyTranslation") && compact.apply.title != L("ai.translate"))
  for (i, key) in ["ai.textRecognition", "ai.translate"].enumerated() {
    let label = L(key)
    precondition(compact.modes.label(forSegment: i) == label && compact.modes.alignment(forSegment: i) == .center)
    let width = (label as NSString).size(withAttributes: [.font: compact.modes.font ?? NSFont.systemFont(ofSize: 13)]).width
    precondition(width + 24 <= compact.modes.bounds.width / 2)
    print("PASS compact tab \(label): \(width) pt text, \(compact.modes.bounds.width / 2) pt segment, centered")
  }
  precondition(compact.recognitionRow.bounds.contains(small.rawButton.frame))
  precondition(compact.methods.frame.maxX + 8 <= small.rawButton.frame.minX)
  precondition(compact.frame.minY > small.title.frame.maxY)
  precondition(compact.groupFrame.contains(compact.translationRow.frame))
  precondition(compact.frame.minX == compact.groupFrame.minX && compact.frame.maxX == compact.groupFrame.maxX)
  precondition(small.copyButton.frame.maxX == compact.groupFrame.maxX)
  try snapshot("compact", view: small.title.superview!)
  small.dismiss()
  let english = "The bookshop will open at 11 a.m. this Saturday, an hour later than usual. The café upstairs will still open at 9.\n\nIf you’re coming for the reading group, please use the side entrance on Oak Street. We’ll meet by the window on the second floor.\n\nSee you on Saturday!"
  let chinese = "这周六，书店会比平时晚一小时开门，上午 11 点开始营业。楼上的咖啡馆还是早上 9 点开门。\n\n来参加读书会的朋友，请从橡树街的侧门进。我们在二楼靠窗的位置见。\n\n周六见！"
  precondition(SourceDetection.detect(english) == .english)
  precondition(SourceDetection.detect(chinese) == .simplified)
  precondition(SourceDetection.detect("123.00") == nil)
  precondition(SourceDetection.detect("test") == .english)
  precondition(SourceDetection.detect("hello") == .english)
  precondition(SourceDetection.detect("bonjour") == .french)
  precondition(SourceDetection.detect("こんにちは") == .japanese)
  let mixed = "Hello and welcome to our library. 欢迎来图书馆看书。"
  precondition(SourceDetection.detect(mixed) == nil)
  precondition(SourceDetection.detect("OK") == nil)
  for englishUI in [false, true] {
    precondition(TranslationTarget.simplified.suggestedTarget(englishUI: englishUI) == .english)
    precondition(TranslationTarget.traditional.suggestedTarget(englishUI: englishUI) == .english)
    precondition(TranslationTarget.english.suggestedTarget(englishUI: englishUI) == .simplified)
    for language in [TranslationTarget.japanese, .korean, .french, .german, .spanish] {
      precondition(language.suggestedTarget(englishUI: englishUI) == (englishUI ? .english : .simplified))
    }
  }
  var observed: [TranslationTarget] = []
  func pendingPanel() -> ResultOverlay {
    let p = ResultOverlay(host: host, canvas: canvas, image: page, qr: false) { request, mode, _ in
      precondition(mode == .translate)
      observed.append(request.target)
      return request.target.title
    }
    p.job?.cancel()
    return p
  }
  let interfaceTarget: TranslationTarget = UILanguage.english ? .english : .simplified
  var oldProfile = cfg
  oldProfile.target = .traditional
  try oldProfile.persist()
  let oldData = defaults.data(forKey: AIConfiguration.storage)
  for (text, expected) in [("こんにちは", interfaceTarget), (english, TranslationTarget.simplified)] {
    let p = pendingPanel()
    let ai = p.ai!
    p.show(text, qr: false)
    precondition(ai.target == expected && observed.isEmpty)
    press(ai, 2)
    await ai.job?.value
    precondition(observed == [expected] && ai.displayedTarget == expected)
    precondition(defaults.data(forKey: AIConfiguration.storage) == oldData)
    p.dismiss()
    observed.removeAll()
  }
  try cfg.persist()
  print("PASS no setup: Japanese follows UI, English translates to Simplified Chinese; legacy profile untouched")
  for abandon in [true, false] {
    let p = pendingPanel()
    let ai = p.ai!
    press(ai, 2)
    p.updateProgress(.preview(english))
    precondition(ai.job == nil && observed.isEmpty && !ai.modes.isEnabled(forSegment: 1))
    if abandon { p.cancelOperation(nil) }
    p.show(chinese, qr: false)
    await ai.job?.value
    precondition(observed == (abandon ? [] : [.english]))
    if abandon { precondition(p.output.string == chinese) }
    else { precondition(ai.target == .english && ai.displayedTarget == .english) }
    p.dismiss()
  }
  print("PASS early click waits for final OCR, Esc cancels pending intent, Chinese auto-translates to English once")
  observed.removeAll()
  let manual = pendingPanel()
  let mb = manual.ai!
  let preselected = languageMenu(mb, 1)!
  preselected.selectItem(at: choices.firstIndex(of: .german)!)
  precondition(preselected.sendAction(preselected.action, to: preselected.target))
  manual.show(english, qr: false)
  precondition(mb.target == .german && observed.isEmpty)
  press(mb, 2)
  await mb.job?.value
  precondition(observed == [.german])
  mb.language.selectItem(at: choices.firstIndex(of: .english)!)
  precondition(mb.language.sendAction(mb.language.action, to: mb.language.target))
  precondition(mb.apply.isHidden && !manual.copyButton.isEnabled && manual.title.stringValue == L("ai.sameLanguage"))
  press(mb, 2)
  precondition(mb.job == nil && observed == [.german])
  manual.dismiss()
  observed.removeAll()
  for uncertain in [mixed, "OK", "123.00", ""] {
    let p = pendingPanel()
    let ai = p.ai!
    p.show(uncertain, qr: false)
    press(ai, 2)
    precondition(ai.target == nil && ai.job == nil && observed.isEmpty)
    precondition(ai.language.titleOfSelectedItem == L("ai.chooseTarget") && ai.apply.isHidden)
    precondition(!p.copyButton.isEnabled && p.title.stringValue == L("ai.chooseHint"))
    if uncertain == mixed { try snapshot("choose-target", view: p.title.superview!) }
    ai.language.selectItem(at: choices.firstIndex(of: .japanese)!)
    precondition(ai.language.sendAction(ai.language.action, to: ai.language.target))
    precondition(ai.job == nil && !ai.apply.isHidden && observed.isEmpty)
    p.dismiss()
  }
  precondition(AIConfiguration.load() == cfg)
  print("PASS mixed/unknown/no text wait for choice, same-language blocked, explicit target wins without saving")
  var sources = [TranslationTarget?]()
  let sample = prepare { input, _, _ in
    sources.append(input.source)
    return input.target == .english ? english : chinese
  }
  sample.show(UILanguage.english ? chinese : english, qr: false)
  let sampleBar = sample.ai!
  let view = sample.title.superview!
  try snapshot("source", view: view)
  press(sampleBar, 2)
  try snapshot("loading", view: view)
  await sampleBar.job?.value
  precondition(sample.title.isHidden && sampleBar.displayedTarget == interfaceTarget)
  precondition(sampleBar.translationRow.frame.minY > sample.output.enclosingScrollView!.frame.maxY)
  let detectedLanguage: TranslationTarget = UILanguage.english ? .simplified : .english
  precondition(sampleBar.detected == detectedLanguage && sampleBar.sourceMenu.titleOfSelectedItem!.contains(detectedLanguage.title))
  try snapshot("translation", view: view)
  func changeSource(_ value: TranslationTarget?) {
    let index = value.map { choices.firstIndex(of: $0)! + 1 } ?? 0
    let menu = sampleBar.sourceMenu
    menu.selectItem(at: index)
    precondition(menu.sendAction(menu.action, to: menu.target))
    precondition(sampleBar.source == value && sampleBar.job == nil)
  }
  changeSource(detectedLanguage)
  precondition(sampleBar.apply.isHidden && sources == [nil])
  changeSource(nil)
  precondition(sampleBar.apply.isHidden && sources == [nil])
  changeSource(.french)
  precondition(!sampleBar.apply.isHidden && sources == [nil] && !sample.title.isHidden)
  precondition(!sample.copyButton.isEnabled)
  sampleBar.apply.performClick(nil)
  precondition(!sampleBar.sourceMenu.isEnabled)
  await sampleBar.job?.value
  changeSource(nil)
  precondition(sampleBar.apply.isHidden && sources == [nil, .french])
  precondition(sample.copyButton.isEnabled)
  changeSource(.french)
  precondition(sampleBar.apply.isHidden && sources.count == 2)
  changeSource(nil)
  print("PASS local source detection and manual source override, pair cache, no request on menu changes")
  sampleBar.language.selectItem(at: choices.firstIndex(of: .japanese)!)
  precondition(sampleBar.language.sendAction(sampleBar.language.action, to: sampleBar.language.target))
  precondition(sampleBar.job == nil && sampleBar.displayedTarget == interfaceTarget && !sample.title.isHidden)
  sample.copyText = { _ in fatalError("Cannot copy stale translation") }
  precondition(!sample.copyButton.isEnabled && !sample.output.isSelectable && sample.performKeyEquivalent(with: copy))
  sample.copyAll()
  precondition(sample.superview != nil && sources.count == 2)
  try snapshot("changed", view: view)
  sampleBar.language.selectItem(at: choices.firstIndex(of: interfaceTarget)!)
  precondition(sampleBar.language.sendAction(sampleBar.language.action, to: sampleBar.language.target))
  precondition(sample.copyButton.isEnabled && sample.output.isSelectable && sample.title.isHidden && sources.count == 2)
  sample.dismiss()
  print("PASS pending language blocks stale copy and restores cached translation without a new request")
  print("PASS all 8 targets, wire language tags, cache isolation, no auto-send, per-capture target and compact layout")
  for failure: Error in [AIError.timeout, AIError.server, URLError(.notConnectedToInternet)] {
    var attempts = 0
    let backup = prepare { _,_,_ in attempts += 1; throw failure }
    let controls = backup.ai!
    press(controls, 1)
    await controls.job?.value
    precondition(attempts == 1 && controls.operation == nil && controls.methods.selectedSegment == 0)
    precondition(backup.copyButton.isEnabled && backup.output.string == localFixture && !backup.title.isHidden)
    try snapshot("recovered", view: backup.title.superview!)
    press(controls, 2)
    await controls.job?.value
    precondition(controls.operation == .translate && !backup.copyButton.isEnabled && attempts == 2)
    backup.dismiss()
  }
  print("PASS manual OCR recovery: transient failures restore local text once, no substitute for translation")
  var lateCalls = 0
  let lateLocal = ResultOverlay(host: host, canvas: canvas, image: page, qr: false) { _,_,_ in
    lateCalls += 1
    throw URLError(.networkConnectionLost)
  }
  lateLocal.job?.cancel()
  let lateControls = lateLocal.ai!
  press(lateControls, 1)
  await lateControls.job?.value
  precondition(lateControls.operation == nil && !lateLocal.copyButton.isEnabled)
  lateLocal.show(localFixture, qr: false)
  precondition(lateLocal.copyButton.isEnabled && lateLocal.output.string == localFixture && lateCalls == 1)
  lateLocal.dismiss()
  print("PASS late local result after manual OCR network failure, one attempt")
  var calls = 0
  let switching = prepare { _, op, _ in
    calls += 1
    if calls == 1 { throw AIError.auth }
    return op == .ocr ? "OCR" : "Translation"
  }
  let modes = switching.ai!
  press(modes, 1)
  await modes.job?.value
  precondition(!switching.copyButton.isEnabled && switching.output.string == AIError.auth.message)
  precondition(!switching.title.isHidden && switching.title.stringValue == L("ai.ocrFailed"))
  try snapshot("error")
  press(modes, 0)
  precondition(switching.output.string == localFixture && switching.title.isHidden)
  for i in [1, 2, 1, 2] {
    press(modes, i)
    await modes.job?.value
    precondition(switching.output.string == (i == 1 ? "OCR" : "Translation"))
  }
  precondition(calls == 3)
  switching.dismiss()
  for dismiss in [false, true] {
    let late = prepare { _,_,_ in
      try? await Task.sleep(nanoseconds: 50_000_000)
      return "late"
    }
    press(late.ai!, 2)
    let task = late.ai!.job
    await Task.yield()
    if dismiss { late.dismiss() } else { late.cancelOperation(nil) }
    await task?.value
    precondition(late.ai?.job == nil && late.output.string != "late")
    if !dismiss { precondition(late.output.string == localFixture); late.dismiss() }
  }
  var deniedReads = 0
  let deniedPanel = prepare { _,_,_ in deniedReads += 1; throw AIError.accessRequired }
  press(deniedPanel.ai!, 2)
  await deniedPanel.ai?.job?.value
  precondition(deniedPanel.output.string == AIError.accessRequired.message && !deniedPanel.copyButton.isEnabled)
  press(deniedPanel.ai!, 0)
  precondition(deniedReads == 1 && deniedPanel.copyButton.isEnabled && deniedPanel.output.string == localFixture)
  deniedPanel.dismiss()
  print("PASS Keychain refusal: no automatic retry, local result retained and copy enabled")
  let stale = prepare { _,_,_ in fatalError("Must not send to changed destination") }
  var other = cfg
  other.base = "https://other.invalid/v1"
  try other.persist()
  press(stale.ai!, 1)
  precondition(stale.ai?.job == nil && stale.output.string == AIError.disabled.message)
  cfg.enabled = false
  try cfg.persist()
  press(stale.ai!, 2)
  precondition(stale.ai?.job == nil && !stale.copyButton.isEnabled)
  stale.dismiss()
  print("PASS retry, separate OCR/translation cache, cancel, dismiss, stale config, disable, QR isolation")
  if ProcessInfo.processInfo.environment["SNIPWEAVE_TEST_VAULT"] == "1" {
    try await testAIKeySession(page)
    let vault = AIKeychain(service: "studio.h8848.snipweave.Tests." + UUID().uuidString)
    defer { try? vault.remove() }
    precondition(try! !vault.containsKey(for: cfg.provider))
    try vault.write("dummy-A", for: cfg)
    precondition(try! vault.containsKey(for: cfg.provider))
    let key = try vault.read(for: cfg)
    precondition(key == "dummy-A")
    try vault.write("dummy-B", for: cfg)
    let newKey = try vault.read(for: cfg)
    precondition(newKey == "dummy-B")
    cfg.base = "https://other.invalid/v1"
    expectAIError(.missingKey) { try vault.read(for: cfg) }
    precondition(!String(decoding: defaults.data(forKey: AIConfiguration.storage)!, as: UTF8.self).contains("dummy-"))
    let isolatedName = "studio.h8848.snipweave.Tests." + UUID().uuidString
    let isolated = UserDefaults(suiteName: isolatedName)!
    defer { isolated.removePersistentDomain(forName: isolatedName) }
    isolated.set("keep", forKey: "otherSetting")
    cfg.enabled = true
    cfg.target = .japanese
    try vault.remove()
    for original in AIProvider.allCases {
      let alt: AIProvider = original == .openAI ? .claude : .openAI
      let a = AIConfiguration(enabled: true, provider: original, base: original.base, model: "A", target: .japanese)
      let b = AIConfiguration(enabled: true, provider: alt, base: alt.base, model: "B", target: .german)
      let service = isolatedName + "." + original.rawValue
      let legacy = AIKeychain(service: service, original: original)
      defer { try? legacy.remove() }
      let oldBytes = try JSONEncoder().encode(a)
      isolated.set(oldBytes, forKey: AIConfiguration.storage)
      try legacy.write("fixture-A", for: a)
      precondition(AIConfiguration.load(isolated) == a && AIProfiles.load(isolated).original == original)
      precondition(isolated.data(forKey: AIConfiguration.storage) == oldBytes)
      expectAIError(.missingKey) { try legacy.read(for: b) }
      try legacy.write("fixture-B", for: b)
      try b.persist(isolated)
      let reloaded = AIProfiles.load(isolated)
      let restarted = AIKeychain(service: service, original: reloaded.original)
      precondition(AIConfiguration.load(isolated) == b && reloaded.saved(for: original).target == a.target)
      precondition(try! restarted.read(for: a) == "fixture-A")
      precondition(try! restarted.read(for: b) == "fixture-B")
      var off = b
      off.enabled = false
      try off.persist(isolated)
      precondition(!AIConfiguration.load(isolated).enabled)
      try a.persist(isolated)
      precondition(AIConfiguration.load(isolated) == a && AIProfiles.load(isolated).saved(for: alt).model == "B")
      precondition(!String(decoding: isolated.data(forKey: AIConfiguration.storage)!, as: UTF8.self).contains("fixture-"))
      try restarted.clearConfiguration(isolated)
      for provider in AIProvider.allCases { precondition(try! !restarted.containsKey(for: provider)) }
      precondition(isolated.object(forKey: AIConfiguration.storage) == nil)
    }
    print("PASS Build 38 migration in both directions, isolated credentials, restart, disable, activate, clear both")
    try cfg.persist(isolated)
    try vault.clearConfiguration(isolated)
    precondition(try! !vault.containsKey(for: cfg.provider))
    precondition(isolated.object(forKey: AIConfiguration.storage) == nil)
    precondition(AIConfiguration.load(isolated) == AIConfiguration())
    precondition(isolated.string(forKey: "otherSetting") == "keep")
    print("PASS AI reset: local key removed, defaults restored, other settings preserved")
    print("PASS isolated Keychain add, update, endpoint binding, delete, no key in defaults")
  }
}

private final class ReadCount: @unchecked Sendable {
  private let lock = NSLock()
  private var reads = 0
  func increment() { lock.withLock { reads += 1 } }
  var value: Int { lock.withLock { reads } }
}

@MainActor private func testAIKeySession(_ image: CGImage) async throws {
  let name = "studio.h8848.snipweave.Tests." + UUID().uuidString
  let vault = AIKeychain(service: name, original: .openAI)
  let db = UserDefaults(suiteName: name)!
  let count = ReadCount()
  let cache = AIKeySession { store, config, access in
    count.increment()
    precondition(access == .silent)
    return try store.read(for: config, access: access)
  }
  defer {
    cache.invalidate()
    AIKeySession.shared.invalidate()
    try? vault.remove()
    db.removePersistentDomain(forName: name)
  }
  let base = AIConfiguration(enabled: true, base: "https://stub.invalid/v1", model: "model")
  try vault.save(base, input: "not-a-key", defaults: db)
  var edited = base
  edited.target = .french
  edited.model = "changed"
  try vault.save(edited, input: "", defaults: db)
  precondition(AIConfiguration.load(db) == edited)
  let changed = edited
  async let a = cache.credential(for: base, vault: vault)
  async let b = cache.credential(for: changed, vault: vault)
  let pair = try await (a, b)
  precondition(pair.0 == "not-a-key" && pair.1 == pair.0 && count.value == 1)
  _ = try await cache.credential(for: changed, vault: vault)
  precondition(count.value == 1)
  print("PASS concurrent and sequential requests share one authorized read for the same endpoint")
  var moved = base
  moved.base = "https://elsewhere.invalid/v1"
  expectAIError(.missingKey) { try vault.save(moved, input: "", defaults: db) }
  do {
    _ = try await cache.credential(for: moved, vault: vault)
    preconditionFailure("Cross-endpoint key reuse")
  } catch { precondition(error as? AIError == .missingKey) }
  let alternate = AIConfiguration(enabled: true, provider: .claude, base: base.base, model: "model")
  try vault.save(alternate, input: "other-key", defaults: db)
  let alternateValue = try await cache.credential(for: alternate, vault: vault)
  precondition(alternateValue == "other-key")
  cache.reject(alternate, vault: vault)
  let before = count.value
  _ = try await cache.credential(for: alternate, vault: vault)
  precondition(count.value == before + 1)
  cache.invalidate()
  try vault.save(alternate, input: "replacement", defaults: db)
  let replaced = try await cache.credential(for: alternate, vault: vault)
  precondition(replaced == "replacement")
  let fast = AIKeySession(lifetime: .milliseconds(25)) { store, config, access in
    count.increment()
    precondition(access == .silent)
    return try store.read(for: config, access: access)
  }
  let start = count.value
  _ = try await fast.credential(for: base, vault: vault)
  try await Task.sleep(for: .milliseconds(80))
  _ = try await fast.credential(for: base, vault: vault)
  precondition(count.value == start + 2)
  fast.invalidate()
  let denial = AIKeySession { store, config, access in
    count.increment()
    guard access == .settings else { throw AIError.keychain }
    return try store.read(for: config, access: .silent)
  }
  let prior = count.value
  do {
    _ = try await denial.credential(for: base, vault: vault)
    preconditionFailure("Expected denied key")
  } catch { precondition(error as? AIError == .accessRequired && count.value == prior + 1) }
  precondition(denial.needsAccess(base) && !denial.needsAccess(alternate))
  try await denial.authorizeInSettings(base, vault: vault)
  precondition(!denial.needsAccess(base) && count.value == prior + 2)
  let cached = try await denial.credential(for: base, vault: vault)
  precondition(cached == "not-a-key" && count.value == prior + 2)
  denial.invalidate()
  do {
    _ = try await denial.credential(for: base, vault: vault)
    preconditionFailure("Capture must stay silent after invalidation")
  } catch { precondition(error as? AIError == .accessRequired && count.value == prior + 3) }
  denial.clearAccessState()
  precondition(!denial.needsAccess(base))
  print("PASS Settings-only authorization, scoped recovery, reuse and silent capture after invalidation")
  print("PASS binding, provider isolation, replacement, auth rejection, expiry and no retry after denial")
  for op in [AIOperation.probe, .ocr, .translate] {
    let options = URLSessionConfiguration.ephemeral
    options.protocolClasses = [AIFixture.self]
    let client = AIClient(vault: vault, session: URLSession(configuration: options))
    let answer = try await client.run(base, operation: op, image: op == .probe ? nil : image)
    precondition(answer == "transcribed")
  }
  try vault.clearConfiguration(db)
  do {
    _ = try await AIKeySession.shared.credential(for: base, vault: vault)
    preconditionFailure("Deleted item reused")
  } catch { precondition(error as? AIError == .missingKey) }
  print("PASS isolated Keychain with mock API: connection probe, OCR, translation, removal")
}
