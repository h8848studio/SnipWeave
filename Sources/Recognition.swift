import AppKit
import Vision
import CoreML

private extension Character {
  var isHan: Bool { unicodeScalars.first?.properties.isIdeographic == true }
}

enum Recognition {
  // Avoid cold accelerator compilation where Vision offers a CPU backend.
  private static func preferCPU(_ request: VNRequest) {
    guard let stages = try? request.supportedComputeStageDevices else { return }
    for (stage, devices) in stages {
      for device in devices {
        if case .cpu = device { request.setComputeDevice(device, for: stage); break }
      }
    }
  }

  // Run once, off the UI thread, without accessing a screen or the clipboard.
  // A blank bitmap can skip the recognizer entirely, so draw real glyphs.
  static func warmUp() async {
    guard let c = CGContext(data: nil, width: 360, height: 88, bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
    c.setFillColor(gray: 1, alpha: 1)
    c.fill(CGRect(x: 0, y: 0, width: 360, height: 88))
    let sample = NSAttributedString(string: OCRRules.current.warmUp, attributes: [
      .font: CTFontCreateWithName("Helvetica" as CFString, 36, nil),
      .foregroundColor: CGColor(gray: 0, alpha: 1)
    ])
    c.textPosition = CGPoint(x: 18, y: 26)
    CTLineDraw(CTLineCreateWithAttributedString(sample), c)
    guard let bitmap = c.makeImage() else { return }
    _ = try? scan(bitmap, retry: false)
    _ = try? await rescan(bitmap)
  }

  struct Line {
    let text: String
    let box: CGRect
    var y: CGFloat { box.midY }
  }

  // Retry only a failed or empty tile. Keep coordinates in the original pixel
  // space so the overlap filter still assigns each line to exactly one tile.
  static func recognizeTile(_ tile: CGImage) throws -> [Line] {
    do {
      let lines = try scan(tile, retry: false)
      if !lines.isEmpty { return lines }
    } catch {
      try Task.checkCancellation()
      // Retry with system language detection instead of a fixed language list.
    }
    try Task.checkCancellation()
    return try scan(tile, retry: true)
  }

  static func scan(_ tile: CGImage, retry: Bool) throws -> [Line] {
    var source = tile
    var padding: CGFloat = 0
    var scale: CGFloat = 1
    if retry && tile.width <= 2000 && tile.height <= 1000 {
      let zoom = tile.height < 64 && tile.width <= 1000 ? 3 : 2
      let w = tile.width * zoom, h = tile.height * zoom
      if let c = CGContext(data: nil, width: w + 48, height: h + 48,
          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: w + 48, height: h + 48))
        c.interpolationQuality = .high
        c.draw(tile, in: CGRect(x: 24, y: 24, width: w, height: h))
        if let enlarged = c.makeImage() {
          source = enlarged
          padding = 24
          scale = CGFloat(zoom)
        }
      }
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    if retry {
      request.automaticallyDetectsLanguage = true
    } else {
      request.recognitionLanguages = ["zh-Hans", "en-US", "zh-Hant"]
    }
    request.usesLanguageCorrection = !retry
    preferCPU(request)
    try Task.checkCancellation()
    try VNImageRequestHandler(cgImage: source, orientation: .up, options: [:]).perform([request])
    return (request.results ?? []).compactMap { observation in
      guard let value = observation.topCandidates(1).first?.string,
            !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
      let r = VNImageRectForNormalizedRect(observation.boundingBox, source.width, source.height)
      return Line(text: value, box: CGRect(x: (r.minX - padding) / scale,
        y: (CGFloat(source.height) - r.maxY - padding) / scale,
        width: r.width / scale, height: r.height / scale))
    }
  }

  // Overlap tiles so a line crossing a seam is recognized in full.
  // Never normalize QR payloads. Restrict guesses to prose and standalone versions.
  static func corrected(_ input: String) -> String {
    var s = input
    for rule in OCRRules.current.replacements {
      s = s.replacingOccurrences(of: rule.pattern, with: rule.replacement, options: .regularExpression)
    }
    return s
  }

