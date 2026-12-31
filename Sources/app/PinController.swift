import AppKit

final class PinController: NSObject {
  private var pins: [NSPanel] = []
  func pin(_ im: CGImage, scale: CGFloat, screen: NSScreen) {
    let p = FloatingShot(im, scale: scale, display: screen, offset: pins.count)
    p.orderFrontRegardless()
    pins.append(p)
    NotificationCenter.default.addObserver(
      self, selector: #selector(removePin(_:)), name: NSWindow.willCloseNotification, object: p)
  }
  @objc func removePin(_ n: Notification) {
    pins.removeAll { $0 === n.object as? NSPanel }
  }
  func refreshLanguage() {
    for case let pin as FloatingShot in pins { pin.refreshLanguage() }
  }
}
