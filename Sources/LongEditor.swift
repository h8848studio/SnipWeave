import AppKit

// A separate, click-through outline stays above the scroll view's document.
private final class ViewportOutline: NSView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
    path.lineWidth = 3
    NSColor(calibratedRed: 0.05, green: 0.88, blue: 0.64, alpha: 1).setStroke()
    path.stroke()
  }
}

// Keep the selection in full-image coordinates; scroll only its viewport.
final class LongEditor: NSView {
  let canvas: Canvas
  let viewport = NSScrollView()
  init(frame: CGRect, image: CGImage, scale: CGFloat, anchor: CGRect) {
    let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
    canvas = Canvas(
      frame: CGRect(origin: .zero, size: size), image: image, long: false, stitched: true)
    super.init(frame: frame)
    canvas.region = canvas.bounds
    canvas.tool =
      (UserDefaults.standard.stringArray(forKey: "hiddenTools") ?? []).contains("矩形") ? "选择" : "矩形"
    let width = min(size.width, bounds.width)
    let height = min(size.height, anchor.height, bounds.height - 104)
    let x = min(max(0, anchor.minX), bounds.width - width)
    let y = max(64, min(anchor.maxY - height, bounds.height - height - 40))
    viewport.frame = CGRect(x: x, y: y, width: width, height: height)
    viewport.hasVerticalScroller = true
    viewport.scrollerStyle = .overlay
    viewport.autohidesScrollers = true
    viewport.drawsBackground = false
    viewport.documentView = canvas
    viewport.verticalScrollElasticity = .none
    addSubview(viewport)
    addSubview(ViewportOutline(frame: viewport.frame.insetBy(dx: -2, dy: -2).intersection(bounds)))
    viewport.contentView.scroll(to: .zero)
    viewport.reflectScrolledClipView(viewport.contentView)
    let bar = canvas.bar
    bar.removeFromSuperview()
    addSubview(bar)
    canvas.toolbar()
    let sz = bar.fittingSize
    bar.frame = CGRect(
      x: max(0, min(bounds.width - sz.width, viewport.frame.maxX - sz.width)), y: y - sz.height - 8,
      width: sz.width, height: sz.height)
    let tip = NSTextField(
      labelWithString: "  \(image.width) × \(image.height) px   ·   " + (UILanguage.english ? "Scroll to view · Drag to draw · Double-click to copy all  " : "滚动查看 · 拖动画框 · 双击复制整张  "))
    tip.font = .systemFont(ofSize: 13, weight: .medium)
    tip.textColor = .white
    tip.drawsBackground = true
    tip.backgroundColor = NSColor.black.withAlphaComponent(0.8)
    tip.sizeToFit()
    tip.setFrameOrigin(
      CGPoint(x: min(x, bounds.width - tip.frame.width), y: viewport.frame.maxY + 8))
    addSubview(tip)
  }
  required init?(coder: NSCoder) { fatalError() }
}
