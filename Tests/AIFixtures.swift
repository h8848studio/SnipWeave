import AppKit

func expectAIError<T>(_ expected: AIError, _ operation: () throws -> T) {
  do {
    _ = try operation()
    preconditionFailure("Unexpected success \(expected)")
  } catch { precondition(error as? AIError == expected) }
}

// Every URL is intercepted locally. No real API endpoint or credential is used.
final class AIFixture: URLProtocol {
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

@MainActor struct AIOverlayFixture {
  let host: NSView
  let canvas: Canvas
  let page: CGImage
  let defaults = UserDefaults.standard
  let choices = TranslationTarget.allCases
  var interfaceTarget: TranslationTarget { UILanguage.english ? .english : .simplified }
  var copy: NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0,
      windowNumber: host.window!.windowNumber, context: nil, characters: "c", charactersIgnoringModifiers: "c",
      isARepeat: false, keyCode: 8)!
  }

  let initialConfiguration = AIConfiguration(enabled: true, base: "https://stub.invalid/v1", model: "fixture")

  // The previous suite left Claude active after visiting both providers.
  var configuration: AIConfiguration {
    var cfg = initialConfiguration
    cfg.provider = .claude
    return cfg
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
}
