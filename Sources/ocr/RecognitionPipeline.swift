import AppKit
import Vision

extension Recognition {
  enum Progress: Sendable {
    case scanning(Int, Int)
    case preview(String)
  }

  // Overlap tiles so a line crossing a seam is recognized in full.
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
