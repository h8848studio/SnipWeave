import AppKit
import Carbon
import ScreenCaptureKit
import ServiceManagement

func alert(_ msg: String) {
  let a = NSAlert()
  a.messageText = msg
  a.runModal()
}
class Surface: NSWindow { override var canBecomeKey: Bool { true } }
class App: NSObject, NSApplicationDelegate {
  var item: NSStatusItem!
  var shelf = CaptureShelf()
  lazy var shelfMenu = NSMenu(title: L("截图历史"))
  var window: Surface?
  var panel: NSPanel?
  var border: NSPanel?
  private var preview: NSPanel?
  private var finishRequested = false
  private var samplingStopped = false
  private func closeHUD() {
    preview?.orderOut(nil)
    preview = nil
    samplingStopped = false
    finishRequested = false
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
  var join: Join?
  var token = 0
  var status: NSTextField!
  var previous: NSRunningApplication?
  func applicationDidFinishLaunching(_ notification: Notification) {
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
        GetEventParameter(
          event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &id)
        if id.signature == 0x534E_4150 { app.begin(id.id == 2) }
        return noErr
      }, 1,
      [
        EventTypeSpec(
          eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      ], nil, nil)
    refresh()
    Task.detached(priority: .utility) { await Recognition.warmUp() }
    if !UserDefaults.standard.bool(forKey: "welcomed") {
      UserDefaults.standard.set(true, forKey: "welcomed")
      guide()
    }
  }
  func refreshLanguage() {
    shelfMenu.title = L("截图历史")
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
      let title = idx == 0 ? L("区域截图") : L("滚动长截图")
      let ok = register(chord, idx)
      if !ok { conflicts.insert(idx) }
      line(
        title + "     " + chord.label + (ok ? "" : L("（未注册）")),
        idx == 0 ? #selector(still) : #selector(longShot))
    }
    m.addItem(.separator())
    line(L("编辑剪贴板图片…"), #selector(editClipboard))
    line(L("屏幕取色 · 复制 HEX"), #selector(pickScreen))
    setupShelf(m)
    m.addItem(.separator())
    line(L("偏好设置…"), #selector(showPreferences))
    m.items.last?.keyEquivalent = ","
    line(L("使用指南"), #selector(guide))
    line(L("重新注册快捷键"), #selector(refresh))
    line(L("屏幕录制权限…"), #selector(privacy))
    line(L("登录时启动"), #selector(login))
    m.items.last?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    m.addItem(.separator())
    line(L("关于 SnipWeave"), #selector(about))
    line(L("检查更新…"), #selector(checkUpdates))
    line(L("退出 SnipWeave"), #selector(quitApp))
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
  @objc func privacy() {
    if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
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
    guard !busy, window == nil, panel == nil else { return }
    guard CGPreflightScreenCaptureAccess() else {
      privacy()
      return
    }
    preferences?.orderOut(nil)
    welcome?.orderOut(nil)
    busy = true
    previous = NSWorkspace.shared.frontmostApplication
    let generation = token
    Task { @MainActor in
      defer { if generation == token { busy = false } }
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
          for (s, _, _, _, _) in plans {
            let w = Surface(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.isReleasedWhenClosed = false
            w.acceptsMouseMovedEvents = true
            surfaces.append(w)
          }
          // A failed window lookup must not discard successful area snapshots.
          if !long, let current = try? await discovery.value {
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
        guard !choices.isEmpty else {
          previous = nil
          alert(L("未找到当前显示器"))
          return
        }
        stage(choices, pointer: NSEvent.mouseLocation)
      } catch {
        guard generation == token else { return }
        displayFilters.removeAll()
        previous = nil
        alert((UILanguage.english ? "Capture failed: " : "截图失败：") + error.localizedDescription)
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
  private var captureArea = CGRect.zero
  func scroll(_ r: CGRect) {
    guard let f = filter else { return }
    window?.orderOut(nil)
    window = nil
    previous?.activate(options: [])
    let p = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 460, height: 46),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = .screenSaver
    p.hidesOnDeactivate = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let sf = screen.frame
    let rect = NSRect(x: sf.minX + r.minX, y: sf.maxY - r.maxY, width: r.width, height: r.height)
    captureArea = rect.offsetBy(dx: -sf.minX, dy: -sf.minY)
    let outline = NSPanel(
      contentRect: rect.insetBy(dx: -2, dy: -2), styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    outline.isOpaque = false
    outline.backgroundColor = .clear
    outline.hasShadow = false
    outline.ignoresMouseEvents = true
    outline.level = .floating
    outline.hidesOnDeactivate = false
    outline.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    outline.contentView?.wantsLayer = true
    outline.contentView?.layer?.borderWidth = 2
    outline.contentView?.layer?.borderColor = NSColor.systemMint.cgColor
    border = outline
    outline.orderFrontRegardless()
    let visible = screen.visibleFrame
    let pos = rect.minY > visible.minY + 55 ? rect.minY - 53 : min(visible.maxY - 53, rect.maxY + 6)
    p.setFrameOrigin(
      NSPoint(x: max(visible.minX, min(visible.maxX - 465, sf.minX + r.minX)), y: pos))
    status = NSTextField(labelWithString: L("准备中…"))
    status.frame = NSRect(x: 12, y: 12, width: 252, height: 22)
    status.font = .systemFont(ofSize: 12, weight: .medium)
    p.contentView?.addSubview(status)
    for (i, t) in [L("取消"), L("结束并编辑")].enumerated() {
      let b = NSButton(title: t, target: self, action: i == 0 ? #selector(cancel) : #selector(done))
      b.frame = NSRect(x: 264 + i * 72, y: 7, width: i == 0 ? 72 : 120, height: 32)
      p.contentView?.addSubview(b)
    }
    panel = p
    p.orderFrontRegardless()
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
    Task { @MainActor in
      var failures = 0
      while token == key {
        do {
          let finalSample = finishRequested
          let im = try await frame(f, r, scale: scale)
          guard token == key else { return }
          failures = 0
          let old = join
          let (updated, msg, thumb) = await Task.detached(priority: .userInitiated) {
            () -> (Join, String, CGImage?) in
            var current = old ?? Join(im)
            let message = old == nil ? "下滚拼接 · 上滚裁剪" : current.add(im)
            let changed = old?.height != current.height
            return (current, message, changed ? current.thumbnail() : nil)
          }.value
          guard token == key else { return }
          join = updated
          if let thumb {
            miniature.update(thumb, height: updated.height, visible: im.height)
            if !hud.isVisible { hud.orderFrontRegardless() }
          }
          let warning = msg.contains("未匹配") || msg.contains("失败") || msg.contains("上限")
          status.textColor = warning ? .systemOrange : .labelColor
          let localized = msg.hasPrefix("已裁掉 ") ? L("已裁掉 ") + msg.dropFirst(4) : L(msg)
          status.stringValue = warning ? localized : "\(updated.height) px · " + localized
          if finalSample {
            openEditor()
            return
          }
          if !finishRequested { try await Task.sleep(nanoseconds: 100_000_000) }
        } catch {
          guard token == key else { return }
          failures += 1
          if !finishRequested && failures <= 2 && !Task.isCancelled {
            status.stringValue = L("取帧失败，正在重试…")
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
  private func pauseScroll() {
    samplingStopped = true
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
    status.stringValue = L("采集中断，可编辑已截内容")
    if finishRequested { openEditor() }
  }
  @objc func done() {
    guard panel != nil else { return }
    if samplingStopped { openEditor(); return }
    // Finish on a fresh sample, not the last frame before the click.
    finishRequested = true
    status.stringValue = L("正在完成…")
  }
  private func openEditor() {
    guard let im = join?.finish() else {
      samplingStopped = true
      finishRequested = false
      status.stringValue = L("无法合成长图，请重试")
      return
    }
    guard !captureArea.isEmpty else { return }
    token += 1
    closeHUD()
    join = nil
    filter = nil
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
