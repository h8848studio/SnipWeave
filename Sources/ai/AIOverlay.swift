import AppKit

// Secondary click can preselect a language without first paying for the default one.
// A normal click on the segment must not open a menu instead of translating.
final class ReadingModes: NSSegmentedControl {
  weak var picker: LanguagePicker?
  func targetPicker(for event: NSEvent) -> LanguagePicker? {
    let point = convert(event.locationInWindow, from: nil)
    guard bounds.contains(point), point.x >= bounds.midX, isEnabled(forSegment: 1)
    else { return nil }
    return picker
  }
  override func rightMouseDown(with event: NSEvent) {
    targetPicker(for: event)?.present(from: self, rect: bounds.divided(atDistance: bounds.midX, from: .maxXEdge).slice)
  }
  override func mouseDown(with event: NSEvent) {
    if event.modifierFlags.contains(.control) { rightMouseDown(with: event) }
    else { super.mouseDown(with: event) }
  }
}

// One instance per rendered selection. Successful results live only as long as this panel.
@MainActor final class AIControls: NSView {
  typealias Run = AIRequestSession.Run
  private typealias ResultKey = AIRequestSession.ResultKey
  private let requests: AIRequestSession
  var job: Task<Void, Never>? { requests.job }
  private weak var owner: ResultOverlay?
  private let config: AIConfiguration
  private var displayed: ResultKey?
  private var effectiveSource: TranslationTarget? { source ?? detected }
  private var translationKey: ResultKey? {
    guard let target, target != effectiveSource else { return nil }
    return .translation(effectiveSource, target)
  }
  var displayedTarget: TranslationTarget? {
    if case let .translation(_, language) = displayed { return language }
    return nil
  }
  private(set) var source: TranslationTarget?
  private(set) var detected: TranslationTarget?
  private(set) var localNotice: String?
  private var lastOCRWasAI = false
  let sourceMenu = LanguagePicker(frame: .zero, pullsDown: false)
  let methods = NSSegmentedControl()
  let recognitionRow = NSView()
  let language = LanguagePicker(frame: .zero, pullsDown: false)
  private var explicitTarget: TranslationTarget?
  private var sourceReady = false
  private var awaitingDetection = false
  var target: TranslationTarget? {
    explicitTarget ?? effectiveSource?.suggestedTarget(englishUI: UILanguage.english)
  }
  private(set) var operation: AIOperation?
  let modes: NSSegmentedControl
  let translationRow = NSView()
  let apply = NSButton()
  let groupFrame: NSRect
  var contentTop: CGFloat { translationRow.frame.minY }
  var contentLeft: CGFloat { groupFrame.minX + PanelStyle.groupInset }

