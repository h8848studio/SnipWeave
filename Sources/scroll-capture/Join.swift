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
  // For sparse pages, sampling every nth row can miss all the text. Keep
  // only vertical edges; bail out early on dense pages for the regular matcher.
  private func sparseEdges(in range: Range<Int>) -> [Int]? {
    var edges = [Int]()
    for y in range {
      var strength = 0
      for x in 4..<60 {
        let k = y * 64 + x
        strength += abs(Int(data[k]) - Int(data[k + 64]))
        if strength >= 96 {
          edges.append(y)
          if edges.count > min(128, h / 10) { return nil }
          break
        }
      }
    }
    return edges
  }

  private func edgeShift(_ next: Rows, from a: [Int], to b: [Int],
                         within range: Range<Int>, limit: Int) -> Int? {
    guard a.count >= 4, b.count >= 4 else { return nil }
    var votes = [Int: Int]()
    for i in a {
      for j in b where abs(i - j) <= limit {
        var error = 0, strength = 0
        for x in 4..<60 {
          let u = i * 64 + x, v = j * 64 + x
          let da = Int(data[u]) - Int(data[u + 64])
          let db = Int(next.data[v]) - Int(next.data[v + 64])
          error += abs(da - db)
          strength += abs(da) + abs(db)
        }
        if error * 20 < strength { votes[i - j, default: 0] += 1 }
      }
    }
    var best = 0.0, second = 0.0, shift = 0
    for (d, count) in votes where count >= 4 {
      let left = a.filter { range.contains($0 - d) }
      let right = b.filter { range.contains($0 + d) }
      guard left.last! - left.first! >= 16 else { continue }
      let score = Double(count * 2) / Double(left.count + right.count)
      if score > best {
        second = best
        best = score
        shift = d
      } else {
        second = max(second, score)
      }
    }
    // Reject ambiguous repeated rows rather than inventing extra content.
    return best >= 0.8 && best - second > 0.1 ? shift : nil
  }

  // Recovery path: vote on vertical motion with distinctive row fragments.
  // A changed badge or a small loading region should not spoil the whole row.
  // Ignore repeated fragments in either image and verify on a separate grid.
  private func recoverShift(_ next: Rows, top: Int, bottom: Int) -> Int? {
    let limit = min(h * 3 / 4, h * 4 / 5 - top, h - top - bottom - h / 6)
    let range = top..<(h - bottom - 1)
    func anchors(_ image: Rows) -> [UInt64: Int] {
      var index = [UInt64: Int]()
      for y in range {
        for lane in 0..<4 {
          let start = y * 64 + 4 + lane * 14
          var key = UInt64(lane), contrast = 0
          for x in stride(from: start, to: start + 14, by: 2) {
            let pixel = Int(image.data[x])
            contrast += abs(pixel - Int(image.data[x + 64]))
            key = (key << 8) | UInt64(pixel >> 2)
          }
          if contrast >= 20 { index[key] = index[key] == nil ? y : -1 }
        }
      }
      return index
    }
    let a = anchors(self), b = anchors(next)
    var votes = [Int: Int]()
    for (key, y) in a where y >= 0 {
      guard let z = b[key], z >= 0, abs(y - z) <= limit else { continue }
      votes[y - z, default: 0] += 1
    }
    guard let (d, count) = votes.max(by: { $0.value < $1.value }), count >= 12,
          !votes.contains(where: { $0.key != d && $0.value * 2 >= count }) else { return nil }
    var good = 0, total = 0, matchedRows = 0, lanes = 0
    for y in (range.lowerBound + max(0, -d))..<(range.upperBound - max(0, d)) {
      var detail = 0
      for x in stride(from: 5, to: 60, by: 2) {
        let u = (y + d) * 64 + x, v = y * 64 + x
        total += 1
        guard abs(Int(data[u]) - Int(next.data[v])) <= 4 else { continue }
        good += 1
        if abs(Int(data[u]) - Int(data[u + 64])) > 4,
           abs(Int(data[u + 64]) - Int(next.data[v + 64])) <= 4 {
          lanes |= 1 << ((x - 4) / 14)
          detail += 1
        }
      }
      if detail >= 2 { matchedRows += 1 }
    }
    guard lanes.nonzeroBitCount >= 3, matchedRows >= max(8, h / 80),
          good * 4 >= total * 3 else { return nil }
    return d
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
        if changed >= 3 { return i }
      }
      return h / 5
    }
    let top = fixedEdge(bottom: false), bottom = fixedEdge(bottom: true)
    if let d = regularShift(next, top: max(h / 9, top), bottom: max(h / 9, bottom)) {
      return d
    }
    // Preserve the splice at 80%: a larger step must still clear fixed UI.
    return recoverShift(next, top: max(h / 40, top), bottom: max(h / 40, bottom))
  }

  private func regularShift(_ next: Rows, top: Int, bottom: Int) -> Int? {
    let maxShift = min(h * 3 / 5, h - top - bottom - h / 8)
    let interior = top..<(h - bottom - 1)
    if let a = sparseEdges(in: interior), let b = next.sparseEdges(in: interior) {
      return edgeShift(next, from: a, to: b, within: interior, limit: maxShift)
    }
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
  static let maxHeight = 64_000
  static let maxPixels = 90_000_000

  static func fits(width: Int, height: Int) -> Bool {
    width > 0 && height > 0 && height <= maxHeight && width <= maxPixels / height
  }

  let first: CGImage
  var last: CGImage
  var rows: Rows
  var strips = [CGImage]()
  var offset = 0
  var height: Int { offset + last.height }

  // One snapshot per uninterrupted reversal. CGImages and array storage
  // are shared, not a second full-size render of the stitched image.
  private struct Snapshot {
    let last: CGImage
    let rows: Rows
    let strips: [CGImage]
    let offset: Int
  }
  private var beforeTrim: Snapshot?
  var canUndoTrim: Bool { beforeTrim != nil }

  private mutating func checkpointTrim() {
    if beforeTrim == nil {
      beforeTrim = Snapshot(last: last, rows: rows, strips: strips, offset: offset)
    }
  }

  @discardableResult mutating func undoTrim() -> Bool {
    guard let saved = beforeTrim else { return false }
    last = saved.last
    rows = saved.rows
    strips = saved.strips
    offset = saved.offset
    beforeTrim = nil
    return true
  }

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
        checkpointTrim()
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
      checkpointTrim()
      strips = kept
      offset -= removed
      last = image
      rows = next
      return .trimmed(removed)
    }
    guard Self.fits(width: image.width, height: height + d) else { return .limit }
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
    beforeTrim = nil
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
