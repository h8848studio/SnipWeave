import AppKit

// Keep the entire stroke outside the source rect, even if the filter is
// being refreshed. Avoid implicit layer and panel resize animations.
final class ScrollOutline: NSView {
  static func frame(around region: CGRect) -> CGRect {
    region.insetBy(dx: -3, dy: -3)
  }
  override func draw(_ dirtyRect: NSRect) {
    NSColor.systemMint.setStroke()
    let line = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
    line.lineWidth = 2
    line.stroke()
  }
}

// Clicking the controls restores local keyboard handling. Command-Z
// always stays local; an unfocused page uses ScrollEscape for Esc.
final class ScrollControls: NSPanel {
  override var canBecomeKey: Bool { true }

  convenience init() {
    self.init(contentRect: NSRect(x: 0, y: 0, width: 566, height: 46),
              styleMask: .borderless, backing: .buffered, defer: false)
    animationBehavior = .none
    becomesKeyOnlyIfNeeded = false
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
  }

  private weak var session: CaptureCoordinator?
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, event.keyCode == 53,
       event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
       let session, session.panel === self, NSApp.modalWindow == nil {
      session.cancel()
      return
    }
    if event.type == .leftMouseDown && event.locationInWindow.x < 264 {
      NSApp.activate(ignoringOtherApps: true)
      makeKey()
    }
    super.sendEvent(event)
  }

  func addActions(target: CaptureCoordinator) {
    session = target
    let cancel = NSButton(title: L("tool.cancel"), target: target, action: #selector(CaptureCoordinator.cancel))
    cancel.keyEquivalent = "\u{1b}"
    cancel.keyEquivalentModifierMask = []
    cancel.frame = NSRect(x: 370, y: 7, width: 72, height: 32)
    contentView?.addSubview(cancel)
    let done = NSButton(title: L("scroll.finish"), target: target, action: #selector(CaptureCoordinator.done))
    done.frame = NSRect(x: 442, y: 7, width: 120, height: 32)
    contentView?.addSubview(done)
  }

  func addUndoButton(target: CaptureCoordinator) -> NSButton {
    let button = NSButton(title: L("scroll.undoTrim"), target: target, action: #selector(CaptureCoordinator.undoTrim))
    button.frame = NSRect(x: 264, y: 7, width: 106, height: 32)
    button.isEnabled = false
    button.keyEquivalent = "z"
    button.keyEquivalentModifierMask = .command
    button.toolTip = L("scroll.undoHint")
    contentView?.addSubview(button)
    return button
  }
}

// The HUD never accepts focus or mouse events. The capture filter excludes
// SnipWeave, including when a full-width selection leaves no outside space.
final class StripPreview: NSView {
  private var thumbnail: NSImage?
  private var fraction: CGFloat = 1
  private var pixels = 0
  private var reversing = false
  static func placement(_ rect: CGRect, in screen: CGRect, avoiding controls: CGRect) -> CGRect {
    let safe = screen.insetBy(dx: 10, dy: 10)
    let right = safe.maxX - rect.maxX - 10
    let left = rect.minX - safe.minX - 10
    let width = min(164, max(110, max(right, left)))
    let x: CGFloat
    if right >= width {
      x = rect.maxX + 10
    } else if left >= width {
      x = rect.minX - width - 10
    } else {
      x = safe.maxX - width
    }
    let h = min(safe.height, max(220, min(600, rect.height + 56)))
    var result = CGRect(
      x: x, y: max(safe.minY, min(rect.maxY - h, safe.maxY - h)), width: width, height: h)
    if result.intersects(controls) {
      let lower = controls.minY - safe.minY
      let upper = safe.maxY - controls.maxY
      result.size.height = min(h, max(lower, upper) - 10)
      result.origin.y = upper > lower ? controls.maxY + 10 : controls.minY - result.height - 10
    }
    return result.integral
  }
  func update(_ image: CGImage, height: Int, visible: Int) {
    reversing = pixels > height
    pixels = height
    fraction = CGFloat(visible) / CGFloat(height)
    thumbnail = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    needsDisplay = true
  }
  override func draw(_ dirtyRect: NSRect) {
    guard let im = thumbnail else { return }
    let bg = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
    NSColor(white: 0.09, alpha: 0.96).setFill()
    bg.fill()
    NSColor.white.withAlphaComponent(0.2).setStroke()
    bg.stroke()
    let inset = bounds.insetBy(dx: 10, dy: 30)
    let k = min(inset.width / im.size.width, inset.height / im.size.height)
    let size = NSSize(width: im.size.width * k, height: im.size.height * k)
    let rect = CGRect(
      x: bounds.midX - size.width / 2, y: inset.maxY - size.height, width: size.width,
      height: size.height)
    im.draw(in: rect)
    let tint: NSColor = reversing ? .systemOrange : .systemMint
    let cursor = CGRect(
      x: rect.minX, y: rect.minY, width: rect.width, height: max(2, rect.height * fraction))
    tint.withAlphaComponent(0.12).setFill()
    cursor.fill()
    tint.setStroke()
    let box = NSBezierPath(rect: cursor)
    box.lineWidth = 2
    box.stroke()
    let title = (reversing ? L("scroll.trimming") : L("scroll.preview")) as NSString
    title.draw(
      at: CGPoint(x: 10, y: bounds.height - 23),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: tint,
      ])
    ("\(pixels) px" as NSString).draw(
      at: CGPoint(x: 10, y: 8),
      withAttributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
        .foregroundColor: NSColor.white,
      ])
  }
}
