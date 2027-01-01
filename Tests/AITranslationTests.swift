import AppKit

extension AIOverlayFixture {
  private var english: String { "The bookshop will open at 11 a.m. this Saturday, an hour later than usual. The café upstairs will still open at 9.\n\nIf you’re coming for the reading group, please use the side entrance on Oak Street. We’ll meet by the window on the second floor.\n\nSee you on Saturday!" }
  private var chinese: String { "这周六，书店会比平时晚一小时开门，上午 11 点开始营业。楼上的咖啡馆还是早上 9 点开门。\n\n来参加读书会的朋友，请从橡树街的侧门进。我们在二楼靠窗的位置见。\n\n周六见！" }

  func targetPicker() async throws {
    let cfg = configuration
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
  }

  func compactLayout() async throws {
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
  }

  func languageIntent() async throws {
    let cfg = configuration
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
  }

  func sourceCache() async throws {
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
  }
}
