import AppKit
import Carbon
import OSLog
import ScreenCaptureKit
import ServiceManagement

func captureAccessDenied(_ error: Error) -> Bool {
  let e = error as NSError
  return e.domain == SCStreamErrorDomain && e.code == SCStreamError.Code.userDeclined.rawValue
}

func alert(_ msg: String) {
  let a = NSAlert()
  a.messageText = msg
  a.runModal()
}
class Surface: NSWindow { override var canBecomeKey: Bool { true } }
class App: NSObject, NSApplicationDelegate {
  var item: NSStatusItem!
  var shelf = CaptureShelf()
  lazy var shelfMenu = NSMenu(title: L("history.title"))
  var window: Surface?
  var panel: NSPanel?
  var border: NSPanel?
  private var preview: NSPanel?
  private weak var undoTrimButton: NSButton?
  private var scrollSession = ScrollSession()
  let scrollEscape = ScrollEscape()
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
  func applicationWillTerminate(_ notification: Notification) { scrollEscape.stop() }
  private func closeHUD() {
    scrollEscape.stop()
    preview?.orderOut(nil)
    preview = nil
    scrollSession = ScrollSession()
    panel?.orderOut(nil)
    panel = nil
    border?.orderOut(nil)
    border = nil
  }
  var preferences: PreferencesWindow?
  var welcome: NSWindow?
  var pins: [NSPanel] = []
  func pin(_ im: CGImage) {
    let p = FloatingShot(im, scale: scale, display: screen, offset: pins.count)
    p.orderFrontRegardless()
    pins.append(p)
    NotificationCenter.default.addObserver(
      self, selector: #selector(removePin(_:)), name: NSWindow.willCloseNotification, object: p)
  }
  @objc func removePin(_ n: Notification) {
    pins.removeAll { $0 === n.object as? NSPanel }
  }
  var checking = false
  var conflicts = Set<Int>()
  var keys = [EventHotKeyRef]()
  var filter: SCContentFilter?
  var screen: NSScreen!
  var scale: CGFloat = 1
  var busy = false
  private let captureLog = Logger(subsystem: "studio.h8848.snipweave", category: "Capture")
  private var startup: Task<Void, Never>?
  private var deadline: DispatchWorkItem?
  private var deadlineID = 0

  // Independent of the capture task: ScreenCaptureKit may never resume an await,
  // and a structured timeout would still wait for non-cooperative child tasks.
  func stopDeadline() {
    deadlineID += 1
    deadline?.cancel()
    deadline = nil
  }
  func armDeadline(scroll: Bool, seconds: Double = 5) {
    stopDeadline()
    let id = deadlineID, generation = token
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.deadlineID == id, self.token == generation else { return }
      if scroll {
        guard self.panel != nil else { return }
      } else {
        guard self.busy, self.window == nil, self.panel == nil else { return }
      }
      self.captureLog.error("Capture timeout; scroll=\(scroll), generation=\(generation)")
      self.displayFilters.removeAll()
      if scroll && self.join != nil {
        self.stopDeadline()
        self.token += 1
        self.pauseScroll()
      } else {
        self.cancel()
        NSSound.beep()
      }
    }
    deadline = work
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
  }
  var join: Join?
  var token = 0
  var status: NSTextField!
  var previous: NSRunningApplication?
  @objc private func forgetAIKey(_ notification: Notification) {
    Task { @MainActor in AIKeySession.shared.invalidate() }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    for event in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                  NSWorkspace.sessionDidResignActiveNotification] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(forgetAIKey(_:)), name: event, object: nil)
    }
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(forgetAIKey(_:)), name: Notification.Name("com.apple.screenIsLocked"), object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(invalidateDisplays(_:)), name: NSWorkspace.didWakeNotification,
      object: nil)
    if let icon = NSImage(named: "SnipWeaveBlue") { NSApp.applicationIconImage = icon }
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = snipWeaveMenuIcon()
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, _ in
        var id = EventHotKeyID()
        guard GetEventParameter(
          event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr else { return OSStatus(eventNotHandledErr) }
        return app.routeHotKey(id)
      }, 1,
      [
        EventTypeSpec(
          eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      ], nil, nil)
    refresh()
    if CommandLine.arguments.contains("--check-screen-access") {
      let allowed = CGPreflightScreenCaptureAccess()
      captureLog.notice("Screen capture preflight allowed=\(allowed, privacy: .public); registered shortcuts=\(self.keys.count, privacy: .public)")
      Task { @MainActor in
        do {
          let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
          self.captureLog.notice("ScreenCaptureKit discovery succeeded; displays=\(content.displays.count, privacy: .public)")
        } catch {
          let failure = error as NSError
          self.captureLog.error("ScreenCaptureKit discovery failed: \(failure.domain, privacy: .public) \(failure.code, privacy: .public)")
        }
      }
    }
    Task.detached(priority: .utility) { await Recognition.warmUp() }
    if !UserDefaults.standard.bool(forKey: "welcomed") {
      UserDefaults.standard.set(true, forKey: "welcomed")
      guide()
    }
  }
  func refreshLanguage() {
    shelfMenu.title = L("history.title")
    refresh()
    for case let pin as FloatingShot in pins { pin.refreshLanguage() }
    if welcome?.isVisible == true {
      guide()
      preferences?.makeKeyAndOrderFront(nil)
    }
  }
  @objc func refresh() {
    releaseKeys()
    conflicts.removeAll()
    shelfMenu.supermenu?.items.first(where: { $0.submenu === shelfMenu })?.submenu = nil
    let m = NSMenu()
    func line(_ name: String, _ action: Selector) {
      let l = m.addItem(withTitle: name, action: action, keyEquivalent: "")
      l.target = self
    }
    for (idx, chord) in Chord.stored.enumerated() {
      let title = idx == 0 ? L("capture.area") : L("capture.scrolling")
      let ok = register(chord, idx)
      if !ok {
        conflicts.insert(idx)
        captureLog.error("Shortcut registration failed: slot=\(idx)")
      }
      line(
        title + "     " + chord.label + (ok ? "" : L("shortcut.inactive")),
        idx == 0 ? #selector(still) : #selector(longShot))
    }
    m.addItem(.separator())
    line(L("clipboard.edit"), #selector(editClipboard))
    line(L("menu.pickColor"), #selector(pickScreen))
    setupShelf(m)
    m.addItem(.separator())
    line(L("menu.settings"), #selector(showPreferences))
    m.items.last?.keyEquivalent = ","
    line(L("menu.guide"), #selector(guide))
    line(L("menu.shortcuts"), #selector(refresh))
    line(RecordingCopy.menu.text, #selector(privacy))
    line(L("menu.login"), #selector(login))
    m.items.last?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    m.addItem(.separator())
    line(L("app.about"), #selector(about))
    line(L("update.check"), #selector(checkUpdates))
    line(L("menu.quit"), #selector(quitApp))
    item.menu = m
    NSLog("SnipWeave: %@ / %@", m.items[0].title, m.items[1].title)
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if window == nil && panel == nil { showPreferences() }
    return true
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard pendingExports > 0 else { return .terminateNow }
    waitingForExports = true
    return .terminateLater
  }
  var pendingExports = 0
  var waitingForExports = false
  @objc func quitApp() { NSApp.terminate(nil) }
  @objc func login() {
    do {
      let svc = SMAppService.mainApp
      if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
      if svc.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    } catch { alert(error.localizedDescription) }
    refresh()
  }
  private var requestedAccess = false
  private var showingRecovery = false

  @objc func privacy() {
    if !CGPreflightScreenCaptureAccess() && !requestedAccess {
      requestedAccess = true
      if CGRequestScreenCaptureAccess() { return }
    }
    openRecordingSettings()
  }
  private func openRecordingSettings() {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
  }
  static func captureAccessAlert() -> NSAlert {
    let dialog = NSAlert()
    dialog.messageText = RecordingCopy.title.text
    dialog.informativeText = [
      RecordingCopy.enable.text,
      RecordingCopy.repair.text,
      RecordingCopy.historyWarning.text
    ].joined(separator: "\n\n")
    dialog.addButton(withTitle: RecordingCopy.settings.text)
    dialog.addButton(withTitle: RecordingCopy.restart.text)
    dialog.addButton(withTitle: RecordingCopy.cancel.text).keyEquivalent = "\u{1b}"
    return dialog
  }
  private func recoverCaptureAccess() {
    guard !showingRecovery else { return }
    showingRecovery = true
    defer { showingRecovery = false }
    NSApp.activate(ignoringOtherApps: true)
    let dialog = Self.captureAccessAlert()
    switch dialog.runModal() {
    case .alertFirstButtonReturn: openRecordingSettings()
    case .alertSecondButtonReturn:
      guard pendingExports == 0, window == nil, panel == nil else {
        alert(RecordingCopy.finishExport.text)
        return
      }
      // Wait for the current process to release its global shortcuts before launching.
      let helper = Process()
      helper.executableURL = URL(fileURLWithPath: "/bin/sh")
      helper.arguments = ["-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open "$2""#,
                          "restart", String(getpid()), Bundle.main.bundlePath]
      do { try helper.run(); quitApp() } catch { alert(error.localizedDescription) }
    default: break
    }
  }
  @objc func still() { begin(false, dismissMenu: true) }
  @objc func longShot() { begin(true, dismissMenu: true) }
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

  // Cache only display filters. Never reuse desktop pixels or window hit-test data.
  private var displayFilters = [CGDirectDisplayID: SCContentFilter]()
  private var filtersExcludeSelf = false

  func applicationDidChangeScreenParameters(_ notification: Notification) {
    invalidateDisplays(notification)
  }

  @objc private func invalidateDisplays(_ notification: Notification) {
    displayFilters.removeAll()
    if panel != nil && join != nil {
      token += 1 // Discard late frames from the old display configuration.
      pauseScroll()
    } else if !candidates.isEmpty || panel != nil || (busy && window == nil) {
      cancel()
    }
  }

  func begin(_ long: Bool, dismissMenu: Bool = false) {
    // Recover an abandoned pre-selection overlay, never discard an editor.
    if !candidates.isEmpty && candidates.allSatisfy({ !$0.surface.isVisible }) { cancel() }
    guard !busy, !showingRecovery, window == nil, panel == nil else {
      captureLog.notice("Blocked: busy=\(self.busy), window=\(self.window != nil), panel=\(self.panel != nil), recovery=\(self.showingRecovery)")
      return
    }
    // ScreenCaptureKit enforces permission on discovery and capture. The
    // CoreGraphics preflight is diagnostic only, not a reason to skip discovery.
    preferences?.hideForCapture()
    welcome?.orderOut(nil)
    busy = true
    previous = NSWorkspace.shared.frontmostApplication
    token += 1
    let generation = token
    armDeadline(scroll: false)
    startup = Task { @MainActor in
      guard generation == token else { return }
      defer {
        if generation == token {
          stopDeadline()
          startup = nil
          busy = false
        }
      }
      do {
        // Only menu actions need time for the system menu to disappear.
        if dismissMenu {
          try await Task.sleep(nanoseconds: 180_000_000)
          guard generation == token else { return }
        }
        let screens = NSScreen.screens.compactMap { s -> (NSScreen, CGDirectDisplayID)? in
          guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
          else { return nil }
          return (s, id.uint32Value)
        }
        let refresh = screens.contains { displayFilters[$0.1] == nil }
        // Warm area captures overlap discovery of current windows with the snapshots.
        let discovery = Task { () throws -> SCShareableContent? in
          guard refresh || !long else { return nil }
          return try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        }
        defer { discovery.cancel() }
        if refresh {
          guard let content = try await discovery.value, generation == token else { return }
          let excluded = content.applications.filter { $0.processID == getpid() }
          filtersExcludeSelf = !excluded.isEmpty
          displayFilters.removeAll()
          for display in content.displays {
            displayFilters[display.displayID] = SCContentFilter(
              display: display, excludingApplications: excluded, exceptingWindows: [])
          }
        }
        let plans = screens.compactMap { s, id -> (NSScreen, SCContentFilter, CGRect, CGFloat, CGRect)? in
          guard let f = displayFilters[id] else { return nil }
          return (s, f, CGRect(origin: .zero, size: s.frame.size), s.backingScaleFactor,
                  CGDisplayBounds(id))
        }
        var surfaces = [Surface]()
        var targets = [CGRect]()
        // Submit all captures before waiting. Keep screen order independent of completion order.
        let images = try await withThrowingTaskGroup(of: (Int, CGImage).self) { group in
          for (index, (_, f, bounds, scale, _)) in plans.enumerated() {
            group.addTask { @MainActor in
              try Task.checkCancellation()
              return (index, try await self.frame(f, bounds, scale: scale))
            }
          }
          // Build hidden windows while ScreenCaptureKit renders; keep them off screen.
          await Task.yield()
          try Task.checkCancellation()
          for (s, _, _, _, _) in plans {
            let w = Surface(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.isReleasedWhenClosed = false
            w.acceptsMouseMovedEvents = true
            surfaces.append(w)
          }
          // A failed window lookup must not discard successful area snapshots.
          if !long, let current = try? await discovery.value, generation == token {
            targets = visibleWindowRects(allowed: Set(current.windows.map { $0.windowID }))
          }
          var results = [Int: CGImage]()
          for try await (index, image) in group { results[index] = image }
          return results
        }
        guard generation == token else { return }
        // No surface may become visible until every snapshot has finished.
        var choices = [Candidate]()
        for (index, (s, f, bounds, _, displayBounds)) in plans.enumerated() {
          guard let image = images[index] else { continue }
          let w = surfaces[index]
          let v = Canvas(frame: bounds, image: image, long: long)
          if !long {
            v.targets = windowTargets(display: displayBounds, rects: targets)
          }
          w.contentView = v
          choices.append(Candidate(surface: w, display: s, source: f))
        }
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
        displayFilters.removeAll()
        previous = nil
        if captureAccessDenied(error) {
          recoverCaptureAccess()
          return
        }
        alert((L("capture.error")) + error.localizedDescription)
      }
    }
  }
  func frame(_ f: SCContentFilter, _ r: CGRect, scale: CGFloat) async throws -> CGImage {
    let c = SCStreamConfiguration()
    c.sourceRect = r
    c.width = Int(r.width * scale)
    c.height = Int(r.height * scale)
    c.showsCursor = false
    return try await SCScreenshotManager.captureImage(contentFilter: f, configuration: c)
  }
  @objc func cancel() {
    token += 1
    stopDeadline()
    startup?.cancel()
    startup = nil
    busy = false
    closeHUD()
    dismissCandidates(except: window)
    window?.orderOut(nil)
    window = nil
    join = nil
    filter = nil
    previous?.activate(options: [])
    previous = nil
  }
  #if SNIPWEAVE_TESTS
  var scrollProbe: ScrollProbe?
  #endif
  private var captureArea = CGRect.zero
  func scroll(_ r: CGRect, firstFrame: CGImage) {
    #if SNIPWEAVE_TESTS
    // Selection-only display tests have neither a filter nor a frame source.
    guard let probe = scrollProbe else { return }
    #else
    guard let initialFilter = filter else { return }
    #endif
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
    Task { @MainActor in
      #if SNIPWEAVE_TESTS
      defer { probe.ended = true }
      #else
      var liveFilter: SCContentFilter? = filtersExcludeSelf ? initialFilter : nil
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
              displayFilters.removeAll()
              pauseScroll()
              return
            }
            im = try await frame(liveFilter, r, scale: scale)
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
            displayFilters.removeAll()
            if join != nil { pauseScroll(); alert(RecordingCopy.saveScroll.text) }
            else { cancel(); recoverCaptureAccess() }
            return
          }
          if scrollSession.shouldRetry(cancelled: Task.isCancelled) {
            status.stringValue = L("scroll.retry")
            try? await Task.sleep(nanoseconds: 200_000_000)
            continue
          }
          displayFilters.removeAll()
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
    token += 1
    stopDeadline()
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
  private func pauseScroll() {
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
    token += 1
    closeHUD()
    join = nil
    filter = nil
    #if SNIPWEAVE_TESTS
    if let probe = scrollProbe { probe.images.append(im); return }
    #endif
    presentEditor(im, anchor: captureArea)
  }
  func presentEditor(_ im: CGImage, anchor: CGRect) {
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
let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
let app = App()
#if SNIPWEAVE_TESTS
if CommandLine.arguments.contains("--test") {
  testJoin()
  testExport()
  exit(0)
}
let _ = NSApplication.shared
if CommandLine.arguments.contains("--settings-test") {
  MainActor.assumeIsolated { testSettings() }
  exit(0)
}
if CommandLine.arguments.contains("--local-test") {
  Task { @MainActor in
    do { try await testLocal(); exit(0) }
    catch { print("Local test failed:", error); exit(1) }
  }
  RunLoop.main.run()
  exit(1)
}
if CommandLine.arguments.contains("--render-test") {
  testRender()
  if let path = ProcessInfo.processInfo.environment["SNIPWEAVE_EDITOR_EXAMPLE"] {
    try MainActor.assumeIsolated { try editorExample(path) }
  }
  exit(0)
}
exit(2)
#else
let ns = NSApplication.shared
ns.setActivationPolicy(.accessory)
ns.delegate = app
ns.run()
#endif
