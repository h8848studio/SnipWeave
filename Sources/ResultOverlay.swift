import AppKit

// Stay inside the editor so a result cannot be hidden behind a screen-level window.
private final class ReadingSurface: NSView {
  override func draw(_ dirtyRect: NSRect) {
    PanelStyle.background.withAlphaComponent(1).setFill()
    dirtyRect.fill()
  }
}

final class ResultOverlay: NSView {
  weak var canvas: Canvas?
  private(set) var ai: AIControls?
  let output = LocalTextView()
  let title = NSTextField(labelWithString: L("scan.started"))
  let copyButton = NSButton()
  var copyText: (String) -> Bool = LocalClipboard.put
  let rawButton = NSButton()
  private let spinner = NSProgressIndicator()
  private let sc = NSScrollView()
  // Vision can finish while an AI result is visible. Keep its data off the active view.
  private var localStatus: String? = L("scan.started")
  private var localText = ""
  private var localRaw: String?
  private(set) var localCopyable = false

  @objc func toggleRaw() { showLocal() }

  func showLocal() {
    guard ai?.operation == nil else { return }
    let value = rawButton.state == .on ? localRaw ?? localText : localText
    let status = ai?.localNotice ?? localStatus
    display(status ?? L("ai.local"), value, copyable: localCopyable, showStatus: status != nil)
  }

  func display(_ heading: String, _ text: String, copyable: Bool,
               busy: Bool = false, showStatus: Bool = false) {
    title.stringValue = heading
    rawButton.isHidden = ai?.operation != nil || localRaw == nil
    copyButton.isEnabled = copyable
    if !copyable { output.setSelectedRange(NSRange(location: 0, length: 0)) }
    output.isSelectable = copyable
    if let ai {
      title.frame.origin.y = ai.contentTop - 34
      spinner.frame.origin.y = title.frame.midY - 8
      // The selected control identifies the result. Only status messages need a row.
      title.isHidden = copyable && !busy && !showStatus
      title.textColor = ai.operation != nil && !copyable && !busy && !showStatus ? .systemRed : .secondaryLabelColor
      if busy {
        spinner.startAnimation(nil)
        title.stringValue = text
        title.frame.origin.x = ai.contentLeft + 22
      } else {
        spinner.stopAnimation(nil)
        title.frame.origin.x = ai.contentLeft - 2
      }
      title.frame.size.width = ai.groupFrame.maxX - PanelStyle.groupInset - title.frame.minX
      title.toolTip = title.isHidden ? nil : title.stringValue
      sc.isHidden = busy
      let top = title.isHidden ? ai.contentTop - 10 : title.frame.minY - 6
      sc.frame.size.height = max(1, top - sc.frame.minY)
      output.minSize = NSSize(width: 0, height: sc.contentSize.height)
      output.setAccessibilityLabel(heading)
    } else {
      title.frame.size.width = (title.superview?.bounds.width ?? 560) - (rawButton.isHidden ? 40 : 170)
    }
    guard output.string != text else { return }
    output.string = text
    if ai != nil, !text.isEmpty {
      let style = NSMutableParagraphStyle()
      style.lineSpacing = 5
      output.textStorage?.addAttribute(.paragraphStyle, value: style,
                                       range: NSRange(location: 0, length: (text as NSString).length))
    }
    output.sizeToFit()
    output.scrollToBeginningOfDocument(nil)
  }
  var job: Task<Void, Never>?
  private var fallback: Task<Void, Never>?
  private var deadline: Task<Void, Never>?
  private(set) var finished = false
  private var hasPreview = false

  func updateProgress(_ progress: Recognition.Progress) {
    // A progress callback may already be queued on the main actor when OCR is cancelled.
    guard !finished, !Task.isCancelled else { return }
    switch progress {
    case let .scanning(index, total):
      localStatus = L("scan.reading") + (total > 1 ? "  (\(index)/\(total))" : "")
      showLocal()
    case let .preview(text):
      guard !text.isEmpty else { return }
      hasPreview = true
      fallback?.cancel()
      show(text, qr: false, checking: true)
      deadline?.cancel()
      deadline = Task { [weak self] in
        do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
        self?.finish("", qr: false, error: NSURLErrorTimedOut)
      }
    }
  }

  private func stopScanning() {
    finished = true
    job?.cancel()
    fallback?.cancel()
    deadline?.cancel()
  }

