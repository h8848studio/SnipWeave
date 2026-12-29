import AppKit

extension AIOverlayFixture {
  func smartCopy() async throws {
    precondition(!AIConfiguration.load().enabled)
    let local = ResultOverlay(host: host, canvas: canvas, image: page, qr: false)
    precondition(local.ai == nil)
    local.job?.cancel()
    local.show("Local text", qr: false)
    var writes = [String]()
    local.copyText = { writes.append($0); return true }
    local.output.setSelectedRange(NSRange(location: 0, length: 5))
    precondition(local.output.performKeyEquivalent(with: copy))
    precondition(writes == ["Local"] && local.superview != nil)
    local.output.setSelectedRange(NSRange(location: 0, length: 0))
    precondition(local.performKeyEquivalent(with: copy))
    precondition(writes == ["Local", "Local text"] && local.superview == nil)
    print("PASS smart copy: selection stays open, unselected Cmd+C copies all and closes")
    let cfg = initialConfiguration
    try cfg.persist()
    let qr = ResultOverlay(host: host, canvas: canvas, image: page, qr: true)
    precondition(qr.ai == nil)
    qr.dismiss()
  }

  func providerPanels() async throws {
    var cfg = initialConfiguration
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
  }

  func ocrProgress() async throws {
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
  }

  func priorityOCR() async throws {
    var cfg = configuration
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
  }
}
