import AppKit

extension CaptureCoordinator {
  func presentEditor(_ im: CGImage, anchor: CGRect) {
    guard session.advance(to: .editing) else { return }
    let w = Surface(
      contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.level = .screenSaver
    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    w.isOpaque = false
    w.backgroundColor = NSColor.black.withAlphaComponent(0.56)
    let host = LongEditor(
      frame: CGRect(origin: .zero, size: screen.frame.size), image: im, scale: scale,
      anchor: anchor)
    window = w
    w.contentView = host
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    w.makeFirstResponder(host.canvas)
  }
}
