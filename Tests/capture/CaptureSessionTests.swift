func testCaptureSession() {
  var state = CaptureSession()
  precondition(state.phase == .idle && !state.advance(to: .scrolling))
  let first = state.begin()!
  precondition(state.begin() == nil && state.begin(color: true) == nil)
  state.end()
  let fresh = state.begin()!
  state.finishPreparation(first)
  precondition(state.generation == fresh && state.phase == .preparing)
  precondition(state.advance(to: .selecting))
  state.finishPreparation(fresh)
  precondition(state.phase == .selecting && state.advance(to: .editing))
  precondition(!state.advance(to: .selecting) && state.advance(to: .scrolling))
  state.invalidate()
  precondition(state.generation != fresh && state.phase == .scrolling)
  precondition(state.advance(to: .editing) && state.begin() == nil)
  state.end()
  precondition(state.advance(to: .editing)) // Clipboard, no screen discovery.
  state.end()
  let color = state.begin(color: true)!
  precondition(state.phase == .pickingColor && state.begin() == nil)
  state.end()
  let failed = state.begin()!
  precondition(failed != color)
  state.finishPreparation(failed)
  precondition(state.phase == .idle && state.generation != failed)
  print("PASS capture session: exclusivity, stale work, scroll, clipboard, color and recovery")
}
