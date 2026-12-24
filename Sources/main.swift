import AppKit
import Carbon
import ScreenCaptureKit
import ServiceManagement

func alert(_ msg: String) {
  let a = NSAlert()
  a.messageText = msg
  a.runModal()
}
func exportImage(_ image: CGImage, save: Bool = false) {
  let rep = NSBitmapImageRep(cgImage: image)
  guard let png = rep.representation(using: .png, properties: [:]) else {
    alert(L("图像转换失败"))
    return
  }
  if save {
    let p = NSSavePanel()
    p.allowedContentTypes = [.png]
    p.nameFieldStringValue = "SnapBar-\(Int(Date().timeIntervalSince1970)).png"
    if p.runModal() == .OK, let url = p.url {
      do {
        try png.write(to: url, options: .atomic)
        app.record(image, png)
      } catch { alert(error.localizedDescription) }
    }
  } else {
    if LocalClipboard.putPNG(png) { app.record(image, png) } else { alert(L("无法写入剪贴板")) }
  }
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
  private func closeHUD() {
    preview?.orderOut(nil)
    preview = nil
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
  @objc func guide() {
    if welcome == nil {
      let w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled, .closable],
        backing: .buffered, defer: false)
      w.isReleasedWhenClosed = false
      w.center()
      welcome = w
    }
    let w = welcome!
    w.title = L("SnapBar · 使用指南")
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
    w.contentView = content
    func line(_ t: String, _ y: Int, _ font: NSFont) {
      let l = NSTextField(labelWithString: t)
      l.font = font
      l.frame = NSRect(x: 26, y: y, width: 458, height: 26)
      content.addSubview(l)
    }
    line("SnapBar  " + appVersion, 249, .boldSystemFont(ofSize: 22))
    let items = item.menu!.items
    line(items[0].title + "        " + items[1].title, 219, .boldSystemFont(ofSize: 16))
    line(L("O 文字识别   Q 二维码   P 取色   M 放大镜   ·   菜单栏可启用历史"), 191, .systemFont(ofSize: 13))
    line(L("按 V 移动或修改标注，Delete 删除，双击空白处或回车复制。"), 170, .systemFont(ofSize: 14))
    line(L("长截图：手动下滚拼接，上滚裁剪。预览框显示当前可见部分。"), 142, .systemFont(ofSize: 14))
    line(L("单击选窗口 · 方向键移动 1 像素 · Shift 加速至 10 像素"), 122, .systemFont(ofSize: 13))
    line(L("在「偏好设置」中更改快捷键、工具栏、背景和贴图。"), 102, .systemFont(ofSize: 13))
    line(
      CGPreflightScreenCaptureAccess() ? L("屏幕录制已授权") : L("首次使用请允许屏幕录制，按系统提示重新打开应用。"), 75,
      .systemFont(ofSize: 13))
    for (i, t) in [L("屏幕录制权限…"), L("重新注册"), L("开始截图")].enumerated() {
      let b = NSButton(
        title: t, target: self, action: [#selector(privacy), #selector(retry), #selector(still)][i])
      b.frame = NSRect(x: 20 + i * 155, y: 21, width: 146, height: 34)
      content.addSubview(b)
    }
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
  }
  @objc func retry() {
    refresh()
    guide()
  }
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
    if let icon = NSImage(named: "SnapBarBlue") { NSApp.applicationIconImage = icon }
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = snapBarMenuIcon()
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
    shelfMenu.supermenu?.items.first(where: { $0.submenu === shelfMenu })?.submenu = nil
    let m = NSMenu()
    func line(_ name: String, _ action: Selector) {
      let l = m.addItem(withTitle: name, action: action, keyEquivalent: "")
      l.target = self
    }
    for (idx, chord) in Chord.stored.enumerated() {
      let title = idx == 0 ? L("区域截图") : L("滚动长截图")
      let ok = register(chord, idx)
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
    line(L("退出 SnapBar"), #selector(quitApp))
    item.menu = m
    NSLog("SnapBar: %@ / %@", m.items[0].title, m.items[1].title)
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if window == nil && panel == nil { showPreferences() }
    return true
  }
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
  @objc func still() { begin(false) }
  @objc func longShot() { begin(true) }
  func begin(_ long: Bool) {
    guard !busy, window == nil, panel == nil,
      let s = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
    else { return }
    guard CGPreflightScreenCaptureAccess() else {
      privacy()
      return
    }
    preferences?.orderOut(nil)
    welcome?.orderOut(nil)
    busy = true
    screen = s
    scale = s.backingScaleFactor
    previous = NSWorkspace.shared.frontmostApplication
    Task { @MainActor in
      defer { busy = false }
      do {
        try await Task.sleep(nanoseconds: 180_000_000)
        let content = try await SCShareableContent.excludingDesktopWindows(
          false, onScreenWindowsOnly: false)
        guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
          let d = content.displays.first(where: { $0.displayID == id.uint32Value })
        else {
          alert(L("未找到当前显示器"))
          return
        }
        let f = SCContentFilter(
          display: d,
          excludingApplications: content.applications.filter { $0.processID == getpid() },
          exceptingWindows: [])
        filter = f
        let image = try await frame(f, CGRect(origin: .zero, size: s.frame.size))
        let w = Surface(
          contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.level = .screenSaver
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.isReleasedWhenClosed = false
        let v = Canvas(frame: CGRect(origin: .zero, size: s.frame.size), image: image, long: long)
        if !long {
          v.targets = windowTargets(display: CGDisplayBounds(id.uint32Value), allowed: Set(content.windows.map { $0.windowID }))
        }
        w.acceptsMouseMovedEvents = true
        window = w
        w.contentView = v
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(v)
        v.hover(at: v.convert(w.mouseLocationOutsideOfEventStream, from: nil))
      } catch { alert((UILanguage.english ? "Capture failed: " : "截图失败：") + error.localizedDescription) }
    }
  }
  func frame(_ f: SCContentFilter, _ r: CGRect) async throws -> CGImage {
    let c = SCStreamConfiguration()
    c.sourceRect = r
    c.width = Int(r.width * scale)
    c.height = Int(r.height * scale)
    c.showsCursor = false
    return try await SCScreenshotManager.captureImage(contentFilter: f, configuration: c)
  }
  @objc func cancel() {
    token += 1
    closeHUD()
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
      while token == key {
        do {
          let finalSample = finishRequested
          let im = try await frame(f, r)
          guard token == key else { return }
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
          if token == key {
            if finishRequested && join != nil {
              openEditor()
              return
            }
            cancel()
            alert(error.localizedDescription)
          }
          return
        }
      }
    }
  }
  @objc func done() {
    // Finish on a fresh sample, not the last frame before the click.
    finishRequested = true
    status.stringValue = L("正在完成…")
  }
  private func openEditor() {
    guard let im = join?.finish() else {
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
#if SNAPBAR_TESTS
if CommandLine.arguments.contains("--test") {
  testJoin()
  exit(0)
}
let _ = NSApplication.shared
if CommandLine.arguments.contains("--settings-test") {
  MainActor.assumeIsolated { testSettings() }
  exit(0)
}
if CommandLine.arguments.contains("--local-test") {
  try testLocal()
  exit(0)
}
if CommandLine.arguments.contains("--render-test") {
  testRender()
  if let path = ProcessInfo.processInfo.environment["SNAPBAR_EDITOR_EXAMPLE"] {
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
