import AppKit

struct Mark {
  var tool: String
  var pts: [CGPoint]
  var color: NSColor
  var text = ""
  var width: CGFloat = 3
  var mosaic: MosaicStyle = .blocks
}
func box(_ a: CGPoint, _ b: CGPoint) -> CGRect {
  CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
}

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
