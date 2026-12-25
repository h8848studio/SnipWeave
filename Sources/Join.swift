import CoreGraphics
import Foundation

// Sample narrow rows. Compare only the moving central region, then splice
// inside the overlap so fixed headers and footers occur just once.
struct Rows {
  let h: Int
  var data: [UInt8]
  init(_ im: CGImage) {
    h = im.height
    var buf = [UInt8](repeating: 0, count: h * 64)
    buf.withUnsafeMutableBytes { p in
      let c = CGContext(
        data: p.baseAddress, width: 64, height: im.height, bitsPerComponent: 8, bytesPerRow: 64,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
      c.interpolationQuality = .low
      c.draw(im, in: CGRect(x: 0, y: 0, width: 64, height: im.height))
    }
    data = buf
  }
  func shift(to next: Rows) -> Int? {
    guard next.h == h, h >= 100 else { return nil }
    if data == next.data { return 0 }
    // Fixed toolbars at either edge can be thicker than the normal exclusion.
    // Bound each inset to the safe splice margins, and keep enough overlap
    // to distinguish a real shift from repeated lines.
    func fixedEdge(bottom: Bool) -> Int {
      for i in 0..<(h / 5) {
        let y = bottom ? h - 1 - i : i
        var changed = 0
        for x in 4..<60 {
          let k = y * 64 + x
          if abs(Int(data[k]) - Int(next.data[k])) > 3 { changed += 1 }
        }
        if changed >= 3 { return max(h / 9, i) }
      }
      return h / 5
    }
    let top = fixedEdge(bottom: false)
    let bottom = fixedEdge(bottom: true)
    let maxShift = min(h * 3 / 5, h - top - bottom - h / 8)
    var best = Double.infinity
    var second = best
    var result = 0
    // Test zero first (stationary UI is the most frequent sample). Positive
    // shifts add content; negative shifts roll back earlier accepted rows.
    candidates: for index in 0...(2 * maxShift) {
      let d = index.isMultiple(of: 2) ? -(index / 2) : (index + 1) / 2
      var total = 0
      var n = 0
      var detail = 0
      // A partial sum above this bound cannot be a match or its ambiguous runner-up.
      let step = max(1, h / 360)
      let count = (h - abs(d) - top - bottom - 1 + step - 1) / step
      let ceiling = count * 19 * 5
      for y in stride(from: top + max(0, -d), to: h - max(0, d) - bottom - 1, by: step)
      {
        for x in stride(from: 4, to: 60, by: 3) {
          let a = (y + d) * 64 + x
          let b = y * 64 + x
          let v = Int(data[a])
          let w = Int(next.data[b])
          total += abs(v - w)
          detail += abs(v - Int(data[a + 64])) + abs(w - Int(next.data[b + 64]))
          n += 1
        }
        if total > ceiling { continue candidates }
      }
      if d == 0 && total == 0 { return 0 }
      if detail < n / 5 { continue }
      let score = Double(total) / Double(n)
      if score < best {
        second = best
        best = score
        result = d
      } else {
        second = min(second, score)
      }
    }
    if result == 0 && best < 1 { return 0 }
    guard best < 4, second > best * 1.10 + 0.02 else { return nil }
    // Recheck the winner on every row with a different column grid.
    // A moving caret or repeating stripes can fool the coarse sample.
    var error = 0, samples = 0, edges = 0
    for y in (top + max(0, -result))..<(h - bottom - max(0, result) - 1) {
      for x in stride(from: 5, to: 60, by: 4) {
        let a = (y + result) * 64 + x
        let b = y * 64 + x
        error += abs(Int(data[a]) - Int(next.data[b]))
        if abs(Int(data[a]) - Int(data[a+64])) > 4 { edges += 1 }
        samples += 1
      }
    }
    guard edges >= 3, error < samples * 5 else { return nil }
    return result
  }
}

struct Join {
  let first: CGImage
  var last: CGImage
  var rows: Rows
  var strips = [CGImage]()
  var offset = 0
  var height: Int { offset + last.height }
  init(_ image: CGImage) {
    first = image
    last = image
    rows = Rows(image)
  }
  mutating func add(_ image: CGImage) -> JoinStatus {
    guard image.width == last.width, image.height == last.height else { return .noMatch }
    let next = Rows(image)
    guard let d = rows.shift(to: next) else { return .noMatch }
    if d == 0 { return .direction }
    if d < 0 {
      guard offset > 0 else { return .start }
      let removed = min(-d, offset)
      if removed == offset {
        // Stop at the original top even when a gesture overshoots it.
        strips.removeAll()
        offset = 0
        last = first
        rows = Rows(first)
        return .firstFrame
      }
      // Trim at the same seam as the forward pass. A reversal may land
      // inside any previously appended strip. Commit only on success.
      var kept = strips
      var left = removed
      while left > 0 {
        guard let end = kept.popLast() else { return .trimFailed }
        if left < end.height {
          guard
            let partial = end.cropping(
              to: CGRect(x: 0, y: 0, width: end.width, height: end.height - left))
          else { return .trimFailed }
          kept.append(partial)
        }
        left -= end.height
      }
      strips = kept
      offset -= removed
      last = image
      rows = next
      return .trimmed(removed)
    }
    guard (height + d) * image.width < 45_000_000, height + d <= 32000 else { return .limit }
    let seam = last.height * 4 / 5
    func piece(_ frame: CGImage, _ y: Int, _ n: Int) -> CGImage? {
      guard
        let c = CGContext(
          data: nil, width: frame.width, height: n, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return nil }
      c.draw(
        frame, in: CGRect(x: 0, y: n + y - frame.height, width: frame.width, height: frame.height))
      return c.makeImage()
    }
    guard let strip = piece(image, seam - d, d) else { return .trimFailed }
    if offset == 0 {
      guard let head = piece(last, 0, seam) else { return .trimFailed }
      strips.append(head)
    }
    strips.append(strip)
    offset += d
    last = image
    rows = next
    return .stitched
  }
  // Draw directly into the requested pixel budget. Never build a full-size
  // composite just to display its thumbnail.
  func thumbnail() -> CGImage? {
    let ratio = min(1, 320.0 / CGFloat(last.width), 1600.0 / CGFloat(height))
    return composite(
      width: max(1, Int((CGFloat(last.width) * ratio).rounded())),
      outputHeight: max(1, Int((CGFloat(height) * ratio).rounded())))
  }
  func finish() -> CGImage? {
    if offset == 0 { return last }
    return composite(width: last.width, outputHeight: height)
  }
  private func composite(width: Int, outputHeight: Int) -> CGImage? {
    guard
      let c = CGContext(
        data: nil, width: width, height: outputHeight, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    var y = height
    var pixelY = outputHeight
    c.interpolationQuality = .low
    for im in strips {
      y -= im.height
      let bottom = (y * outputHeight + height / 2) / height
      if pixelY > bottom {
        c.draw(im, in: CGRect(x: 0, y: bottom, width: width, height: pixelY - bottom))
      }
      pixelY = bottom
    }
    guard
      let tail = last.cropping(to: CGRect(x: 0, y: last.height - y, width: last.width, height: y))
    else { return nil }
    c.draw(tail, in: CGRect(x: 0, y: 0, width: width, height: pixelY))
    return c.makeImage()
  }
}

enum JoinStatus: Equatable {
  case noMatch, direction, start, firstFrame, trimFailed, trimmed(Int), limit, stitched

  var isWarning: Bool { self == .noMatch || self == .trimFailed || self == .limit }
  var localized: String {
    switch self {
    case .noMatch: return L("scroll.noMatch")
    case .direction: return L("scroll.direction")
    case .start: return L("scroll.start")
    case .firstFrame: return L("scroll.firstFrame")
    case .trimFailed: return L("scroll.trimFailed")
    case .trimmed(let pixels): return LF("scroll.trimmed", pixels)
    case .limit: return L("scroll.limit")
    case .stitched: return L("scroll.stitched")
    }
  }
}
