import AppKit
import ScreenCaptureKit

func captureAccessDenied(_ error: Error) -> Bool {
  let e = error as NSError
  return e.domain == SCStreamErrorDomain && e.code == SCStreamError.Code.userDeclined.rawValue
}

final class RecordingPermissionController {
  private var requestedAccess = false
  private(set) var showingRecovery = false

  func privacy() {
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
  func recover(canRestart: () -> Bool, quit: () -> Void) {
    guard !showingRecovery else { return }
    showingRecovery = true
    defer { showingRecovery = false }
    NSApp.activate(ignoringOtherApps: true)
    let dialog = Self.captureAccessAlert()
    switch dialog.runModal() {
    case .alertFirstButtonReturn: openRecordingSettings()
    case .alertSecondButtonReturn:
      guard canRestart() else {
        alert(RecordingCopy.finishExport.text)
        return
      }
      // Wait for the current process to release its global shortcuts before launching.
      let helper = Process()
      helper.executableURL = URL(fileURLWithPath: "/bin/sh")
      helper.arguments = ["-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open "$2""#,
                          "restart", String(getpid()), Bundle.main.bundlePath]
      do { try helper.run(); quit() } catch { alert(error.localizedDescription) }
    default: break
    }
  }
}
