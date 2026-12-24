import AppKit
import Vision

enum Recognition {
  // Overlap tiles so a line crossing a seam is recognized in full.
  static func read(_ image: CGImage, qr: Bool) throws -> String {
    var found: [String] = []
    var seen = Set<String>()
    let step = qr ? 1600 : 1800
    let margin = qr ? 500 : 160
    for top in stride(from: 0, to: image.height, by: step) {
      try Task.checkCancellation()
      try autoreleasepool {
        let start = max(0, top - margin)
        let end = min(image.height, top + step + margin)
        guard
          let part = image.cropping(
            to: CGRect(x: 0, y: start, width: image.width, height: end - start))
        else { return }
        let handler = VNImageRequestHandler(cgImage: part, orientation: .up, options: [:])
        if qr {
          let request = VNDetectBarcodesRequest()
          request.symbologies = [.qr, .microQR]
          try handler.perform([request])
          for r in request.results ?? [] {
            if let s = r.payloadStringValue, !s.isEmpty, seen.insert(s).inserted { found.append(s) }
          }
        } else {
          let request = VNRecognizeTextRequest()
          request.recognitionLevel = .accurate
          request.recognitionLanguages = ["zh-Hans", "en-US", "zh-Hant"]
          request.usesLanguageCorrection = true
          try handler.perform([request])
          for r in request.results ?? [] {
            let center = CGFloat(start) + (1 - r.boundingBox.midY) * CGFloat(part.height)
            if center >= CGFloat(top), center < CGFloat(top + step),
              let line = r.topCandidates(1).first
            {
              found.append(line.string)
            }
          }
        }
      }
    }
    return found.joined(separator: qr ? "\n\n" : "\n")
  }
}

// Stay inside the editor so a result cannot be hidden behind a screen-level window.
final class LocalTextView: NSTextView {
  override func copy(_ sender: Any?) {
    let range = selectedRange()
    if range.length > 0 { _ = LocalClipboard.put((string as NSString).substring(with: range)) }
  }
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    if e.modifierFlags.contains(.command) {
      if e.keyCode == 8 {
        copy(nil)
        return true
      }
      if e.keyCode == 0 {
        selectAll(nil)
        return true
      }
    }
    return super.performKeyEquivalent(with: e)
  }
}
final class ResultOverlay: NSView {
  weak var canvas: Canvas?
  let output = LocalTextView()
  let title = NSTextField(labelWithString: L("正在本机识别…"))
  let copyButton = NSButton()
  var job: Task<Void, Never>?
  override var acceptsFirstResponder: Bool { true }
  override func keyDown(with e: NSEvent) {
    if e.keyCode == 53 { dismiss() } else if e.keyCode == 36 && copyButton.isEnabled { copyAll() }
  }
  override func cancelOperation(_ sender: Any?) { dismiss() }
  override func mouseDown(with event: NSEvent) {}
  override func scrollWheel(with event: NSEvent) {}
  @objc func dismiss() {
    job?.cancel()
    window?.makeFirstResponder(canvas)
    removeFromSuperview()
  }
  @objc func copyAll() {
    guard copyButton.isEnabled else { return }
    if LocalClipboard.put(output.string) {
      dismiss()
      app.cancel()
    } else {
      title.stringValue = L("无法写入剪贴板")
    }
  }
  init(host: NSView, canvas: Canvas, image: CGImage, qr: Bool) {
    self.canvas = canvas
    super.init(frame: host.bounds)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.withAlphaComponent(0.4).cgColor
    let w = min(560, bounds.width - 36)
    let h = min(420, bounds.height - 36)
    let panel = NSVisualEffectView(
      frame: NSRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h))
    panel.material = .popover
    panel.state = .active
    panel.blendingMode = .withinWindow
    panel.wantsLayer = true
    panel.layer?.cornerRadius = 16
    panel.layer?.masksToBounds = true
    addSubview(panel)
    title.font = .boldSystemFont(ofSize: 15)
    title.frame = NSRect(x: 20, y: h - 42, width: w - 40, height: 24)
    panel.addSubview(title)
    let sc = NSScrollView(frame: NSRect(x: 18, y: 64, width: w - 36, height: h - 119))
    sc.hasVerticalScroller = true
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
    output.textContainerInset = NSSize(width: 10, height: 10)
    output.font = .systemFont(ofSize: 15)
    sc.documentView = output
    panel.addSubview(sc)
    let back = NSButton(title: L("返回编辑"), target: self, action: #selector(dismiss))
    back.frame = NSRect(x: 12, y: 14, width: 100, height: 34)
    panel.addSubview(back)
    copyButton.title = L("复制全部并退出")
    copyButton.target = self
    copyButton.action = #selector(copyAll)
    copyButton.bezelStyle = .rounded
    copyButton.frame = NSRect(x: w - 155, y: 14, width: 142, height: 34)
    copyButton.isEnabled = false
    panel.addSubview(copyButton)
    host.addSubview(self)
    window?.makeFirstResponder(self)
    job = Task.detached(priority: .userInitiated) { [weak self] in
      do {
        let text = try Recognition.read(image, qr: qr)
        guard !Task.isCancelled else { return }
        await self?.show(text, qr: qr)
      } catch {
        guard !Task.isCancelled else { return }
        await self?.show("", qr: qr, failed: true)
      }
    }
  }
  func show(_ text: String, qr: Bool, failed: Bool = false) {
    let kind = qr ? L("二维码") : L("文字")
    title.stringValue =
      failed ? L("识别失败，请缩小选区后重试") : (UILanguage.english
        ? (text.isEmpty ? "No " + kind.lowercased() + " found. Adjust the selection." : kind + " · On-device only")
        : (text.isEmpty ? "未识别到" + kind + "，请调整选区" : kind + "识别 · 仅在本机处理"))
    output.string = text
    output.sizeToFit()
    copyButton.isEnabled = !text.isEmpty
    output.scrollToBeginningOfDocument(nil)
  }
  required init?(coder: NSCoder) { fatalError() }
}