  // Only accept a single missing Chinese particle, never substitute digits,
  // identifiers or punctuation from a second pass.
  static func merged(_ first: String, _ second: String) -> String {
    guard second.count == first.count + 1, first.count >= 5,
          first.rangeOfCharacter(from: CharacterSet(charactersIn: "/@=\\\u{0060}")) == nil
    else { return first }
    let prefix = first.commonPrefix(with: second)
    guard !prefix.isEmpty, prefix.count < first.count else { return first }
    let tail = second.dropFirst(prefix.count)
    guard let c = tail.first, OCRRules.current.particles.contains(c),
          tail.dropFirst() == first.dropFirst(prefix.count),
          prefix.unicodeScalars.last?.properties.isIdeographic == true else { return first }
    return second
  }

  // Two independent readings must agree before replacing Han characters.
  // Preserve original whitespace, non-Han content and code-like tokens.
  static func vote(_ first: String, _ alternate: String, _ crop: String) -> String {
    let compact = { (s: String) in s.filter { !$0.isWhitespace } }
    let a = compact(first), b = compact(alternate)
    guard a != b, b == compact(crop), a.count >= 4,
          !first.contains(where: { "/@=\\\u{0060}".contains($0) }) else { return first }
    if b.count > a.count {
      guard b.count - a.count <= 2 else { return first }
      var rest = b[...], out = ""
      for c in first {
        if !c.isWhitespace {
          if rest.first != c {
            guard let extra = rest.first, OCRRules.current.particles.contains(extra),
                  out.last?.isHan == true else { return first }
            out.append(rest.removeFirst())
          }
          guard rest.first == c else { return first }
          rest.removeFirst()
        }
        out.append(c)
      }
      return rest.isEmpty ? out : first
    }
    guard a.count == b.count else { return first }
    var rest = b[...], changes = 0, out = ""
    for c in first {
      if c.isWhitespace { out.append(c); continue }
      let candidate = rest.removeFirst()
      if c != candidate {
        guard c.isHan && candidate.isHan, changes == 0 else { return first }
        changes += 1
      }
      out.append(candidate)
    }
    return out
  }

  static func refine(_ line: Line, other: Line, tile: CGImage, budget: inout Int) -> String {
    let first = line.text, second = other.text
    guard first != second else { return first }
    let restored = merged(first, second)
    if restored != first { return restored }
    let han = first.filter { $0.isHan }
    let otherHan = second.filter { $0.isHan }
    guard budget > 0, han.count >= 3, han != otherHan,
          abs(han.count - otherHan.count) <= 2, !first.contains("://"),
          let strip = tile.cropping(to: line.box.insetBy(dx: -10, dy: -7)) else { return first }
    budget -= 1
    guard let local = try? scan(strip, retry: false), local.count == 1 else { return first }
    let prefix = first.prefix { $0 == "•" || $0.isWhitespace }
    if prefix.contains("•") {
      func body(_ s: String) -> String { String(s.drop { $0 == "•" || $0.isWhitespace }) }
      return String(prefix) + vote(body(first), body(second), body(local[0].text))
    }
    return vote(first, second, local[0].text)
  }

