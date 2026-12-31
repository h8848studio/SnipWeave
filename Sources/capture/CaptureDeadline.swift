import AppKit
import OSLog

final class CaptureDeadline {
  private var deadline: DispatchWorkItem?
  private var deadlineID = 0

  // Independent of the capture task: ScreenCaptureKit may never resume an await,
  // and a structured timeout would still wait for non-cooperative child tasks.
  func stop() {
    deadlineID += 1
    deadline?.cancel()
    deadline = nil
  }
  func arm(seconds: Double, fire: @escaping () -> Void) {
    stop()
    let id = deadlineID
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.deadlineID == id else { return }
      self.stop()
      fire()
    }
    deadline = work
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
  }
}

extension CaptureCoordinator {
  func stopDeadline() { deadline.stop() }
  func armDeadline(scroll: Bool, seconds: Double = 5) {
    let generation = token
    deadline.arm(seconds: seconds) { [weak self] in
      guard let self, self.token == generation else { return }
      if scroll {
        guard self.panel != nil else { return }
      } else {
        guard self.busy, self.window == nil, self.panel == nil else { return }
      }
      self.captureLog.error("Capture timeout; scroll=\(scroll), generation=\(generation)")
      self.displays.invalidate()
      if scroll && self.join != nil {
        self.invalidateSampling()
        self.pauseScroll()
      } else {
        self.cancel()
        NSSound.beep()
      }
    }
  }
}
