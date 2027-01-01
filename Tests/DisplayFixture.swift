import AppKit

// Opt-in desktop QA only. Never read the clipboard until a new copy is explicitly requested.
final class DisplayPattern: NSView {
  var portrait = false
  private var offset = 0
  override var isFlipped: Bool { true }
  override func scrollWheel(with event: NSEvent) {
    if event.scrollingDeltaY != 0 {
      offset += 80
      needsDisplay = true
      print("SHIFT", offset); fflush(stdout)
    }
  }
  override func draw(_ dirtyRect: NSRect) {
    let base = portrait ? NSColor.blue : NSColor.red
    base.setFill()
    bounds.fill()
    for y in stride(from: 0, to: Int(bounds.height), by: 8) {
      let i = (y + offset) / 8
      let x = CGFloat((i * i * 17 + i * 83) % 210)
      NSColor.white.setFill()
      NSRect(x: bounds.midX - 130 + x, y: CGFloat(y), width: 50, height: 5).fill()
    }
  }
}

@MainActor func runDisplayFixture() {
  let screens = NSScreen.screens
  precondition(screens.count == 2)
  var windows = [NSWindow]()
  for screen in screens {
    let f = screen.frame
    let r = NSRect(x: f.midX - 440, y: f.midY - 340, width: 880, height: 680)
    let w = NSWindow(contentRect: r, styleMask: .borderless, backing: .buffered, defer: false)
    w.level = .statusBar  // Above the system Dock overlay, below capture tools.
    let v = DisplayPattern(frame: NSRect(origin: .zero, size: r.size))
    v.portrait = f.height > f.width
    w.contentView = v
    w.orderFrontRegardless()
    windows.append(w)
    print("MARK", Int(f.midX), Int(screens[0].frame.maxY - f.midY), Int(screen.backingScaleFactor),
          v.portrait ? "blue" : "red")
  }
  fflush(stdout)
  DispatchQueue.main.asyncAfter(deadline: .now() + 120) { exit(0) }
  withExtendedLifetime(windows) { NSApp.run() }
}
