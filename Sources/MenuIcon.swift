import AppKit

func snipWeaveMenuIcon() -> NSImage {
  let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
    guard let c = NSGraphicsContext.current?.cgContext else { return false }
    c.saveGState()
    defer { c.restoreGState() }
    c.setStrokeColor(NSColor.black.cgColor)
    c.setLineCap(.round)
    c.setLineWidth(1.75)
    c.translateBy(x: 9, y: 9)
    for _ in 0..<4 {
      c.move(to: CGPoint(x: -7.5, y: 4))
      c.addArc(tangent1End: CGPoint(x: -7.5, y: 7.5),
               tangent2End: CGPoint(x: -4, y: 7.5), radius: 2)
      c.addLine(to: CGPoint(x: -4, y: 7.5))
      c.rotate(by: .pi / 2)
    }
    c.strokePath()
    c.rotate(by: 0.16)
    c.setLineWidth(2.25)
    c.move(to: CGPoint(x: 3, y: 3.75))
    c.addLine(to: CGPoint(x: -1.4, y: 3.75))
    c.addArc(center: CGPoint(x: -1.4, y: 1.875), radius: 1.875,
             startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: false)
    c.addLine(to: CGPoint(x: 1.4, y: 0))
    c.addArc(center: CGPoint(x: 1.4, y: -1.875), radius: 1.875,
             startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
    c.addLine(to: CGPoint(x: -3, y: -3.75))
    c.strokePath()
    return true
  }
  image.isTemplate = true
  image.accessibilityDescription = "SnipWeave"
  return image
}
