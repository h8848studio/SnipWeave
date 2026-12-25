import AppKit

extension Mark {
  var font: NSFont { .boldSystemFont(ofSize: 13 + width * 2) }
  var radius: CGFloat { max(12, font.pointSize * 0.75) }
  var frame: CGRect {
    let a = pts[0]
    switch tool {
    case "tool.text":
      return CGRect(origin: a, size: (text as NSString).size(withAttributes: [.font: font]))
    case "tool.number":
      return CGRect(x: a.x - radius, y: a.y - radius, width: 2 * radius, height: 2 * radius)
    case "tool.pen", "tool.highlight":
      return pts.reduce(CGRect(origin: a, size: .zero)) {
        $0.union(CGRect(origin: $1, size: .zero))
      }
    default: return box(a, pts.last!)
    }
  }
  var corners: [CGPoint] {
    if tool == "tool.text" || tool == "tool.number" { return [] }
    let r = frame
    return [
      CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
      CGPoint(x: r.minX, y: r.maxY),
    ]
  }
  func resized(at index: Int, to p: CGPoint) -> Mark {
    var result = self
    let fixed = corners[(index + 2) % 4]
    let drag = corners[index]
    func map(_ v: CGFloat, _ base: CGFloat, _ edge: CGFloat, _ target: CGFloat) -> CGFloat {
      guard abs(edge - base) > 0.01 else { return v }
      return base + (v - base) * (target - base) / (edge - base)
    }
    result.pts = pts.map {
      CGPoint(x: map($0.x, fixed.x, drag.x, p.x), y: map($0.y, fixed.y, drag.y, p.y))
    }
    return result
  }
}
extension Canvas {
  func remember() {
    history.append(marks)
    if history.count > 80 { history.removeFirst() }
    future.removeAll()
  }
  func changeHistory(_ forward: Bool) {
    if forward, let state = future.popLast() {
      history.append(marks)
      marks = state
    }
    if !forward, let state = history.popLast() {
      future.append(marks)
      marks = state
    }
    selected = nil
    needsDisplay = true
    toolbar()
  }
  func deleteSelection() {
    guard let idx = selected else { return }
    remember()
    marks.remove(at: idx)
    selected = nil
    toolbar()
    needsDisplay = true
  }
  func selectObject(_ p: CGPoint, clicks: Int) {
    if let i = selected,
      let h = marks[i].corners.firstIndex(where: { hypot(p.x - $0.x, p.y - $0.y) < 7 })
    {
      handle = h
      original = marks[i]
      mode = "stretch"
      return
    }
    selected = marks.indices.reversed().first {
      marks[$0].frame.insetBy(dx: -5, dy: -5).contains(p)
    }
    guard let i = selected else {
      mode = stitched ? "idle" : "move"
      return
    }
    let m = marks[i]
    color = m.color
    thickness = m.width
    original = m
    mode = "translate"
    if m.tool == "tool.text" && clicks >= 2 { beginText(m.pts[0], index: i) }
  }
  func transformObject(_ p: CGPoint) {
    guard let idx = selected, let base = original else { return }
    if !didTransform {
      remember()
      didTransform = true
    }
    if mode == "stretch" {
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
    mode = "text"
    window?.makeFirstResponder(field)
  }
}
