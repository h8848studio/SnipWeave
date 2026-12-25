import AppKit

struct Mark {
  var tool: String
  var pts: [CGPoint]
  var color: NSColor
  var text = ""
  var width: CGFloat = 3
}
func box(_ a: CGPoint, _ b: CGPoint) -> CGRect {
  CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
}
class Canvas: NSView {
  let image: CGImage, photo: NSImage, long: Bool
  var targets = [CGRect](), hoverRect = CGRect.zero
  var cursorPoint: CGPoint?
  var region = CGRect.zero, start = CGPoint.zero, old = CGRect.zero
  var tool = "", color = NSColor.systemRed, marks = [Mark]()
  var thickness: CGFloat = 3, history = [[Mark]](), future = [[Mark]]()
  var selected: Int?, editing: Int?, original: Mark?, didTransform = false
  var mode = "", handle = -1
  var decoration = Backdrop.stored
  let stitched: Bool
  lazy var bar = GlassBar()
  lazy var palette: GlassBar = {
    let view = GlassBar()
    view.isHidden = true
    return view
  }()
  private var toolSize: NSSize?
  private var toolsReady = false
  private func prepareTools() {
    guard !toolsReady else { return }
    toolsReady = true
    makeBar()
    if !stitched { toolSize = bar.fittingSize }
  }
  var input: NSTextField?
  var factor: CGFloat { CGFloat(image.width) / bounds.width }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  init(frame: CGRect, image: CGImage, long: Bool, stitched: Bool = false) {
    self.stitched = stitched
    self.image = image
    self.long = long
    photo = NSImage(cgImage: image, size: frame.size)
    super.init(frame: frame)
    if stitched { prepareTools() }
    if !stitched {
      addTrackingArea(NSTrackingArea(rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .mouseMoved, .inVisibleRect],
        owner: self, userInfo: nil))
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  var handles: [CGPoint] {
    let r = region
    return [
      CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
      CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY),
      CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.midY),
    ]
  }
  func toolbar() {
    prepareTools()
    bar.isHidden = false
    if !stitched {
      let sz = toolSize ?? bar.fittingSize
      let y =
        region.maxY + 8 + sz.height < bounds.height
        ? region.maxY + 8
        : (region.minY > sz.height + 8 ? region.minY - sz.height - 8 : region.maxY - sz.height - 8)
      bar.frame = CGRect(
        origin: CGPoint(
          x: max(0, min(bounds.width - sz.width - 4, region.maxX - sz.width)), y: max(0, y)),
        size: sz
      )
    }
    updateButtons()
  }
  @objc func action(_ b: NSButton) {
    commit()
    let t = b.identifier!.rawValue
    if t != "tool.style" { palette.isHidden = true }
    switch t {
    case "tool.ocr", "tool.qr":
      guard let host = window?.contentView, let im = render() else { return }
      _ = ResultOverlay(host: host, canvas: self, image: im, qr: t == "tool.qr")
      return
    case "tool.copy": finish(false)
    case "tool.save": finish(true)
    case "tool.background":
      openBackdrop()
      return
    case "tool.pin":
      if let im = outputImage() {
        app.cancel()
        app.pin(im)
      }
    case "tool.cancel": app.cancel()
    case "tool.scroll": scroll()
    case "tool.delete": deleteSelection()
    case "tool.undo": changeHistory(false)
    case "tool.redo": changeHistory(true)
    case "tool.style": togglePalette()
    default:
      selected = nil
      tool = !stitched && tool == t ? "" : t
      loadStyle()
    }
    window?.makeFirstResponder(self)
    toolbar()
    needsDisplay = true
  }
  func scroll() {
    guard region.height >= 120, region.width >= 80 else {
      alert(L("scroll.minSize"))
      return
    }
    if !marks.isEmpty {
      alert(L("scroll.undoFirst"))
      return
    }
    app.scroll(region)
  }
  func commit() {
    guard let field = input else { return }
    if let idx = editing {
      if marks[idx].text != field.stringValue {
        remember()
        if field.stringValue.isEmpty {
          marks.remove(at: idx)
          selected = nil
        } else {
          marks[idx].text = field.stringValue
        }
      }
    } else if !field.stringValue.isEmpty {
      remember()
      marks.append(
        Mark(
          tool: "tool.text", pts: [field.frame.origin], color: color, text: field.stringValue,
          width: thickness))
    }
    editing = nil
    toolbar()
    input = nil
    field.removeFromSuperview()
    window?.makeFirstResponder(self)
    needsDisplay = true
  }
  @objc func enterText() { commit() }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode {
    case 53:
      if toolsReady && !palette.isHidden {
        palette.isHidden = true
        toolbar()
      } else if selected != nil {
        selected = nil
        toolbar()
        needsDisplay = true
      } else {
        app.cancel()
      }
    case _ where region.isEmpty || mode == "draw" || didTransform: break
    case 123...126 where !stitched:
      guard e.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return }
      nudge(e.keyCode, fast: e.modifierFlags.contains(.shift))
    case 36, 76: finish(false)
    case 51, 117: deleteSelection()
    case 6 where e.modifierFlags.contains(.command): changeHistory(e.modifierFlags.contains(.shift))
    case 9 where !e.modifierFlags.contains(.command):
      tool = "tool.select"
      toolbar()
    case 8 where e.modifierFlags.contains(.command): finish(false)
    case 1 where e.modifierFlags.contains(.command): finish(true)
    case 31, 12, 35, 46:
      guard e.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return }
      let name = [31: "tool.ocr", 12: "tool.qr", 35: "tool.colorPicker", 46: "tool.magnifier"][Int(e.keyCode)]
      if let b = bar.arrangedSubviews.compactMap({ $0 as? NSButton }).first(where: {
        $0.identifier?.rawValue == name
      }) {
        action(b)
      }
    case 37 where !stitched: scroll()
    default: break
    }
  }
  func point(_ e: NSEvent) -> CGPoint {
    let p = convert(e.locationInWindow, from: nil)
    return CGPoint(
      x: max(0, min(bounds.width, p.x.rounded())), y: max(0, min(bounds.height, p.y.rounded())))
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { !stitched }

  override func mouseDown(with e: NSEvent) {
    if let surface = window as? Surface, !stitched { app.choose(surface) }
    commit()
    let p = point(e)
    if toolsReady { palette.isHidden = true }
    didTransform = false
    original = nil
    start = p
    old = region
    cursorPoint = nil
    hoverRect = .zero
    if tool == "tool.colorPicker" {
      mode = "idle"
      if let c = sampledColor(at: convert(e.locationInWindow, from: nil)), let hex = hexColor(c) {
        guard LocalClipboard.put(hex) else { return }
        showSample(hex)
        color = c
        tool = stitched ? "tool.rectangle" : ""
        toolbar()
        if let b = bar.arrangedSubviews.compactMap({ $0 as? NSButton }).first(where: {
          $0.identifier?.rawValue == "tool.colorPicker"
        }) {
          b.toolTip = L("color.copied") + hex + L("color.pickerSuffix")
        }
      }
      return
    }
    if tool == "tool.select" && region.contains(p) {
      if e.clickCount == 2
        && !marks.contains(where: { $0.frame.insetBy(dx: -5, dy: -5).contains(p) })
      {
        finish(false)
        return
      }
      selectObject(p, clicks: e.clickCount)
      toolbar()
      needsDisplay = true
      return
    }
    selected = nil
    if region.contains(p) && e.clickCount == 2 {
      if mode == "number", let last = marks.last, last.tool == "tool.number", let a = last.pts.first,
        hypot(p.x - a.x, p.y - a.y) < 5
      {
        marks.removeLast()
      }
      finish(false)
      return
    }
    if !stitched, !region.isEmpty,
      let h = handles.firstIndex(where: { hypot($0.x - p.x, $0.y - p.y) < 7 })
    {
      mode = "resize"
      handle = h
    } else if region.contains(p) && tool == "tool.text" {
      beginText(p)
      return
    } else if region.contains(p) && tool == "tool.number" {
      remember()
      let number = (marks.filter { $0.tool == "tool.number" }.compactMap { Int($0.text) }.max() ?? 0) + 1
      marks.append(Mark(tool: tool, pts: [p], color: color, text: String(number), width: thickness))
      mode = "number"
    } else if region.contains(p) && !tool.isEmpty {
      mode = "draw"
      marks.append(Mark(tool: tool, pts: [p], color: color, width: thickness))
    } else if stitched {
      mode = "idle"
      return
    } else if region.contains(p) {
      mode = "move"
    } else {
      mode = "new"
      // Prepare only the chosen display, after mouseDown returns. A quick click
      // still goes through the synchronous toolbar() path on mouseUp.
      if !long && !toolsReady {
        DispatchQueue.main.async { [weak self] in
          guard let self, self.window?.isVisible == true else { return }
          self.prepareTools()
        }
      }
      cursorPoint = p
      region = .zero
      marks = []
      history = []
      future = []
      tool = ""
    }
    if toolsReady && !stitched {
      if mode == "new" || mode == "move" || mode == "resize" {
        bar.isHidden = true
      } else if mode == "draw" {
        avoidStroke(at: p)
      }
    }
    needsDisplay = true
  }
  private func avoidStroke(at point: CGPoint) {
    // Long shots have a fixed toolbar outside the scroll viewport.
    guard !stitched, toolsReady, region.intersects(bar.frame) else { return }
    // A wider exit margin avoids flickering along the edge of the bar.
    let margin: CGFloat = bar.isHidden ? 32 : 16
    let hide = bar.frame.insetBy(dx: -margin, dy: -margin).contains(point)
    if hide != bar.isHidden { bar.isHidden = hide }
  }
  override func mouseDragged(with e: NSEvent) {
    let p = point(e)
    if mode == "new" || mode == "resize" { cursorPoint = p }
    switch mode {
    case "new": region = box(start, p)
    case "move":
      region.origin = CGPoint(
        x: max(0, min(bounds.width - old.width, old.minX + p.x - start.x)),
        y: max(0, min(bounds.height - old.height, old.minY + p.y - start.y)))
    case "resize":
      var a = old.origin
      var b = CGPoint(x: old.maxX, y: old.maxY)
      if [0, 6, 7].contains(handle) { a.x = p.x }
      if [2, 3, 4].contains(handle) { b.x = p.x }
      if [0, 1, 2].contains(handle) { a.y = p.y }
      if [4, 5, 6].contains(handle) { b.y = p.y }
      region = box(a, b)
    case "translate", "stretch": transformObject(p)
    case "draw":
      avoidStroke(at: p)
      guard !marks.isEmpty else { return }
      let i = marks.count - 1
      if marks[i].pts.count > 1 && !["tool.pen", "tool.highlight"].contains(tool) {
        marks[i].pts[1] = p
      } else {
        marks[i].pts.append(p)
      }
    default: break
    }
    needsDisplay = true
  }
  override func mouseUp(with e: NSEvent) {
    didTransform = false
    original = nil
    if mode == "draw", let last = marks.last {
      marks.removeLast()
      if last.pts.contains(where: { $0 != last.pts[0] }) {
        remember()
        marks.append(last)
      }
      mode = "idle"
    }
    if mode == "text" { return }
    cursorPoint = nil
    if mode == "new", !long, old.isEmpty {
      let end = point(e)
      if hypot(end.x-start.x, end.y-start.y) < 3, region.width < 3, region.height < 3,
         let target = targets.first(where: { $0.contains(start) }) {
        region = target
      }
    }
    guard region.width >= 3, region.height >= 3 else {
      region = .zero
      needsDisplay = true
      return
    }
    if long && mode == "new" && region.height >= 120 && region.width >= 80 {
      scroll()
      return
    }
    toolbar()
    needsDisplay = true
  }
  override func rightMouseDown(with event: NSEvent) { app.cancel() }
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
        let clip = r.intersection(region)
        if clip.isEmpty { continue }
        let k = factor
        guard
          let crop = image.cropping(
            to: CGRect(
              x: clip.minX * k, y: clip.minY * k, width: clip.width * k, height: clip.height * k)),
          let c = CGContext(
            data: nil, width: max(1, Int(clip.width / 12)), height: max(1, Int(clip.height / 12)),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { continue }
        c.draw(crop, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
        if let pix = c.makeImage() {
          NSGraphicsContext.saveGraphicsState()
          NSGraphicsContext.current?.imageInterpolation = .none
          NSImage(cgImage: pix, size: clip.size).draw(
            in: clip, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
          NSGraphicsContext.restoreGraphicsState()
        }
      default: break
      }
      path.lineWidth = m.tool == "tool.highlight" ? 8 + m.width * 3 : m.width
      path.lineJoinStyle = .round
      path.lineCapStyle = .round
      path.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
  }
  override func draw(_ dirtyRect: NSRect) {
    if stitched {
      // Never upload an entire tall image to a single display texture.
      let area = dirtyRect.integral.intersection(bounds)
      let k = factor
      if !area.isEmpty,
        let tile = image.cropping(
          to: CGRect(
            x: area.minX * k, y: area.minY * k, width: area.width * k, height: area.height * k))
      {
        NSImage(cgImage: tile, size: area.size).draw(
          in: area, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
      }
      paint()
      drawSelection()
      return
    }
    photo.draw(
      in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
    let shade = NSBezierPath(rect: bounds)
    shade.appendRect(region.isEmpty ? hoverRect : region)
    shade.windingRule = .evenOdd
    NSColor.black.withAlphaComponent(0.48).setFill()
    shade.fill()
    defer { drawLoupe() }
    if region.isEmpty {
      if !hoverRect.isEmpty {
        NSColor.systemMint.setStroke()
        let frame = NSBezierPath(rect: hoverRect.insetBy(dx: 1, dy: 1))
        frame.lineWidth = 2
        frame.stroke()
      }
      let title = long ? L("scroll.select") : L("capture.selectWindow")
      (title as NSString).draw(
        at: CGPoint(x: 32, y: 52),
        withAttributes: [.font: NSFont.boldSystemFont(ofSize: 17), .foregroundColor: NSColor.white, .backgroundColor: NSColor.black.withAlphaComponent(0.7)])
      return
    }
    paint()
    drawSelection()
    NSColor.systemMint.set()
    let outline = NSBezierPath(rect: region)
    outline.lineWidth = 2
    outline.stroke()
    for h in handles {
      NSBezierPath(ovalIn: CGRect(x: h.x - 4, y: h.y - 4, width: 8, height: 8)).fill()
    }
    let size = " \(Int(region.width*factor)) × \(Int(region.height*factor)) px "
    (size as NSString).draw(
      at: CGPoint(x: region.minX, y: max(0, region.minY - 23)),
      withAttributes: [
        .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .medium),
        .foregroundColor: NSColor.white, .backgroundColor: NSColor.black,
      ])
  }
  func render() -> CGImage? {
    commit()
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
    c.draw(
      image,
      in: CGRect(
        x: -region.minX * k, y: (region.maxY - bounds.height) * k, width: CGFloat(image.width),
        height: CGFloat(image.height)))
    c.translateBy(x: -region.minX * k, y: region.maxY * k)
    c.scaleBy(x: k, y: -k)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    paint()
    NSGraphicsContext.restoreGraphicsState()
    return c.makeImage()
  }
  func finish(_ save: Bool) {
    guard let im = outputImage() else { return }
    app.cancel()
    exportImage(im, save: save)
  }
}
