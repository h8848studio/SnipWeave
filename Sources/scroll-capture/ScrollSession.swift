// The HUD owns the lifetime of a scroll session. CaptureSession retains the generation
// token shared with selection, and rejects stale callbacks before calling here.
struct ScrollSession {
  enum Phase { case sampling, finishing, paused }
  enum Action { case waitForFrame, showEditor, stayPaused }

  private(set) var phase: Phase = .sampling
  private var failures = 0

  var canUndo: Bool { phase != .finishing }
  var shouldPace: Bool { phase == .sampling }

  // Decide before the await: Done during a frame needs one more fresh sample.
  func isFinalSample(hasSeed: Bool) -> Bool {
    phase == .finishing && hasSeed
  }

  mutating func requestFinish() -> Action {
    if phase == .paused { return .showEditor }
    phase = .finishing
    return .waitForFrame
  }

  mutating func interrupt() -> Action {
    let pending = phase == .finishing
    phase = .paused
    return pending ? .showEditor : .stayPaused
  }

  // Undo and failed composition both leave the retained image available.
  mutating func freeze() {
    phase = .paused
  }

  mutating func receivedFrame() {
    failures = 0
  }

  mutating func shouldRetry(cancelled: Bool) -> Bool {
    failures += 1
    return phase == .sampling && failures <= 2 && !cancelled
  }
}
