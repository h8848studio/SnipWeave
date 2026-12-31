import AppKit
import Carbon
import OSLog
import ScreenCaptureKit

class Surface: NSWindow { override var canBecomeKey: Bool { true } }

final class CaptureCoordinator: NSObject {
  let prepare: () -> Void
  private let recovering: () -> Bool
  let recoverCaptureAccess: () -> Void

  init(prepare: @escaping () -> Void, recovering: @escaping () -> Bool,
       recover: @escaping () -> Void) {
    self.prepare = prepare
    self.recovering = recovering
    self.recoverCaptureAccess = recover
    super.init()
  }

  #if SNIPWEAVE_TESTS
  convenience init(testing: Void) {
    self.init(prepare: {}, recovering: { false }, recover: {})
  }
  #endif

  var session = CaptureSession()
  var token: Int { session.generation }
  var isIdle: Bool { session.phase == .idle && window == nil && panel == nil }
  var busy: Bool { session.phase == .preparing || session.phase == .pickingColor }
  var window: Surface?
  var panel: NSPanel?
  var border: NSPanel?
  var preview: NSPanel?
  weak var undoTrimButton: NSButton?
  var scrollSession = ScrollSession()
  let scrollEscape = ScrollEscape()
  var filter: SCContentFilter?
  var screen: NSScreen!
  var scale: CGFloat = 1
  let captureLog = Logger(subsystem: "studio.h8848.snipweave", category: "Capture")
  private var startup: Task<Void, Never>?
  let deadline = CaptureDeadline()
  var join: Join?
  var status: NSTextField!
  var previous: NSRunningApplication?
  #if SNIPWEAVE_TESTS
  var scrollProbe: ScrollProbe?
  #endif
  var captureArea = CGRect.zero
  let displays = DisplayCapture()
  var sampling: Task<Void, Never>?

  func invalidateSampling() {
    session.invalidate()
    sampling?.cancel()
    sampling = nil
    stopDeadline()
  }

  func routeHotKey(_ id: EventHotKeyID) -> OSStatus {
    if id.signature == ScrollEscape.signature {
      return routeScrollEscape(id, at: NSEvent.mouseLocation,
                                front: NSWorkspace.shared.frontmostApplication?.processIdentifier)
    }
    guard id.signature == 0x534E_4150, id.id == 1 || id.id == 2 else {
      return OSStatus(eventNotHandledErr)
    }
    begin(id.id == 2)
    return noErr
  }
  func routeScrollEscape(_ id: EventHotKeyID, at point: CGPoint, front: pid_t?) -> OSStatus {
    guard panel != nil, scrollEscape.accepts(id, at: point, front: front) else {
      return OSStatus(eventNotHandledErr)
    }
    cancel()
    return noErr
  }
  // Retain all overlays until the first press, not just the one with keyboard focus.
  struct Candidate {
    let surface: Surface
    let display: NSScreen
    let source: SCContentFilter?
  }
  private(set) var candidates: [Candidate] = []

  func stage(_ choices: [Candidate], pointer: CGPoint) {
    guard let active = choices.first(where: { $0.display.frame.contains(pointer) }) ?? choices.first
    else { return }
    guard session.advance(to: .selecting) else { return }
    candidates = choices
    window = active.surface
    for choice in choices {
      let w = choice.surface
      w.makeFirstResponder(w.contentView)
      if w !== active.surface { w.orderFrontRegardless() }
    }
    NSApp.activate(ignoringOtherApps: true)
    active.surface.makeKeyAndOrderFront(nil)
    if let v = active.surface.contentView as? Canvas {
      v.hover(at: v.convert(active.surface.convertPoint(fromScreen: pointer), from: nil))
    }
  }

  func choose(_ w: Surface) {
    guard let choice = candidates.first(where: { $0.surface === w }) else { return }
    guard session.advance(to: .editing) else { return }
    screen = choice.display
    scale = choice.display.backingScaleFactor
    filter = choice.source
    window = w
    w.makeKey()
    w.makeFirstResponder(w.contentView)
    dismissCandidates(except: w)
  }

  private func dismissCandidates(except keep: Surface? = nil) {
    let pending = candidates
    candidates.removeAll()
    for choice in pending where choice.surface !== keep { choice.surface.orderOut(nil) }
  }

  @objc func invalidateDisplays(_ notification: Notification) {
    displays.invalidate()
    if panel != nil && join != nil {
      invalidateSampling()
      pauseScroll()
    } else if !candidates.isEmpty || panel != nil || (busy && window == nil) {
      cancel()
    }
  }

  func begin(_ long: Bool, dismissMenu: Bool = false) {
    // Recover an abandoned pre-selection overlay, never discard an editor.
    if !candidates.isEmpty && candidates.allSatisfy({ !$0.surface.isVisible }) { cancel() }
    guard isIdle, !recovering(), let generation = session.begin() else {
      captureLog.notice("Blocked: busy=\(self.busy), window=\(self.window != nil), panel=\(self.panel != nil), recovery=\(self.recovering())")
      return
    }
    // ScreenCaptureKit enforces permission on discovery and capture. The
    // CoreGraphics preflight is diagnostic only, not a reason to skip discovery.
    prepare()
    previous = NSWorkspace.shared.frontmostApplication
    armDeadline(scroll: false)
    startup = Task { @MainActor in
      guard generation == token else { return }
      defer {
        if generation == token {
          stopDeadline()
          startup = nil
          session.finishPreparation(generation)
        }
      }
      do {
        // Only menu actions need time for the system menu to disappear.
        if dismissMenu {
          try await Task.sleep(nanoseconds: 180_000_000)
          guard generation == token else { return }
        }
        let choices = try await displays.candidates(long: long)
        guard generation == token else { return }
        stopDeadline()
        guard !choices.isEmpty else {
          previous = nil
          alert(L("capture.noDisplay"))
          return
        }
        captureLog.notice("Capture ready; displays=\(choices.count, privacy: .public)")
        stage(choices, pointer: NSEvent.mouseLocation)
      } catch {
        guard generation == token else { return }
        stopDeadline()
        captureLog.error("Capture failed: domain=\((error as NSError).domain, privacy: .public) code=\((error as NSError).code, privacy: .public)")
        displays.invalidate()
        previous = nil
        if captureAccessDenied(error) {
          recoverCaptureAccess()
          return
        }
        alert((L("capture.error")) + error.localizedDescription)
      }
    }
  }
  @objc func cancel() {
    session.end()
    sampling?.cancel()
    sampling = nil
    stopDeadline()
    startup?.cancel()
    startup = nil
    closeHUD()
    dismissCandidates(except: window)
    window?.orderOut(nil)
    window = nil
    join = nil
    filter = nil
    previous?.activate(options: [])
    previous = nil
  }
}