  static func alternate(_ tile: CGImage, lines: [Line]) throws -> [Line] {
    guard !lines.isEmpty, tile.width <= 2000, tile.height <= 1960,
          tile.width * tile.height <= 2_500_000,
          lines.contains(where: { $0.text.range(of: #"\p{Han}"#, options: .regularExpression) != nil })
    else { return [] }
    let small = tile.height < 120 || lines.allSatisfy { $0.box.height < 20 }
    let factor: CGFloat = small && tile.width * tile.height < 900_000 ? 2 : 1.25
    let input = CIImage(cgImage: tile).applyingFilter("CILanczosScaleTransform",
      parameters: ["inputScale": factor])
    guard let scaled = context.createCGImage(input, from: input.extent) else { return [] }
    return try scan(scaled, retry: false).map { Line(text: $0.text,
      box: $0.box.applying(CGAffineTransform(scaleX: 1 / factor, y: 1 / factor))) }
  }
  private static let context = CIContext(options: [.cacheIntermediates: false])

  // Detect glyph regions independently of transcription. A partially recognized
  // page is not necessarily complete, even when every returned line is confident.
  static func gaps(_ tile: CGImage, lines: [Line]) throws -> [CGRect] {
    let detector = VNDetectTextRectanglesRequest()
    preferCPU(detector)
    try VNImageRequestHandler(cgImage: tile).perform([detector])
    var rows: [CGRect] = []
    for item in detector.results ?? [] {
      let r = VNImageRectForNormalizedRect(item.boundingBox, tile.width, tile.height)
      let box = CGRect(x: r.minX, y: CGFloat(tile.height) - r.maxY, width: r.width, height: r.height)
      guard box.height >= 7, box.width > box.height else { continue }
      if let i = rows.firstIndex(where: { abs($0.midY - box.midY) < min($0.height, box.height) * 0.45 }) {
        rows[i] = rows[i].union(box)
      } else { rows.append(box) }
    }
    return rows.filter { row in
      let peers = lines.filter { abs($0.y - row.midY) < max($0.box.height, row.height) * 0.6 }
      if peers.isEmpty { return true }
      // A label may be missing even though Vision returned its value.
      let covered = peers.reduce(CGRect.null) { $0.union($1.box) }
      return covered.minX - row.minX > row.height * 2 || row.maxX - covered.maxX > row.height * 2
    }.sorted { $0.minY < $1.minY }
  }

  static func rescan(_ strip: CGImage) async throws -> [Line] {
    if #available(macOS 15, *) {
      var request = RecognizeTextRequest()
      request.recognitionLevel = .accurate
      request.usesLanguageCorrection = true
      request.automaticallyDetectsLanguage = true
      let supported = request.supportedRecognitionLanguages
      let preferred = ["zh-Hans", "en-US"] + Locale.preferredLanguages
      var languages: [Locale.Language] = []
      for id in preferred {
        let lang = Locale.Language(identifier: id)
        if let match = supported.first(where: { $0.maximalIdentifier == lang.maximalIdentifier }),
           !languages.contains(match) { languages.append(match) }
      }
      if !languages.isEmpty { request.recognitionLanguages = languages }
      // A newer SDK exposes these Swift accessors even when deploying to macOS 15,
      // where both symbols are absent. Let Vision select the device on older OSes.
      #if canImport(Vision, _version: 9.3.1)
      if #available(macOS 26.2, *) {
        for (stage, devices) in request.supportedComputeStageDevices {
          for device in devices {
            if case .cpu = device { request.setComputeDevice(device, for: stage); break }
          }
        }
      }
      #endif
      try Task.checkCancellation()
      if let observations = try? await request.perform(on: strip), !observations.isEmpty {
        return observations.compactMap { observation in
          guard let s = observation.topCandidates(1).first?.string, !s.isEmpty else { return nil }
          let box = observation.boundingBox.toImageCoordinates(
            CGSize(width: strip.width, height: strip.height), origin: .upperLeft)
          return Line(text: s, box: box)
        }
      }
    }
    try Task.checkCancellation()
    return try scan(strip, retry: false)
  }

  static func recover(_ tile: CGImage, lines: [Line]) async throws -> [Line] {
    var result = lines
    let bounds = CGRect(x: 0, y: 0, width: tile.width, height: tile.height)
    let missing = (try? gaps(tile, lines: lines)) ?? []
    guard !missing.isEmpty else { return lines }
    // Detector boxes often truncate the first or last word. Keep horizontal
    // context and coalesce adjacent gaps into a single second request.
    let regions = missing.reduce(into: [CGRect]()) { bands, row in
      let band = CGRect(x: 0, y: row.minY - 14, width: bounds.width, height: row.height + 28)
      if let last = bands.last, band.minY - last.maxY < 240 {
        bands[bands.count - 1] = last.union(band)
      } else { bands.append(band) }
    }
    for region in regions.prefix(8) {
      try Task.checkCancellation()
      let area = region.integral.intersection(bounds)
      guard let strip = tile.cropping(to: area), let fresh = try? await rescan(strip) else { continue }
      for new in fresh {
        let box = new.box.offsetBy(dx: area.minX, dy: area.minY)
        guard missing.contains(where: { abs(box.midY - $0.midY) <= $0.height * 0.65 }),
              new.text.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
        let candidate = Line(text: new.text, box: box)
        let peers = result.indices.filter { abs(result[$0].y - box.midY) < max(result[$0].box.height, box.height) * 0.6 }
        let overlaps = peers.filter { result[$0].box.intersection(box).width > 0.25 * min(box.width, result[$0].box.width) }
        if overlaps.isEmpty {
          let index = peers.first(where: { result[$0].box.minX > box.minX })
            ?? peers.last.map { $0 + 1 } ?? result.firstIndex(where: { $0.y > box.midY }) ?? result.count
          result.insert(candidate, at: index)
        } else if overlaps.count == 1, let i = overlaps.first,
                  new.text.contains(result[i].text), new.text.count > result[i].text.count {
          result[i] = candidate
        }
      }
    }
    return result
  }

  // Vision occasionally separates a field name from its value on the same row.
  static func joinFields(_ lines: [Line]) -> [Line] {
    var output: [Line] = []
    for item in lines {
      if let prev = output.last, prev.text.hasSuffix(":") || prev.text.hasSuffix("："),
         abs(prev.y - item.y) < min(prev.box.height, item.box.height) * 0.45,
         item.box.minX >= prev.box.maxX - 4,
         item.box.minX - prev.box.maxX < prev.box.height * 1.5 {
        output[output.count - 1] = Line(text: prev.text + " " + item.text, box: prev.box.union(item.box))
      } else { output.append(item) }
    }
    return output
  }

  typealias Tile = (rect: CGRect, owned: Range<CGFloat>, lines: [Line])

  // Vision can see a row only in the neighbouring crop. Borrow complete
  // observations from its margin without another Vision request.
  static func fillSeams(_ tiles: inout [Tile]) {
    guard tiles.count > 1 else { return }
    for i in tiles.indices {
      let tile = tiles[i]
      var rows = tile.lines
      for j in [i - 1, i + 1] where tiles.indices.contains(j) {
        let neighbor = tiles[j]
        for line in neighbor.lines where !neighbor.owned.contains(line.y) {
          guard line.box.minY > 2, line.box.maxY < neighbor.rect.height - 2 else { continue }
          let box = line.box.offsetBy(dx: 0, dy: neighbor.rect.minY - tile.rect.minY)
          guard tile.owned.contains(box.midY) else { continue }
          func matches(_ other: Line, _ target: CGRect) -> Bool {
            abs(other.y - target.midY) < max(other.box.height, target.height) * 0.55 &&
              other.box.intersection(target).width > 0
          }
          guard !rows.contains(where: { tile.owned.contains($0.y) && matches($0, box) }),
                !neighbor.lines.contains(where: { neighbor.owned.contains($0.y) && matches($0, line.box) })
          else { continue }
          let index = rows.firstIndex {
            abs($0.y - box.midY) < min($0.box.height, box.height) * 0.45
              ? $0.box.minX > box.minX : $0.y > box.midY
          } ?? rows.count
          rows.insert(Line(text: line.text, box: box), at: index)
        }
      }
      tiles[i].lines = rows
    }
  }

  enum Progress: Sendable {
    case scanning(Int, Int)
    case preview(String)
  }

  static func results(_ image: CGImage, qr: Bool,
                      progress: (@Sendable (Progress) async -> Void)? = nil
  ) async throws -> (text: String, raw: String) {
    var original: [String] = []
    var found: [String] = []
    var seen = Set<String>()
    let step = qr ? 1600 : 1800
    let margin = qr ? 500 : 160
    let count = (image.height + step - 1) / step
    var tiles: [Tile] = []
    // Keep only observations between passes, not cropped image buffers.
    for top in stride(from: 0, to: image.height, by: step) {
      try Task.checkCancellation()
      let start = max(0, top - margin)
      let end = min(image.height, top + step + margin)
      let rect = CGRect(x: 0, y: start, width: image.width, height: end - start)
      guard let part = image.cropping(to: rect) else { continue }
      if qr {
        let handler = VNImageRequestHandler(cgImage: part, orientation: .up, options: [:])
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr, .microQR]
        try handler.perform([request])
        for r in request.results ?? [] {
          if let s = r.payloadStringValue, !s.isEmpty, seen.insert(s).inserted { found.append(s) }
        }
      } else {
        await progress?(.scanning(top / step + 1, count))
        let primary = try autoreleasepool { try recognizeTile(part) }
        let owned = CGFloat(top - start)..<CGFloat(top + step - start)
        original += primary.filter { owned.contains($0.y) }.map { $0.text }
        tiles.append((rect, owned, primary))
      }
    }
    if qr {
      let payload = found.joined(separator: "\n\n")
      return (payload, payload)
    }
    try Task.checkCancellation()
    fillSeams(&tiles)
    if let progress, tiles.contains(where: { !$0.lines.isEmpty }) {
      let draft = tiles.flatMap { tile in
        joinFields(tile.lines).filter { tile.owned.contains($0.y) }.map { corrected($0.text) }
      }.joined(separator: "\n")
      if !draft.isEmpty { await progress(.preview(draft)) }
    }
    for tile in tiles {
      try Task.checkCancellation()
      guard let part = image.cropping(to: tile.rect) else {
        found += tile.lines.filter { tile.owned.contains($0.y) }.map { corrected($0.text) }
        continue
      }
      let lines = joinFields(try await recover(part, lines: tile.lines))
      try Task.checkCancellation()
      let extra = count == 1 && lines.count <= 4 ? (try? alternate(part, lines: lines)) ?? [] : []
      var budget = 5
      for line in lines where tile.owned.contains(line.y) {
        try Task.checkCancellation()
        let match = extra.filter {
          abs($0.y - line.y) < 6 &&
            $0.box.intersection(line.box).width > line.box.width * 0.75
        }
        let value = match.count == 1
          ? refine(line, other: match[0], tile: part, budget: &budget) : line.text
        found.append(corrected(value))
      }
    }
    return (found.joined(separator: "\n"), original.joined(separator: "\n"))
  }
}

// Stay inside the editor so a result cannot be hidden behind a screen-level window.
final class LocalTextView: NSTextView {
  weak var resultPanel: ResultOverlay?
  override func keyDown(with event: NSEvent) {
    if let resultPanel, event.keyCode == 53 || event.keyCode == 36 {
      resultPanel.keyDown(with: event)
    } else {
      super.keyDown(with: event)
    }
  }
  override func copy(_ sender: Any?) {
    guard let resultPanel, resultPanel.copyButton.isEnabled else { return }
    let range = selectedRange()
    if range.length > 0 {
      _ = resultPanel.copyText((string as NSString).substring(with: range))
    } else {
      resultPanel.copyAll()
    }
  }
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    if e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command {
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


private struct OCRRules: Decodable {
  struct Replacement: Decodable { let pattern, replacement: String }
  let warmUp, particles: String
  let replacements: [Replacement]
  // OCR input may be bilingual regardless of the interface language.
  static let current: OCRRules = resourcePlist("OCRRules")
}
