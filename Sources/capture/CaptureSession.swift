// Only one foreground operation can own the desktop. ScrollSession owns
// sampling/finishing/paused; these are not competing top-level phases.
struct CaptureSession {
  enum Phase { case idle, preparing, selecting, editing, scrolling, pickingColor }
  private(set) var phase: Phase = .idle
  private(set) var generation = 0

  mutating func begin(color: Bool = false) -> Int? {
    guard phase == .idle else { return nil }
    invalidate()
    phase = color ? .pickingColor : .preparing
    return generation
  }

  mutating func finishPreparation(_ id: Int) {
    guard generation == id, phase == .preparing else { return }
    end()
  }

  mutating func advance(to next: Phase) -> Bool {
    switch (phase, next) {
    case (.preparing, .selecting), (.selecting, .editing),
         (.editing, .scrolling), (.scrolling, .editing), (.idle, .editing):
      phase = next
      return true
    default: return false
    }
  }

  // Discard pending work without discarding a recoverable stitched image.
  mutating func invalidate() { generation &+= 1 }

  mutating func end() {
    invalidate()
    phase = .idle
  }
}
