import AppKit
import OSLog
import ScreenCaptureKit
import ServiceManagement

func alert(_ msg: String) {
  let a = NSAlert()
  a.messageText = msg
  a.runModal()
}
final class App: NSObject, NSApplicationDelegate {
  let shortcuts = ShortcutController()
  let pins = PinController()
  private let menu = MenuBarController()
  private let permission = RecordingPermissionController()
  lazy var capture: CaptureCoordinator = CaptureCoordinator(
    prepare: { [weak self] in
      self?.preferences?.hideForCapture()
      self?.welcome?.orderOut(nil)
    },
    recovering: { [weak self] in self?.permission.showingRecovery == true },
    recover: { [weak self] in
      guard let self else { return }
      self.permission.recover(canRestart: {
        self.exports.isIdle && self.capture.window == nil && self.capture.panel == nil
      }, quit: self.quitApp)
    })

  var shelf = CaptureShelf()
  lazy var shelfMenu = NSMenu(title: L("history.title"))
  var preferences: PreferencesWindow?
  var welcome: NSWindow?
  var checking = false
  private let captureLog = Logger(subsystem: "studio.h8848.snipweave", category: "Capture")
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
      capture, selector: #selector(CaptureCoordinator.invalidateDisplays(_:)), name: NSWorkspace.didWakeNotification,
      object: nil)
    if let icon = NSImage(named: "SnipWeaveBlue") { NSApp.applicationIconImage = icon }
    shortcuts.install()
    refresh()
    if CommandLine.arguments.contains("--check-screen-access") {
      let allowed = CGPreflightScreenCaptureAccess()
      captureLog.notice("Screen capture preflight allowed=\(allowed, privacy: .public); registered shortcuts=\(self.shortcuts.count, privacy: .public)")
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
    pins.refreshLanguage()
    if welcome?.isVisible == true {
      guide()
      preferences?.makeKeyAndOrderFront(nil)
    }
  }
  @objc func refresh() {
    shortcuts.reload()
    menu.refresh(owner: self, conflicts: shortcuts.conflicts)
  }
  func applyKeys(_ list: [Chord]) -> String? {
    defer { refresh() }
    return shortcuts.applyKeys(list)
  }
  @objc func privacy() { permission.privacy() }
  func applicationWillTerminate(_ notification: Notification) {
    capture.scrollEscape.stop()
    shortcuts.releaseKeys()
  }
  func applicationDidChangeScreenParameters(_ notification: Notification) {
    capture.invalidateDisplays(notification)
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if capture.isIdle { showPreferences() }
    return true
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    exports.terminationReply()
  }
  lazy var exports: ExportCoordinator = ExportCoordinator(
    historyGeneration: { [weak self] in self?.shelf.recordingGeneration },
    record: { [weak self] in self?.record($0, $1) })
  @objc func quitApp() { NSApp.terminate(nil) }
  @objc func login() {
    do {
      let svc = SMAppService.mainApp
      if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
      if svc.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    } catch { alert(error.localizedDescription) }
    refresh()
  }
  @objc func still() { capture.begin(false, dismissMenu: true) }
  @objc func longShot() { capture.begin(true, dismissMenu: true) }
}
