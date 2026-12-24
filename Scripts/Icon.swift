// Render the SnipWeave viewfinder and folded capture ribbon at native iconset sizes.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])
func draw(_ n: Int, _ name: String) throws {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  let c = NSGraphicsContext.current!.cgContext
  let k = CGFloat(n) / 1024
  c.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
  func color(_ v: Int) -> NSColor {
    NSColor(
      srgbRed: CGFloat(v >> 16) / 255, green: CGFloat((v >> 8) & 255) / 255,
      blue: CGFloat(v & 255) / 255, alpha: 1)
  }
  func fill(_ path: NSBezierPath, _ a: Int, _ b: Int, _ angle: CGFloat) {
    NSGradient(starting: color(a), ending: color(b))!.draw(in: path, angle: angle)
  }
  let body = NSBezierPath(
    roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 191, yRadius: 191)
  c.saveGState()
  c.setShadow(
    offset: CGSize(width: 0, height: -16 * k), blur: 30 * k,
    color: NSColor.black.withAlphaComponent(0.35).cgColor)
  color(0x4544ab).setFill()
  body.fill()
  c.restoreGState()
  fill(body, 0x554ce6, 0x7899ff, 97)
  c.saveGState()
  body.addClip()
  func glow(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ rgb: Int, _ alpha: CGFloat) {
    let center = CGPoint(x: x, y: y)
    let g = CGGradient(
      colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
      colors: [
        color(rgb).withAlphaComponent(alpha).cgColor, color(rgb).withAlphaComponent(0).cgColor,
      ] as CFArray, locations: nil)!
    c.drawRadialGradient(
      g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
  }
  glow(940, 740, 640, 0xaf71ff, 0.90)
  glow(890, 8, 620, 0x58d7ff, 0.94)
  glow(540, 430, 390, 0x4b98ff, 0.75)
  glow(260, 950, 530, 0x8393ff, 0.60)
  c.restoreGState()
  NSColor.white.withAlphaComponent(0.25).setStroke()
  body.lineWidth = 5
  body.stroke()
  let corners = NSBezierPath()
  for i in 0..<4 {
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(x: i % 2 == 0 ? x : 1024 - x, y: i < 2 ? y : 1024 - y)
    }
    corners.move(to: pt(237, 374))
    corners.line(to: pt(237, 311))
    corners.curve(to: pt(311, 237), controlPoint1: pt(237, 270), controlPoint2: pt(270, 237))
    corners.line(to: pt(374, 237))
  }
  corners.lineWidth = n <= 32 ? 65 : 51
  corners.lineCapStyle = .round
  c.saveGState()
  c.setShadow(
    offset: CGSize(width: 0, height: -9 * k), blur: 19 * k,
    color: color(0x252486).withAlphaComponent(0.55).cgColor)
  color(0xf4f5ff).setStroke()
  corners.stroke()
  c.restoreGState()
  c.saveGState()
  c.translateBy(x: 512, y: 512)
  c.rotate(by: 0.16)
  c.setShadow(
    offset: CGSize(width: 0, height: -21 * k), blur: 36 * k,
    color: color(0x272198).withAlphaComponent(0.82).cgColor)
  let ribbon = NSBezierPath()
  ribbon.move(to: CGPoint(x: 120, y: 139))
  ribbon.line(to: CGPoint(x: -56, y: 139))
  ribbon.curve(
    to: CGPoint(x: -56, y: 0), controlPoint1: CGPoint(x: -152, y: 139),
    controlPoint2: CGPoint(x: -152, y: 0))
  ribbon.line(to: CGPoint(x: 56, y: 0))
  ribbon.curve(
    to: CGPoint(x: 56, y: -139), controlPoint1: CGPoint(x: 152, y: 0),
    controlPoint2: CGPoint(x: 152, y: -139))
  ribbon.line(to: CGPoint(x: -120, y: -139))
  ribbon.lineWidth = 95
  ribbon.lineCapStyle = .round
  color(0xd3d9ff).setStroke()
  ribbon.stroke()
  c.setShadow(offset: .zero, blur: 0, color: nil)
  c.translateBy(x: 0, y: 6)
  for (width, rgb) in [(89, 0xe3e8ff), (79, 0xeff1ff), (64, 0xfafaff), (48, 0xffffff)] {
    ribbon.lineWidth = CGFloat(width)
    color(rgb).setStroke()
    ribbon.stroke()
  }
  c.restoreGState()
  NSGraphicsContext.restoreGraphicsState()
  try rep.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent(name))
}
for s in [16, 32, 128, 256, 512] {
  for k in 1...2 { try draw(s * k, "icon_\(s)x\(s)" + (k == 2 ? "@2x" : "") + ".png") }
}
