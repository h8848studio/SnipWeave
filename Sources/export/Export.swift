import AppKit
import UniformTypeIdentifiers
import ImageIO

enum OutputFormat: String, CaseIterable {
  case png = "PNG", jpeg = "JPEG", webp = "WebP"
  var ext: String { self == .jpeg ? "jpg" : rawValue.lowercased() }
  var type: UTType {
    switch self {
    case .png: return .png
    case .jpeg: return .jpeg
    case .webp: return .webP
    }
  }
  func encode(_ image: CGImage, quality: Double = 0.9) -> Data? {
    if self == .webp { return WebP.encode(image) }
    var source = image
    var options = [CFString: Any]()
    if self == .jpeg {
      guard let c = CGContext(data: nil, width: image.width, height: image.height,
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
      let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
      c.setFillColor(gray: 1, alpha: 1)
      c.fill(rect)
      c.draw(image, in: rect)
      guard let flat = c.makeImage() else { return nil }
      source = flat
      options[kCGImageDestinationLossyCompressionQuality] = min(1, max(0.1, quality))
    }
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(dest, source, options as CFDictionary)
    return CGImageDestinationFinalize(dest) ? data as Data : nil
  }
}

enum FileNaming {
  static let standard = "SnipWeave-{date}-{time}"
  static func name(_ pattern: String, width: Int, height: Int, date: Date = Date()) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    let day = f.string(from: date)
    f.dateFormat = "HH-mm-ss"
    let expanded = pattern.replacingOccurrences(of: "{date}", with: day)
      .replacingOccurrences(of: "{time}", with: f.string(from: date))
      .replacingOccurrences(of: "{width}", with: String(width))
      .replacingOccurrences(of: "{height}", with: String(height))
    let bad = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:"))
    let clean = expanded.components(separatedBy: bad).joined(separator: "-")
      .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    var name = ""
    for ch in clean {
      if name.utf8.count + String(ch).utf8.count > 200 { break }
      name.append(ch)
    }
    return name.isEmpty ? "SnipWeave-" + day + "-" + f.string(from: date) : name
  }
}
