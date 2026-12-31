import AppKit

// A value snapshot, independent of the window and all selection handles.
// Screen and file output use the same annotation geometry and redactions.
struct AnnotationRenderer {
  let image: CGImage
  let region: CGRect
  let bounds: CGRect
  let factor: CGFloat
  let stitched: Bool
  let marks: [Mark]
  let editing: Int?
  let frostCache: NSCache<NSValue, CGImage>

  func paint() {
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: region).addClip()
    for (index, m) in marks.enumerated() where index != editing {
      let a = m.pts.first!
      let b = m.pts.last!
      let r = box(a, b)
      m.color.set()
      var path = NSBezierPath()
      switch m.tool {
      case "tool.magnifier":
        drawLens(m)
        continue
      case "tool.rectangle": path = NSBezierPath(rect: r)
      case "tool.ellipse": path = NSBezierPath(ovalIn: r)
      case "tool.number":
        NSBezierPath(ovalIn: m.frame).fill()
        let attrs: [NSAttributedString.Key: Any] = [
          .font: NSFont.boldSystemFont(ofSize: m.radius * 1.13),
          .foregroundColor: (m.color == .white || m.color == .systemYellow)
            ? NSColor.black : NSColor.white,
        ]
        let label = m.text as NSString
        let sz = label.size(withAttributes: attrs)
        label.draw(
          at: CGPoint(x: a.x - sz.width / 2, y: a.y - sz.height / 2), withAttributes: attrs)
      case "tool.text":
        (m.text as NSString).draw(
          at: a,
          withAttributes: [.font: m.font, .foregroundColor: m.color])
      case "tool.arrow":
        path.move(to: a)
        path.line(to: b)
        let angle = atan2(b.y - a.y, b.x - a.x)
        for dt in [-0.48, 0.48] {
          path.move(to: b)
          path.line(to: CGPoint(x: b.x - 14 * cos(angle + dt), y: b.y - 14 * sin(angle + dt)))
        }
      case "tool.pen", "tool.highlight":
        if m.tool == "tool.highlight" { m.color.withAlphaComponent(0.38).setStroke() }
        path.move(to: a)
        for pt in m.pts { path.line(to: pt) }
      case "tool.pixelate":
        drawMosaic(m.mosaic, in: r.intersection(region))
        continue
      default: break
      }
      path.lineWidth = m.tool == "tool.highlight" ? 8 + m.width * 3 : m.width
      path.lineJoinStyle = .round
      path.lineCapStyle = .round
      path.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
  }

  func render(allowBitmapCopy: Bool) -> CGImage? {
    guard !region.isEmpty else { return nil }
    if stitched && marks.isEmpty { return image }
    let k = factor
    let w = stitched ? image.width : Int((region.width * k).rounded())
    let h = stitched ? image.height : Int((region.height * k).rounded())
    guard
      let c = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    if !stitched || region != bounds || !allowBitmapCopy || !copyJoinBitmap(image, into: c) {
      c.draw(
        image,
        in: CGRect(
          x: -region.minX * k, y: (region.maxY - bounds.height) * k, width: CGFloat(image.width),
          height: CGFloat(image.height)))
    }
    c.translateBy(x: -region.minX * k, y: region.maxY * k)
    c.scaleBy(x: k, y: -k)
    autoreleasepool {
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
      paint()
      NSGraphicsContext.restoreGraphicsState()
    }
    return c.makeImage()
  }
}
// Only for a fresh sRGB render target and Join's untagged, full-size RGBA bitmap.
// Quartz still handles profiles, encoded images and other pixel layouts.
func copyJoinBitmap(_ image: CGImage, into c: CGContext) -> Bool {
  let count = c.bytesPerRow * c.height
  guard count >= 8 * 1024 * 1024, image.width == c.width, image.height == c.height,
    image.bytesPerRow == c.bytesPerRow, image.bitsPerComponent == 8, image.bitsPerPixel == 32,
    image.bitmapInfo == c.bitmapInfo, image.alphaInfo == .premultipliedLast,
    image.decode == nil, image.utType == nil, image.renderingIntent == .defaultIntent,
    let space = image.colorSpace, CFEqual(space, CGColorSpaceCreateDeviceRGB()),
    let data = image.dataProvider?.data, CFDataGetLength(data) == count,
    let src = CFDataGetBytePtr(data), let dst = c.data
  else { return false }
  defer { withExtendedLifetime(data) {} }

  // Share whole interior pages copy-on-write. Never remap the partial pages
  // at either end: they may contain other allocations. Marks dirty only touched pages.
  let page = Int(getpagesize())
  let offset = Int(bitPattern: src) % page
  guard Int(bitPattern: dst) % page == offset else { return false }
  let head = (page - offset) % page
  let end = head + (count - head) / page * page
  guard vm_copy(mach_task_self_, UInt(bitPattern: src + head), UInt(end - head),
    UInt(bitPattern: dst + head)) == KERN_SUCCESS else { return false }
  if head > 0 { memcpy(dst, src, head) }
  if end < count { memcpy(dst + end, src + end, count - end) }
  return true
}
