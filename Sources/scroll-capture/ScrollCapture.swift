import AppKit
import ScreenCaptureKit

extension CaptureCoordinator {
  func closeHUD() {
    scrollEscape.stop()
    preview?.orderOut(nil)
    preview = nil
    scrollSession = ScrollSession()
    panel?.orderOut(nil)
    panel = nil
    border?.orderOut(nil)
    border = nil
  }
  func scroll(_ r: CGRect, firstFrame: CGImage) {
    #if SNIPWEAVE_TESTS
    // Selection-only display tests have neither a filter nor a frame source.
    guard let probe = scrollProbe else { return }
    #else
    guard let initialFilter = filter else { return }
    #endif
    guard session.advance(to: .scrolling) else { return }
    window?.orderOut(nil)
    window = nil
    let p = ScrollControls()
    p.level = .screenSaver
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let sf = screen.frame
    let rect = NSRect(x: sf.minX + r.minX, y: sf.maxY - r.maxY, width: r.width, height: r.height)
    captureArea = rect.offsetBy(dx: -sf.minX, dy: -sf.minY)
    let outline = NSPanel(
      contentRect: ScrollOutline.frame(around: rect), styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    outline.isOpaque = false
    outline.backgroundColor = .clear
    outline.hasShadow = false
    outline.ignoresMouseEvents = true
    outline.level = .floating
    outline.hidesOnDeactivate = false
    outline.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    outline.animationBehavior = .none
    outline.contentView = ScrollOutline(frame: CGRect(origin: .zero, size: outline.frame.size))
    border = outline
    #if !SNIPWEAVE_TESTS
    outline.orderFrontRegardless()
    #endif
    let visible = screen.visibleFrame
    let pos = rect.minY > visible.minY + 55 ? rect.minY - 53 : min(visible.maxY - 53, rect.maxY + 6)
    p.setFrameOrigin(
      NSPoint(x: max(visible.minX, min(visible.maxX - p.frame.width - 5, sf.minX + r.minX)), y: pos))
    status = NSTextField(labelWithString: L("capture.preparing"))
    status.frame = NSRect(x: 12, y: 12, width: 252, height: 22)
    status.font = .systemFont(ofSize: 12, weight: .medium)
    p.contentView?.addSubview(status)
    let undo = p.addUndoButton(target: self)
    undoTrimButton = undo
    p.addActions(target: self)
    scrollSession = ScrollSession()
    panel = p
    #if !SNIPWEAVE_TESTS
    p.makeKeyAndOrderFront(nil)
    scrollEscape.start(in: rect.insetBy(dx: -2, dy: -2))
    scrollEscape.update(at: NSEvent.mouseLocation,
                        front: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                        interacting: true)
    #endif
    let previewRect = StripPreview.placement(rect, in: screen.visibleFrame, avoiding: p.frame)
    let hud = NSPanel(
      contentRect: previewRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    hud.level = .screenSaver
    hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    hud.backgroundColor = .clear
    hud.isOpaque = false
    hud.hidesOnDeactivate = false
    hud.ignoresMouseEvents = true
    let miniature = StripPreview(frame: CGRect(origin: .zero, size: previewRect.size))
    hud.contentView = miniature
    preview = hud
    let key = token
    let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    sampling = Task { @MainActor in
      defer { if token == key { sampling = nil } }
      #if SNIPWEAVE_TESTS
      defer { probe.ended = true }
      #else
      var liveFilter: SCContentFilter? = displays.filtersExcludeSelf ? initialFilter : nil
      #endif
      var stationary = 0
      while token == key {
        do {
          let started = DispatchTime.now().uptimeNanoseconds
          let finalSample = scrollSession.isFinalSample(hasSeed: join != nil)
          armDeadline(scroll: true)
          let im: CGImage
          if join == nil {
            im = firstFrame
          } else {
            #if SNIPWEAVE_TESTS
            im = try await probe.next()
            #else
            // A menu-bar app may have had no visible windows when the
            // display filter was cached. Resolve our PID again with the HUD up.
            if liveFilter == nil {
              let content = try await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: false)
              guard token == key else { return }
              let owners = content.applications.filter { $0.processID == getpid() }
              if let display = content.displays.first(where: { $0.displayID == displayID?.uint32Value }) {
                if !owners.isEmpty {
                  liveFilter = SCContentFilter(display: display, excludingApplications: owners, exceptingWindows: [])
                } else {
                  let ids = Set([outline, p, hud].map { CGWindowID($0.windowNumber) })
                  let overlays = content.windows.filter { ids.contains($0.windowID) }
                  liveFilter = SCContentFilter(display: display, excludingWindows: overlays)
                }
              }
            }
            guard let liveFilter else {
              displays.invalidate()
              pauseScroll()
              return
            }
            im = try await displays.frame(liveFilter, r, scale: scale)
            #endif
          }
          guard token == key else { return }
          stopDeadline()
          scrollSession.receivedFrame()
          let old = join
          let (updated, msg, thumb) = await Task.detached(priority: .userInitiated) {
            () -> (Join, JoinStatus, CGImage?) in
            var current = old ?? Join(im)
            let message = old == nil ? .direction : current.add(im)
            let changed = old?.height != current.height
            return (current, message, changed ? current.thumbnail() : nil)
          }.value
          guard token == key else { return }
          join = updated
          undo.isEnabled = updated.canUndoTrim && scrollSession.canUndo
          if let thumb {
            miniature.update(thumb, height: updated.height, visible: im.height)
            #if !SNIPWEAVE_TESTS
            if !hud.isVisible { hud.orderFrontRegardless() }
            #endif
          }
          let warning = msg.isWarning
          status.textColor = warning ? .systemOrange : .labelColor
          let localized = msg.localized
          status.stringValue = warning ? localized : "\(updated.height) px · " + localized
          if finalSample {
            openEditor()
            return
          }
          // Budget for the whole frame, not a fixed delay after matching.
          // Back off while stationary, and never queue overlapping snapshots.
          stationary = (msg == .direction || msg == .noMatch) && old != nil ? stationary + 1 : 0
          let budget: UInt64 = stationary >= 6 ? 85_000_000 : 33_000_000
          let elapsed = DispatchTime.now().uptimeNanoseconds - started
          if scrollSession.shouldPace && elapsed < budget {
            try await Task.sleep(nanoseconds: budget - elapsed)
          }
        } catch {
          guard token == key else { return }
          stopDeadline()
          if captureAccessDenied(error) {
            displays.invalidate()
            if join != nil { pauseScroll(); alert(RecordingCopy.saveScroll.text) }
            else { cancel(); recoverCaptureAccess() }
            return
          }
          if scrollSession.shouldRetry(cancelled: Task.isCancelled) {
            status.stringValue = L("scroll.retry")
            try? await Task.sleep(nanoseconds: 200_000_000)
            continue
          }
          displays.invalidate()
          if join != nil {
            pauseScroll()
          } else {
            cancel()
            alert(error.localizedDescription)
          }
          return
        }
      }
    }
  }
  @objc func undoTrim() {
    guard panel != nil, scrollSession.canUndo, join?.undoTrim() == true, let restored = join else { return }
    // The underlying page is still scrolled up. Freeze the restored image,
    // including against an already queued frame or a final sample on Done.
    invalidateSampling()
    scrollSession.freeze()
    undoTrimButton?.isEnabled = false
    if let thumb = restored.thumbnail(), let view = preview?.contentView as? StripPreview {
      view.update(thumb, height: restored.height, visible: restored.last.height)
    } else {
      preview?.orderOut(nil)
    }
    status.textColor = .labelColor
    status.stringValue = "\(restored.height) px · " + L("scroll.restored")
    let generation = token
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
      guard let self, self.token == generation, self.panel != nil else { return }
      self.status.stringValue = L("scroll.savedTrim")
    }
  }
  func pauseScroll() {
    stopDeadline()
    let action = scrollSession.interrupt()
    border?.orderOut(nil)
    preview?.orderOut(nil)
    // The original display may have been unplugged while we were sampling.
    let number = NSDeviceDescriptionKey("NSScreenNumber")
    let id = screen?.deviceDescription[number] as? NSNumber
    if let target = NSScreen.screens.first(where: { ($0.deviceDescription[number] as? NSNumber) == id })
        ?? NSScreen.main ?? NSScreen.screens.first {
      screen = target
      if let panel, !target.visibleFrame.contains(panel.frame) {
        panel.setFrameOrigin(CGPoint(x: target.visibleFrame.midX - panel.frame.width / 2,
                                    y: target.visibleFrame.midY - panel.frame.height / 2))
      }
    }
    status.textColor = .systemOrange
    status.stringValue = L("scroll.interrupted")
    if action == .showEditor { openEditor() }
  }
  @objc func done() {
    guard panel != nil else { return }
    if scrollSession.requestFinish() == .showEditor { openEditor(); return }
    undoTrimButton?.isEnabled = false
    status.stringValue = L("scroll.finishing")
  }
  private func openEditor() {
    guard let im = join?.finish() else {
      scrollSession.freeze()
      status.stringValue = L("scroll.failed")
      return
    }
    guard !captureArea.isEmpty else { return }
    invalidateSampling()
    closeHUD()
    join = nil
    filter = nil
    #if SNIPWEAVE_TESTS
    if let probe = scrollProbe { probe.images.append(im); session.end(); return }
    #endif
    presentEditor(im, anchor: captureArea)
  }
}
