import AppKit

@MainActor func testAIOverlay(_ host: NSView, _ canvas: Canvas, _ page: CGImage) async throws {
  precondition(Bundle.main.bundleIdentifier == "studio.h8848.snipweave.Tests")
  let defaults = UserDefaults.standard
  let old = defaults.object(forKey: AIConfiguration.storage)
  defer { defaults.set(old, forKey: AIConfiguration.storage) }
  let fixture = AIOverlayFixture(host: host, canvas: canvas, page: page)
  var scenarios: [(String, @MainActor () async throws -> Void)] = [
    ("copy", fixture.smartCopy),
    ("providers", fixture.providerPanels),
    ("progress", fixture.ocrProgress),
    ("priority", fixture.priorityOCR),
    ("targets", fixture.targetPicker),
    ("compact", fixture.compactLayout),
    ("language", fixture.languageIntent),
    ("source", fixture.sourceCache),
    ("fallback", fixture.networkFallback),
    ("retry", fixture.retryAndCache),
    ("cancel", fixture.cancellation),
    ("denied", fixture.deniedAccess),
    ("stale", fixture.staleConfiguration)
  ]
  if ProcessInfo.processInfo.environment["SNIPWEAVE_TEST_VAULT"] == "1" {
    scenarios.append(("vault", fixture.keychain))
  }

  // Direct test binary only: --local-test --ai-scenario source
  if let i = CommandLine.arguments.firstIndex(of: "--ai-scenario") {
    guard let name = CommandLine.arguments.dropFirst(i + 1).first,
          let match = scenarios.first(where: { $0.0 == name }) else {
      print("Available AI scenarios:", scenarios.map { $0.0 }.joined(separator: ", "))
      enum ScenarioError: Error { case unknownOrDisabledScenario }
      throw ScenarioError.unknownOrDisabledScenario
    }
    scenarios = [match]
  }
  let previousApp = NSApp.appearance
  let previousWindow = host.window?.appearance
  defer {
    NSApp.appearance = previousApp
    host.window?.appearance = previousWindow
  }
  if let appearance = ProcessInfo.processInfo.environment["SNIPWEAVE_PANEL_APPEARANCE"] {
    NSApp.appearance = NSAppearance(named: appearance == "light" ? .aqua : .darkAqua)
    host.window?.appearance = NSApp.appearance
  }
  for (name, run) in scenarios {
    print("RUN AI scenario:", name)
    defaults.removeObject(forKey: AIConfiguration.storage)
    // Rebuild the saved pair instead of inheriting a previous panel's settings.
    if name != "copy" {
      try fixture.initialConfiguration.persist()
      if name != "providers" { try fixture.configuration.persist() }
    }
    try await run()
    print("PASS AI scenario:", name)
    if scenarios.count > 1 && name == "stale" {
      print("PASS retry, separate OCR/translation cache, cancel, dismiss, stale config, disable, QR isolation")
    }
    if scenarios.count > 1 && name == "source" {
      print("PASS all 8 targets, wire language tags, cache isolation, no auto-send, per-capture target and compact layout")
    }
  }
}
