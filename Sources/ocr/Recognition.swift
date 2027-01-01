import AppKit
import Vision
import CoreML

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

}

struct OCRRules: Decodable {
  struct Replacement: Decodable { let pattern, replacement: String }
  let warmUp, particles: String
  let replacements: [Replacement]
  // OCR input may be bilingual regardless of the interface language.
  static let current: OCRRules = resourcePlist("OCRRules")
}