  init(owner: ResultOverlay, panel: NSView, image: CGImage, config: AIConfiguration, run: @escaping Run) {
    self.owner = owner
    self.requests = AIRequestSession(config: config, image: image, run: run)
    self.config = config
    let control = ReadingModes(frame: .zero)
    modes = control
    let margin = PanelStyle.margin
    let w = panel.bounds.width - 2 * margin
    let top = panel.bounds.height - margin - 26
    let bottom = 2 * margin + PanelStyle.spacing
    groupFrame = NSRect(x: margin, y: bottom, width: w, height: top - PanelStyle.spacing - bottom)
    super.init(frame: NSRect(x: margin, y: top, width: w, height: 28))
    let group = NSBox(frame: groupFrame)
    group.titlePosition = .noTitle
    panel.addSubview(group)
    control.frame = bounds
    control.segmentCount = 2
    control.trackingMode = .selectOne
    control.segmentDistribution = .fillEqually
    control.segmentStyle = .rounded
    for (i, key) in ["ai.textRecognition", "ai.translate"].enumerated() {
      control.setLabel(L(key), forSegment: i)
      control.setAlignment(.center, forSegment: i)
    }
    control.picker = language
    control.target = self
    control.action = #selector(selectMode(_:))
    addSubview(control)
    panel.addSubview(self)

    translationRow.frame = NSRect(x: contentLeft, y: groupFrame.maxY - 52,
                                  width: w - 2 * PanelStyle.groupInset, height: 52)
    recognitionRow.frame = translationRow.frame
    for row in [recognitionRow, translationRow] {
      let divider = NSBox(frame: NSRect(x: 0, y: 0, width: row.bounds.width, height: 1))
      divider.boxType = .separator
      row.addSubview(divider)
      panel.addSubview(row)
    }
    methods.segmentCount = 2
    methods.segmentDistribution = .fillEqually
    methods.trackingMode = .selectOne
    methods.segmentStyle = .rounded
    methods.setLabel(L("ai.local"), forSegment: 0)
    methods.setLabel(L("ai.ocr"), forSegment: 1)
    methods.setAccessibilityLabel(L("ai.method"))
    methods.target = self
    methods.action = #selector(selectMode(_:))
    methods.frame = NSRect(x: 0, y: 12, width: min(228, recognitionRow.bounds.width), height: 28)
    recognitionRow.addSubview(methods)

    sourceMenu.addItem(withTitle: L("ai.auto"))
    apply.title = L("ai.applyTranslation")
    apply.target = self
    apply.action = #selector(translate)
    apply.bezelStyle = .rounded
    apply.sizeToFit()
    apply.frame.origin = NSPoint(x: translationRow.bounds.width - apply.frame.width, y: (52 - apply.frame.height) / 2)
    translationRow.addSubview(apply)
    for choice in TranslationTarget.allCases {
      sourceMenu.addItem(withTitle: choice.title)
      language.addItem(withTitle: choice.title)
    }
    language.autoenablesItems = false
    language.addItem(withTitle: L("ai.chooseTarget"))
    language.lastItem?.isEnabled = false
    let space = max(2, apply.frame.minX - 36)
    let left = min(196, space * 0.54)
    sourceMenu.frame = NSRect(x: 0, y: 11, width: left, height: 30)
    let arrow = NSTextField(labelWithString: "→")
    arrow.alignment = .center
    arrow.textColor = .secondaryLabelColor
    arrow.frame = NSRect(x: left, y: 17, width: 28, height: 18)
    translationRow.addSubview(arrow)
    language.frame = NSRect(x: arrow.frame.maxX, y: 11, width: min(169, space - left), height: 30)
    for (menu, key) in [(sourceMenu, "ai.source"), (language, "ai.target")] {
      menu.identifier = NSUserInterfaceItemIdentifier(key)
      menu.setAccessibilityLabel(L(key))
      menu.target = self
      menu.action = #selector(changeLanguage(_:))
      translationRow.addSubview(menu)
    }
    updateButtons()
  }

  func addOriginalToggle(_ button: NSButton) {
    button.sizeToFit()
    button.frame.origin = NSPoint(x: recognitionRow.bounds.maxX - button.frame.width,
                                  y: methods.frame.midY - button.frame.height / 2)
    methods.frame.size.width = min(methods.frame.width, max(1, button.frame.minX - 12))
    recognitionRow.addSubview(button)
  }

  func updateSource(_ text: String) {
    sourceReady = true
    detected = SourceDetection.detect(text)
    sourceMenu.item(at: 0)?.title = detected.map { String(format: L("ai.detected"), $0.title) } ?? L("ai.auto")
    sourceMenu.synchronizeTitleAndSelectedItem()
    if awaitingDetection {
      awaitingDetection = false
      translate()
    } else {
      updateButtons()
    }
  }

  func startDefault() {
    if config.aiFirst { start(.ocr, automatic: true) }
  }

  required init?(coder: NSCoder) { fatalError() }

  // Language is local to this capture. Changing it never initiates a paid request.
  @objc private func changeLanguage(_ sender: NSPopUpButton) {
    let choices = TranslationTarget.allCases
    defer { updateButtons() }
    guard job == nil else { return }
    let index = sender.indexOfSelectedItem
    if sender === sourceMenu {
      guard index == 0 || choices.indices.contains(index - 1) else { return }
      source = index == 0 ? nil : choices[index - 1]
    } else {
      guard choices.indices.contains(index) else { return }
      explicitTarget = choices[index]
    }
    awaitingDetection = false
    owner?.window?.makeFirstResponder(owner)
    guard operation == .translate else { return }
    guard let translationKey else { promptForTarget(); return }
    if let text = requests[translationKey] {
      displayed = translationKey
      owner?.display(translationTitle, text, copyable: true)
    } else if let previous = displayed, case let .translation(from, to) = previous,
              let text = requests[previous] {
      let hint = String(format: L("ai.previousTranslation"), pairTitle(from, to))
      owner?.display(hint, text, copyable: false, showStatus: true)
    } else {
      owner?.display(translationTitle, "", copyable: false, showStatus: true)
    }
  }

  private func pairTitle(_ from: TranslationTarget?, _ to: TranslationTarget) -> String {
    (from?.title ?? L("ai.auto")) + " → " + to.title
  }
  private var translationTitle: String {
    target.map { pairTitle(effectiveSource, $0) } ?? L("ai.chooseTarget")
  }

  private func promptForTarget() {
    displayed = nil
    let hint = L(target == nil ? "ai.chooseHint" : "ai.sameLanguage")
    owner?.display(hint, "", copyable: false, showStatus: true)
  }

