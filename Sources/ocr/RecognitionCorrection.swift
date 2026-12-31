import AppKit
private extension Character {
  var isHan: Bool { unicodeScalars.first?.properties.isIdeographic == true }
}

extension Recognition {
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

}
