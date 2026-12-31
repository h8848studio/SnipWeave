import AppKit

final class FloatingShot: NSPanel {
  let original: CGImage
  let base: CGSize
  var zoom: CGFloat = 1
  init(_ image: CGImage, scale: CGFloat, display: NSScreen, offset: Int) {
    original = image
    base = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
    super.init(
      contentRect: NSRect(
        origin: display.visibleFrame.origin, size: NSSize(width: 120, height: 100)),
      styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    isFloatingPanel = true
    level = UserDefaults.standard.object(forKey: "pinTop") as? Bool == false ? .normal : .floating
    let opacity = UserDefaults.standard.double(forKey: "pinOpacity")
    alphaValue = opacity > 0 ? min(1, max(0.25, opacity)) : 1
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let picture = PinImage(frame: CGRect(origin: .zero, size: base))
    picture.image = NSImage(cgImage: image, size: base)
    picture.imageScaling = .scaleProportionallyUpOrDown
    contentView = picture
    let area = display.visibleFrame
    setFrameOrigin(CGPoint(x: area.midX - 60, y: area.midY - 50))
    resize(fitted(area), in: area)
    let d = CGFloat(offset % 7) * 18
    setFrameOrigin(
      CGPoint(x: min(frame.minX + d, area.maxX - frame.width), y: max(area.minY, frame.minY - d)))
  }
  func fitted(_ area: CGRect) -> CGFloat {
    min(1, min(area.width * 0.76 / base.width, area.height * 0.76 / base.height))
  }
  func resize(_ requested: CGFloat, in area: CGRect) {
    let upper = min(5, min((area.width - 8) / base.width, (area.height - 50) / base.height))
    zoom = min(upper, max(min(1, 56 / max(base.width, base.height)), requested))
    let size = CGSize(width: max(90, base.width * zoom), height: max(16, base.height * zoom))
    var r = frameRect(forContentRect: NSRect(origin: .zero, size: size))
    r.origin = CGPoint(
      x: min(area.maxX - r.width, max(area.minX, frame.midX - r.width / 2)),
      y: min(area.maxY - r.height, max(area.minY, frame.midY - r.height / 2)))
    setFrame(r, display: true)
    refreshLanguage()
  }
  func refreshLanguage() {
    contentView?.toolTip = L("pin.gestures")
    title = L("tool.pin") + " · \(Int((zoom*100).rounded()))%"
  }
  var area: CGRect { (screen ?? NSScreen.main!).visibleFrame }
  func context() -> NSMenu {
    let m = NSMenu()
    func add(_ caption: String, _ tag: Int, _ checked: Bool = false) {
      let i = m.addItem(withTitle: caption, action: #selector(command(_:)), keyEquivalent: "")
      i.target = self
      i.tag = tag
      i.state = checked ? .on : .off
    }
    add(L("pin.copy"), 1)
    add(L("pin.saveAs"), 2)
    m.addItem(.separator())
    add(L("pin.top"), 3, level == .floating)
    add(L("pin.fit"), 4)
    add(L("pin.zoomIn"), 5)
    add(L("pin.zoomOut"), 6)
    m.addItem(.separator())
    for n in [100, 80, 60, 40, 25] { add(L("pin.opacity") + " \(n)%", n, Int((alphaValue * 100).rounded()) == n) }
    m.addItem(.separator())
    add(L("pin.close"), 7)
    return m
  }
  @objc func command(_ item: NSMenuItem) {
    switch item.tag {
    case 1: app.exports.exportImage(original)
    case 2: app.exports.exportImage(original, save: true)
    case 3: level = level == .floating ? .normal : .floating
    case 4: resize(fitted(area), in: area)
    case 5: resize(zoom * 1.25, in: area)
    case 6: resize(zoom / 1.25, in: area)
    case 7: close()
    default: alphaValue = CGFloat(item.tag) / 100
    }
  }
}
final class PinImage: NSImageView {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) {
    guard let p = window as? FloatingShot else { return }
    if e.clickCount == 2 {
      let fit = p.fitted(p.area)
      p.resize(abs(p.zoom - fit) < 0.001 ? (fit == 1 ? 0.5 : 1) : fit, in: p.area)
    } else {
      p.performDrag(with: e)
    }
  }
  override func scrollWheel(with e: NSEvent) {
    guard let p = window as? FloatingShot else { return }
    let dy = e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.006 : 0.10)
    p.resize(p.zoom * exp(min(0.25, max(-0.25, dy))), in: p.area)
  }
  override func magnify(with e: NSEvent) {
    guard let p = window as? FloatingShot else { return }
    p.resize(p.zoom * (1 + e.magnification), in: p.area)
  }
  override func menu(for event: NSEvent) -> NSMenu? { (window as? FloatingShot)?.context() }
  override func rightMouseDown(with event: NSEvent) {
    if let m = menu(for: event) { NSMenu.popUpContextMenu(m, with: event, for: self) }
  }
}
