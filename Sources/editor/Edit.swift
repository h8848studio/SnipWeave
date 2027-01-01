import AppKit

extension Canvas {
  func remember() { document.remember() }

  func changeHistory(_ forward: Bool) {
    document.changeHistory(forward)
    toolbar()
    needsDisplay = true
  }

  func deleteSelection() {
    document.deleteSelection()
    toolbar()
    needsDisplay = true
  }
  func selectObject(_ p: CGPoint, clicks: Int) {
    if let i = selected,
      let h = marks[i].corners.firstIndex(where: { hypot(p.x - $0.x, p.y - $0.y) < 7 })
    {
      handle = h
      original = marks[i]
      mode = .stretch
      return
    }
    selected = marks.indices.reversed().first {
      marks[$0].frame.insetBy(dx: -5, dy: -5).contains(p)
    }
    guard let i = selected else {
      mode = stitched ? .idle : .move
      return
    }
    let m = marks[i]
    color = m.color
    thickness = m.width
    original = m
    mode = .translate
    if m.tool == "tool.text" && clicks >= 2 { beginText(m.pts[0], index: i) }
  }
  func transformObject(_ p: CGPoint) {
    guard let idx = selected, let base = original else { return }
    if !didTransform {
      remember()
      didTransform = true
    }
    if mode == .stretch {
      let target = CGPoint(
        x: min(region.maxX, max(region.minX, p.x)), y: min(region.maxY, max(region.minY, p.y)))
      marks[idx] = base.resized(at: handle, to: target)
    } else {
      let f = base.frame
      let dx = max(region.minX - f.minX, min(region.maxX - f.maxX, p.x - start.x))
      let dy = max(region.minY - f.minY, min(region.maxY - f.maxY, p.y - start.y))
      marks[idx].pts = base.pts.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    }
  }
  func drawSelection() {
    guard let idx = selected, input == nil else { return }
    let m = marks[idx]
    let stroke = NSBezierPath(rect: m.frame.insetBy(dx: -3, dy: -3))
    NSColor.systemBlue.setStroke()
    stroke.setLineDash([4, 3], count: 2, phase: 0)
    stroke.stroke()
    for corner in m.corners {
      let handle = NSBezierPath(
        ovalIn: CGRect(x: corner.x - 4, y: corner.y - 4, width: 8, height: 8))
      NSColor.white.setFill()
      handle.fill()
      handle.stroke()
    }
  }
  func beginText(_ p: CGPoint, index: Int? = nil) {
    let font = NSFont.boldSystemFont(ofSize: 13 + thickness * 2)
    let field = NSTextField(
      frame: CGRect(x: p.x, y: p.y, width: min(330, region.maxX - p.x), height: font.pointSize + 12)
    )
    field.font = font
    field.textColor = color
    field.target = self
    field.action = #selector(enterText)
    editing = index
    if let i = index { field.stringValue = marks[i].text }
    addSubview(field)
    input = field
    mode = .text
    window?.makeFirstResponder(field)
  }
}
