import AppKit

final class Canvas: NSView {
  let image: CGImage, photo: NSImage, long: Bool
  var targets = [CGRect](), hoverRect = CGRect.zero
  var cursorPoint: CGPoint?
  var region = CGRect.zero, start = CGPoint.zero, old = CGRect.zero
  var document = EditorDocument()
  var marks: [Mark] {
    get { document.marks }
    set { document.marks = newValue }
    _modify { yield &document.marks }
  }
  var selected: Int? {
    get { document.selected }
    set { document.selected = newValue }
  }
  var editing: Int? {
    get { document.editing }
    set { document.editing = newValue }
  }
  var tool = "", color = NSColor.systemRed
  var thickness: CGFloat = 3
  var original: Mark?, didTransform = false
  var mode = EditorGesture.idle, handle = -1
  var decoration = Backdrop.stored
  let stitched: Bool
  var mosaicStyle: MosaicStyle = .blocks
  var mosaicBar: GlassBar?
  lazy var frostCache: NSCache<NSValue, CGImage> = {
    let cache = NSCache<NSValue, CGImage>()
    cache.totalCostLimit = 8 * 1024 * 1024
    cache.countLimit = 24
    return cache
  }()
  lazy var bar = GlassBar()
  lazy var palette: GlassBar = {
    let view = GlassBar()
    view.isHidden = true
    return view
  }()
  private var toolSize: NSSize?
  private(set) var toolsReady = false
  func prepareTools() {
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

  override func keyDown(with event: NSEvent) { handleKey(with: event) }
  override func mouseDown(with event: NSEvent) { beginCanvasDrag(with: event) }
  override func mouseDragged(with event: NSEvent) { continueCanvasDrag(with: event) }
  override func mouseUp(with event: NSEvent) { endCanvasDrag(with: event) }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { !stitched }
  override func rightMouseDown(with event: NSEvent) { app.capture.cancel() }

  private var renderer: AnnotationRenderer {
    AnnotationRenderer(image: image, region: region, bounds: bounds, factor: factor,
                       stitched: stitched, marks: marks, editing: editing, frostCache: frostCache)
  }

  func render() -> CGImage? {
    commit()
    return renderer.render(allowBitmapCopy: decoration.style == 0)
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
      renderer.paint()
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
    renderer.paint()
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
}