  private func finish(_ text: String, qr: Bool, raw: String? = nil, error: Int? = nil) {
    guard !finished else { return }
    stopScanning()
    if hasPreview && text.isEmpty {
      localStatus = L("scan.incomplete")
      ai?.updateSource("")
      showLocal()
      return
    }
    if error == NSURLErrorTimedOut {
      localStatus = L("scan.timeout")
      localText = L("scan.smaller")
      ai?.updateSource("")
      showLocal()
      return
    }
    show(text, qr: qr, errorCode: error, raw: raw)
  }
  override var acceptsFirstResponder: Bool { true }
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    if e.keyCode == 8, e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command {
      output.copy(nil)
      return true
    }
    return super.performKeyEquivalent(with: e)
  }
  override func keyDown(with e: NSEvent) {
    if e.keyCode == 53 { cancelOperation(nil) } else if e.keyCode == 36 && copyButton.isEnabled { copyAll() }
  }
  override func cancelOperation(_ sender: Any?) {
    if ai?.operation != nil { ai?.returnToLocal() } else { dismiss() }
  }
  override func mouseDown(with event: NSEvent) {}
  override func scrollWheel(with event: NSEvent) {}
  @objc func dismiss() {
    ai?.cancel()
    stopScanning()
    window?.makeFirstResponder(canvas)
    removeFromSuperview()
  }
  @objc func copyAll() {
    guard copyButton.isEnabled else { return }
    if copyText(output.string) {
      dismiss()
      app.cancel()
    } else {
      display(L("clipboard.writeFailed"), output.string, copyable: true, showStatus: true)
    }
  }
  init(host: NSView, canvas: Canvas, image: CGImage, qr: Bool,
       runAI: @escaping AIControls.Run = { try await AIClient().run($0, operation: $1, image: $2) }) {
    self.canvas = canvas
    super.init(frame: host.bounds)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.withAlphaComponent(0.4).cgColor
    let w = min(560, bounds.width - 36)
    let h = min(420, bounds.height - 36)
    let rect = NSRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    let panel: NSView
    if !qr, let config = try? AIConfiguration.load().validated(), config.enabled {
      panel = ReadingSurface(frame: rect)
      ai = AIControls(owner: self, panel: panel, image: image, config: config, run: runAI)
    } else {
      let glass = NSVisualEffectView(frame: rect)
      glass.material = .popover
      glass.state = .active
      glass.blendingMode = .withinWindow
      panel = glass
    }
    panel.wantsLayer = true
    panel.layer?.cornerRadius = 16
    panel.layer?.masksToBounds = true
    addSubview(panel)
    if ai != nil {
      title.font = .systemFont(ofSize: NSFont.systemFontSize)
      title.textColor = .secondaryLabelColor
      spinner.style = .spinning
      spinner.controlSize = .small
      spinner.isDisplayedWhenStopped = false
      panel.addSubview(spinner)
      sc.drawsBackground = false
      output.drawsBackground = false
    } else {
      title.font = .boldSystemFont(ofSize: 15)
    }
    let textLeft: CGFloat = ai.map { $0.contentLeft - 2 } ?? 20
    title.lineBreakMode = .byTruncatingTail
    title.frame = NSRect(x: textLeft, y: ai.map { $0.contentTop - 34 } ?? (h - 42), width: w - 2 * textLeft, height: 24)
    panel.addSubview(title)
    spinner.frame = NSRect(x: textLeft, y: title.frame.midY - 8, width: 16, height: 16)
    let margin = ai.map { $0.contentLeft - 5 } ?? 18
    let bottom = ai.map { $0.groupFrame.minY + 8 } ?? 64
    sc.frame = NSRect(x: margin, y: bottom, width: w - 2 * margin,
                      height: max(1, ai == nil ? h - 119 : title.frame.minY - 6 - bottom))
    sc.hasVerticalScroller = true
    output.resultPanel = self
    output.frame = NSRect(origin: .zero, size: sc.contentSize)
    output.textContainer?.widthTracksTextView = true
    output.isVerticallyResizable = true
    output.autoresizingMask = [.width]
    output.minSize = NSSize(width: 0, height: sc.contentSize.height)
    output.maxSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    output.textContainer?.containerSize = NSSize(
      width: sc.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
    output.isEditable = false
    output.isSelectable = true
    output.isRichText = false
    output.isAutomaticLinkDetectionEnabled = false
    output.isAutomaticDataDetectionEnabled = false
    output.textContainerInset = ai == nil ? NSSize(width: 10, height: 10) : NSSize(width: 0, height: 4)
    output.font = .systemFont(ofSize: ai == nil ? 15 : NSFont.systemFontSize)
    sc.documentView = output
    panel.addSubview(sc)
    let back = NSButton(title: L("scan.edit"), target: self, action: #selector(dismiss))
    back.frame = NSRect(x: 12, y: 14, width: 100, height: 34)
    if ai != nil {
      back.bezelStyle = .rounded
      back.sizeToFit()
      back.frame.origin = NSPoint(x: PanelStyle.margin, y: 35 - back.frame.height / 2)
    }
    panel.addSubview(back)
    rawButton.setButtonType(.switch)
    rawButton.title = L("scan.original")
    if let ai {
      ai.addOriginalToggle(rawButton)
    } else {
      rawButton.frame = NSRect(x: w - 147, y: title.frame.minY, width: 137, height: 24)
      panel.addSubview(rawButton)
    }
    rawButton.target = self
    rawButton.action = #selector(toggleRaw)
    rawButton.isHidden = true
    copyButton.title = L("scan.copyExit")
    copyButton.toolTip = L("scan.copyHelp")
    copyButton.target = self
    copyButton.action = #selector(copyAll)
    copyButton.bezelStyle = .rounded
    copyButton.frame = NSRect(x: w - 155, y: 14, width: 142, height: 34)
    if ai != nil {
      copyButton.sizeToFit()
      copyButton.frame.origin = NSPoint(x: w - PanelStyle.margin - copyButton.frame.width,
                                        y: 35 - copyButton.frame.height / 2)
      copyButton.keyEquivalent = "\r"
    }
    copyButton.isEnabled = false
    panel.addSubview(copyButton)
    host.addSubview(self)
    window?.makeFirstResponder(self)
    ai?.startDefault()
    job = Task.detached(priority: .userInitiated) { [weak self] in
      do {
        let result = try await Recognition.results(image, qr: qr) { [weak self] event in
          await self?.updateProgress(event)
        }
        guard !Task.isCancelled else { return }
        await self?.finish(result.text, qr: qr, raw: result.raw)
      } catch {
        guard !Task.isCancelled else { return }
        await self?.finish("", qr: qr, error: (error as NSError).code)
      }
    }
    // Never race a partial crop against the full long-capture result.
    guard !qr else { return }
    if image.height <= 1800 && image.width <= 3000 {
      fallback = Task.detached(priority: .userInitiated) { [weak self] in
        do {
          try await Task.sleep(nanoseconds: 2_000_000_000)
          let lines = try await Recognition.rescan(image)
          guard !Task.isCancelled, !lines.isEmpty else { return }
          let raw = lines.map { $0.text }.joined(separator: "\n")
          let text = Recognition.joinFields(lines).map { Recognition.corrected($0.text) }.joined(separator: "\n")
          await self?.finishFallback(text, raw: raw)
        } catch { return }
      }
    }
    let seconds = UInt64(12 + image.height / 1800 * 5)
    deadline = Task { [weak self] in
      do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) } catch { return }
      self?.finish("", qr: false, error: NSURLErrorTimedOut)
    }
  }
  private func finishFallback(_ text: String, raw: String) {
    guard !hasPreview else { return }
    finish(text, qr: false, raw: raw)
  }

  func show(_ text: String, qr: Bool, errorCode: Int? = nil, raw: String? = nil, checking: Bool = false) {
    rawButton.state = .off
    localRaw = !qr && raw != text ? raw : nil
    localCopyable = !text.isEmpty && errorCode == nil
    if let errorCode {
      localStatus = L("scan.failed")
      localText = LF("scan.errorCode", errorCode)
    } else if text.isEmpty {
      localStatus = L(qr ? "scan.noQR" : "scan.noText")
      localText = qr ? "" : L("scan.zoomHint")
    } else {
      if checking { localStatus = L("scan.checking") }
      else if ai == nil { localStatus = L(qr ? "scan.qrTitle" : "scan.textTitle") }
      else { localStatus = nil }
      localText = text
    }
    if !checking { ai?.updateSource(localCopyable ? text : "") }
    showLocal()
  }
  required init?(coder: NSCoder) { fatalError() }
}
