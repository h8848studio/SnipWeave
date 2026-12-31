import AppKit
import ImageIO

// Quartz window bounds and Canvas both use a top-left origin.
func visibleWindowRects(allowed: Set<CGWindowID>) -> [CGRect] {
  let entries = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
    as? [[String: Any]] ?? []
  return entries.compactMap { info in
    guard let id = info[kCGWindowNumber as String] as? CGWindowID, allowed.contains(id),
      info[kCGWindowLayer as String] as? Int == 0,
      info[kCGWindowOwnerPID as String] as? Int32 != getpid(),
      (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
      let dict = info[kCGWindowBounds as String] as? NSDictionary,
      let rect = CGRect(dictionaryRepresentation: dict)
    else { return nil }
    return rect
  }
}

func windowTargets(display: CGRect, rects: [CGRect]) -> [CGRect] {
  rects.compactMap { rect in
    let visible = rect.intersection(display)
    guard visible.width >= 30, visible.height >= 24 else { return nil }
    return visible.offsetBy(dx: -display.minX, dy: -display.minY)
  }
}

extension Canvas {
  func hover(at p: CGPoint) {
    guard !stitched, region.isEmpty else { return }
    cursorPoint = p
    hoverRect = long ? .zero : targets.first { $0.contains(p) } ?? .zero
    needsDisplay = true
  }
  override func mouseEntered(with event: NSEvent) {
    if !app.capture.candidates.isEmpty { hover(at: convert(event.locationInWindow, from: nil)) }
  }
  override func mouseExited(with event: NSEvent) {
    guard !app.capture.candidates.isEmpty else { return }
    hoverRect = .zero
    cursorPoint = nil
    needsDisplay = true
  }
  override func mouseMoved(with event: NSEvent) {
    hover(at: convert(event.locationInWindow, from: nil))
  }
  func nudge(_ key: UInt16, fast: Bool) {
    guard !stitched, !region.isEmpty, input == nil else { return }
    let step = CGFloat(fast ? 10 : 1) / factor
    let dx: CGFloat = key == 123 ? -step : key == 124 ? step : 0
    let dy: CGFloat = key == 126 ? -step : key == 125 ? step : 0
    // Crop moves over the source; annotations stay anchored to the source pixels.
    region.origin.x = max(0, min(bounds.width - region.width, region.minX + dx))
    region.origin.y = max(0, min(bounds.height - region.height, region.minY + dy))
    palette.isHidden = true
    toolbar()
    needsDisplay = true
  }
  func drawLoupe() {
    guard let p = cursorPoint, marks.isEmpty else { return }
    let x = max(0, min(image.width - 1, Int(p.x * factor)))
    let y = max(0, min(image.height - 1, Int(p.y * factor)))
    let src = CGRect(x: x - 9, y: y - 6, width: 19, height: 13)
    let cut = src.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let tile = image.cropping(to: cut),
      let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)),
      let color = readSRGB(pixel), let hex = hexColor(color) else { return }
    let a = p.x + 194 > bounds.width ? p.x - 192 : p.x + 22
    let b = p.y + 188 > bounds.height ? p.y - 186 : p.y + 22
    let card = CGRect(x: max(0,a.rounded()), y: max(0,b.rounded()), width: 170, height: 164)
    NSColor(white: 0.08, alpha: 0.96).setFill()
    NSBezierPath(roundedRect: card, xRadius: 11, yRadius: 11).fill()
    let pos = CGPoint(x: card.minX + 9, y: card.minY + 9)
    let dst = CGRect(x: pos.x + (cut.minX-src.minX)*8, y: pos.y + (cut.minY-src.minY)*8,
                     width: cut.width*8, height: cut.height*8)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current?.imageInterpolation = .none
    NSImage(cgImage: tile, size: dst.size).draw(in: dst, from: .zero, operation: .sourceOver,
                                               fraction: 1, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
    let center = CGRect(x: pos.x + 72, y: pos.y + 48, width: 8, height: 8)
    NSColor.black.setStroke()
    let ring = NSBezierPath(rect: center)
    ring.lineWidth = 3
    ring.stroke()
    NSColor.white.setStroke()
    ring.lineWidth = 1
    ring.stroke()
    color.setFill()
    NSBezierPath(ovalIn: CGRect(x: pos.x, y: pos.y + 131, width: 14, height: 14)).fill()
    let attrs: [NSAttributedString.Key: Any] = [.font:NSFont.monospacedSystemFont(ofSize: 12, weight: .medium), .foregroundColor:NSColor.white]
    ("X \(x)  Y \(y) px" as NSString).draw(at: CGPoint(x: pos.x, y: pos.y+110), withAttributes: attrs)
    (hex as NSString).draw(at: CGPoint(x: pos.x+20, y: pos.y+130), withAttributes: attrs)
  }
}

extension App {
  static func clipboardImage(_ board: NSPasteboard) -> CGImage? {
    for type in [NSPasteboard.PasteboardType.png, .tiff, .init("public.jpeg"), .init("public.heic")] {
      guard let bytes = board.data(forType: type), bytes.count <= 128 * 1024 * 1024,
        let source = CGImageSourceCreateWithData(bytes as CFData, nil),
        let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let w = meta[kCGImagePropertyPixelWidth] as? Int,
        let h = meta[kCGImagePropertyPixelHeight] as? Int,
        w > 0, h > 0, max(w,h) <= 32000, w*h <= 45_000_000 else { continue }
      if let im = CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: max(w,h),
        kCGImageSourceCreateThumbnailWithTransform: true
      ] as CFDictionary) { return im }
    }
    return nil
  }
  @objc func editClipboard() {
    capture.editClipboardImage()
  }
}

extension CaptureCoordinator {
  func editClipboardImage() {
    guard isIdle,
      let display = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
    else { return }
    guard let im = App.clipboardImage(.general) else {
      alert(L("clipboard.required"))
      return
    }
    previous = NSWorkspace.shared.frontmostApplication
    prepare()
    screen = display
    let size = display.frame.size
    scale = max(1, CGFloat(im.width) / (size.width - 64))
    let width = CGFloat(im.width) / scale
    let height = min(CGFloat(im.height) / scale, size.height - 144)
    presentEditor(im, anchor: CGRect(x: (size.width-width)/2, y: (size.height-height)/2,
                                    width: width, height: height))
  }
}
