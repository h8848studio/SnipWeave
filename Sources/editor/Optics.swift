import AppKit

func hexColor(_ color: NSColor) -> String? {
  guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
  return "#"
    + [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map {
      String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded()))
    }.joined()
}
extension App {
  @objc func pickScreen() {
    guard capture.isIdle, let id = capture.session.begin(color: true) else { return }
    let sampler = NSColorSampler()
    sampler.show { [sampler] value in
      _ = sampler
      guard self.capture.token == id else { return }
      self.capture.session.end()
      if let value, let hex = hexColor(value) { LocalClipboard.put(hex) }
    }
  }
}
func readSRGB(_ pixel: CGImage) -> NSColor? {
  guard
    let c = CGContext(
      data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
    let bytes = c.data?.assumingMemoryBound(to: UInt8.self)
  else { return nil }
  c.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
  return NSColor(
    srgbRed: CGFloat(bytes[0]) / 255, green: CGFloat(bytes[1]) / 255, blue: CGFloat(bytes[2]) / 255,
    alpha: 1)
}
extension Canvas {
  func showSample(_ hex: String) {
    guard let host = bar.superview else { return }
    let text = NSTextField(labelWithString: L("color.copiedBadge") + hex + "  ")
    text.font = .monospacedSystemFont(ofSize: 14, weight: .medium)
    text.textColor = .white
    text.drawsBackground = true
    text.backgroundColor = NSColor.black.withAlphaComponent(0.86)
    text.sizeToFit()
    let y =
      bar.frame.maxY + 6 + text.frame.height < host.bounds.height
      ? bar.frame.maxY + 6 : bar.frame.minY - 6 - text.frame.height
    text.setFrameOrigin(CGPoint(x: bar.frame.midX - text.frame.width / 2, y: y))
    host.addSubview(text)
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak text] in
      text?.removeFromSuperview()
    }
  }
  func sampledColor(at p: CGPoint) -> NSColor? {
    let x = floor(p.x * factor)
    let y = floor(p.y * factor)
    guard region.contains(p),
      let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))
    else { return nil }
    return readSRGB(pixel)
  }
}

extension AnnotationRenderer {
  func drawLens(_ m: Mark) {
    let rect = m.frame.intersection(region)
    guard rect.width >= 4, rect.height >= 4 else { return }
    let radius = min(rect.width, rect.height) / 2
    let circle = CGRect(
      x: rect.midX - radius, y: rect.midY - radius, width: 2 * radius, height: 2 * radius)
    let source = circle.insetBy(dx: radius / 2, dy: radius / 2)
    let k = factor
    guard
      let detail = image.cropping(
        to: CGRect(
          x: source.minX * k, y: source.minY * k, width: source.width * k, height: source.height * k
        ))
    else { return }
    NSGraphicsContext.saveGraphicsState()
    let ring = NSBezierPath(ovalIn: circle)
    ring.addClip()
    NSImage(cgImage: detail, size: circle.size).draw(
      in: circle, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
    // Never magnify original pixels beneath a redaction.
    for mask in marks where mask.tool == "tool.pixelate" {
      let hidden = source.intersection(mask.frame.insetBy(dx: -1, dy: -1))
      if !hidden.isEmpty {
        NSColor.black.setFill()
        CGRect(
          x: circle.minX + 2 * (hidden.minX - source.minX),
          y: circle.minY + 2 * (hidden.minY - source.minY), width: 2 * hidden.width,
          height: 2 * hidden.height
        ).fill()
      }
    }
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.setStroke()
    ring.lineWidth = m.width + 2
    ring.stroke()
    m.color.setStroke()
    ring.lineWidth = m.width
    ring.stroke()
  }
}
