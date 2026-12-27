import AppKit
import Carbon

// While scrolling a background window, neither the selection canvas nor the
// controls necessarily receive keyboard events. Borrow Esc only for an active
// interaction in the crop. Never monitor or re-post other apps' keyboard input.
final class ScrollEscape {
  static let signature: OSType = 0x5357_4535
  private var serial: UInt32 = 0
  private var key: EventHotKeyRef?
  private var owner: pid_t?
  private var area = CGRect.null
  private var pointerMonitor: Any?
  private var activationObserver: NSObjectProtocol?
  var currentID: EventHotKeyID? {
    key == nil ? nil : EventHotKeyID(signature: Self.signature, id: serial)
  }

  func start(in rect: CGRect) {
    stop()
    area = rect
    pointerMonitor = NSEvent.addGlobalMonitorForEvents(
      matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
                 .scrollWheel, .leftMouseDragged]
    ) { [weak self] event in
      guard let self else { return }
      let point = NSEvent.mouseLocation
      guard self.area.contains(point) else { self.release(); return }
      if event.type == .scrollWheel && event.momentumPhase.isEmpty || event.type == .leftMouseDown {
        self.update(at: point, front: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                    interacting: true)
      }
    }
    activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.update(at: NSEvent.mouseLocation,
                   front: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                   interacting: false)
    }
  }

  func update(at point: CGPoint, front: pid_t?, interacting: Bool) {
    guard area.contains(point), let front, NSApp.modalWindow == nil else { release(); return }
    if owner != front { release() }
    guard interacting, key == nil, pointerMonitor != nil else { return }
    serial &+= 1
    let id = EventHotKeyID(signature: Self.signature, id: serial)
    var ref: EventHotKeyRef?
    if RegisterEventHotKey(UInt32(kVK_Escape), 0, id, GetApplicationEventTarget(),
                           UInt32(kEventHotKeyExclusive), &ref) == noErr {
      key = ref
      owner = front
    }
  }

  func accepts(_ id: EventHotKeyID, at point: CGPoint, front: pid_t?) -> Bool {
    guard id.signature == Self.signature, currentID?.id == id.id else { return false }
    update(at: point, front: front, interacting: false)
    return key != nil
  }

  private func release() {
    if let key { UnregisterEventHotKey(key) }
    key = nil
    owner = nil
  }

  func stop() {
    release()
    if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }
    if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
    pointerMonitor = nil
    activationObserver = nil
    area = .null
  }
  deinit { stop() }
}