  private func updateButtons() {
    let translating = operation == .translate
    modes.selectedSegment = translating ? 1 : 0
    methods.selectedSegment = operation == .ocr ? 1 : 0
    modes.setEnabled(job == nil && !awaitingDetection, forSegment: 1)
    methods.setEnabled(job == nil, forSegment: 1)
    let hint = target.map { String(format: L("ai.translationHint"), $0.title) } ?? L("ai.chooseTarget")
    modes.setToolTip(hint, forSegment: 1)
    recognitionRow.isHidden = translating
    translationRow.isHidden = !translating
    sourceMenu.isEnabled = job == nil && !awaitingDetection
    sourceMenu.selectItem(at: source.flatMap { TranslationTarget.allCases.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
    sourceMenu.toolTip = sourceMenu.titleOfSelectedItem
    language.isEnabled = job == nil && !awaitingDetection
    let choices = TranslationTarget.allCases
    language.lastItem?.isHidden = target != nil
    language.selectItem(at: target.flatMap { choices.firstIndex(of: $0) } ?? choices.count)
    language.toolTip = language.titleOfSelectedItem
    apply.isHidden = !translating || job != nil || awaitingDetection || translationKey == nil || displayed == translationKey
  }

  func cancel() {
    awaitingDetection = false
    requests.cancel()
  }

  func returnToLocal() {
    cancel()
    operation = nil
    displayed = nil
    localNotice = nil
    lastOCRWasAI = false
    updateButtons()
    owner?.showLocal()
  }

  @objc private func selectMode(_ sender: NSSegmentedControl) {
    // Keyboard focus navigation must not submit a screenshot.
    if let event = NSApp.currentEvent, event.type == .keyDown, (123...126).contains(event.keyCode) {
      updateButtons()
      return
    }
    guard sender.selectedSegment >= 0 else { updateButtons(); return }
    if sender === modes {
      if sender.selectedSegment == 1 { translate() }
      else if operation == .translate {
        cancel()
        // Going back may restore a successful result, but must never issue another request.
        if lastOCRWasAI, requests[.ocr] != nil { start(.ocr) } else { returnToLocal() }
      }
    } else if sender.selectedSegment == 1 {
      start(.ocr)
    } else {
      owner?.window?.makeFirstResponder(owner)
      returnToLocal()
    }
  }

  @objc private func translate() { start(.translate) }

  private func start(_ mode: AIOperation, automatic: Bool = false) {
    guard job == nil, let owner, owner.superview != nil else { updateButtons(); return }
    owner.window?.makeFirstResponder(owner)
    operation = mode
    displayed = nil
    localNotice = nil
    if mode == .ocr { lastOCRWasAI = true }
    let heading = mode == .translate ? translationTitle : L("ai.ocr")
    defer { updateButtons() }
    let key: ResultKey
    if mode == .translate {
      // A click before Vision finishes is one pending intent, not a request.
      // Never infer the direction from a partial OCR preview.
      guard sourceReady else {
        awaitingDetection = true
        owner.display(heading, L("ai.detecting"), copyable: false, busy: true)
        return
      }
      guard let pair = translationKey else { promptForTarget(); return }
      key = pair
    } else {
      key = .ocr
    }
    if let text = requests[key] {
      displayed = key
      owner.display(heading, text, copyable: true)
      return
    }
    owner.display(heading, L(mode == .translate ? "ai.translating" : "ai.working"), copyable: false, busy: true)
    requests.start(mode, key: key, source: source) { [weak self] result in
      guard let self else { return }
      switch result {
      case let .success(text):
        displayed = key
        self.owner?.display(heading, text, copyable: true)
      case let .failure(error):
        fail(error, heading: heading, automatic: automatic)
      }
      updateButtons()
    }
  }

  private func fail(_ error: Error, heading: String, automatic: Bool) {
    let message = AIError.describe(error)
    // A failed manual enhancement should not displace usable local text.
    // Keep configuration errors actionable and never retry a paid request.
    let recoverable: Bool
    switch error {
    case is URLError, AIError.timeout, AIError.offline, AIError.server, AIError.limited:
      recoverable = true
    default:
      recoverable = false
    }
    if automatic || (operation == .ocr && recoverable && (!sourceReady || owner?.localCopyable == true)) {
      operation = nil
      lastOCRWasAI = false
      localNotice = String(format: L("ai.fallback"), message)
      owner?.showLocal()
    } else {
      owner?.display(operation == .ocr ? L("ai.ocrFailed") : heading, message, copyable: false)
    }
  }
}
