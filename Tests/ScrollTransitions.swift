import AppKit

// The test owns the completion of every frame. Production scheduling, stitching,
// stale-generation checks and the handoff to the editor still run in CaptureCoordinator.
final class ScrollProbe {
  private var pending: CheckedContinuation<CGImage, Error>?
  var images = [CGImage]()
  var ended = false
  var waiting: Bool { pending != nil }

  @MainActor func next() async throws -> CGImage {
    precondition(pending == nil)
    return try await withCheckedThrowingContinuation { pending = $0 }
  }

  func deliver(_ image: CGImage?) {
    guard let request = pending else { preconditionFailure("No frame requested") }
    pending = nil
    if let image { request.resume(returning: image) }
    else { request.resume(throwing: CocoaError(.fileReadUnknown)) }
  }
}

@MainActor func testScrollTransitions() async throws {
  let page = scrollTestContext().makeImage()!
  let session = CaptureCoordinator(testing: ())
  defer { session.cancel() }
  func frame(_ y: Int) -> CGImage {
    page.cropping(to: CGRect(x: 0, y: y, width: 240, height: 600))!
  }
  func wait(_ label: String, until ready: () -> Bool) async throws {
    let end = ProcessInfo.processInfo.systemUptime + 3
    while !ready() {
      precondition(ProcessInfo.processInfo.systemUptime < end, "Timed out: \(label)")
      try await Task.sleep(nanoseconds: 2_000_000)
    }
  }
  func start(_ y: Int = 0) async throws -> ScrollProbe {
    let probe = ScrollProbe()
    session.scrollProbe = probe
    session.screen = NSScreen.main!
    precondition(session.session.advance(to: .editing))
    session.scroll(CGRect(x: 20, y: 20, width: 240, height: 600), firstFrame: frame(y))
    try await wait("seed") { probe.waiting }
    precondition(session.join?.height == 600)
    return probe
  }
  func expect(_ probe: ScrollProbe, height: Int, y: Int = 0) {
    precondition(probe.ended && probe.images.count == 1 && session.panel == nil && session.join == nil)
    let expected = page.cropping(to: CGRect(x: 0, y: y, width: 240, height: height))!
    precondition(Rows(probe.images[0]).data == Rows(expected).data)
  }

  let finish = try await start()
  session.done()
  session.done()
  precondition(finish.images.isEmpty)
  finish.deliver(frame(75))
  try await wait("fresh final sample") { finish.waiting }
  precondition(finish.images.isEmpty && session.join?.height == 675)
  finish.deliver(frame(202))
  try await wait("finish") { finish.ended }
  session.done()
  expect(finish, height: 802)
  print("PASS scroll: in-flight Done waits for fresh pixels; repeated Done opens once")

  let unplug = try await start()
  unplug.deliver(frame(75))
  try await wait("stitched") { unplug.waiting }
  session.invalidateDisplays(Notification(name: NSApplication.didChangeScreenParametersNotification))
  unplug.deliver(frame(202))
  try await wait("unplugged") { unplug.ended }
  precondition(unplug.images.isEmpty && session.status.stringValue == L("scroll.interrupted"))
  session.done()
  expect(unplug, height: 675)
  print("PASS scroll: display change preserves stitch and discards late frame")

  let undo = try await start()
  for y in [202, 75] {
    undo.deliver(frame(y))
    try await wait("trim") { undo.waiting }
  }
  precondition(session.join?.height == 675 && session.join?.canUndoTrim == true)
  session.undoTrim()
  undo.deliver(frame(0))
  try await wait("undo") { undo.ended }
  session.done()
  expect(undo, height: 802)
  print("PASS scroll: undo freezes restored pixels against late frame")

  let old = try await start()
  session.cancel()
  let fresh = try await start(360)
  old.deliver(frame(75))
  try await wait("old session") { old.ended }
  precondition(old.images.isEmpty && fresh.waiting && session.panel != nil)
  session.done()
  fresh.deliver(frame(360))
  try await wait("restart final") { fresh.waiting }
  fresh.deliver(frame(360))
  try await wait("restart") { fresh.ended }
  expect(fresh, height: 600, y: 360)
  print("PASS scroll: cancel and restart isolates the new session")

  let failure = try await start()
  failure.deliver(frame(75))
  try await wait("before failure") { failure.waiting }
  failure.deliver(nil)
  try await wait("first retry") { failure.waiting }
  failure.deliver(nil)
  try await wait("second retry") { failure.waiting }
  failure.deliver(nil)
  try await wait("interruption") { failure.ended }
  precondition(failure.images.isEmpty && session.status.stringValue == L("scroll.interrupted"))
  session.done()
  expect(failure, height: 675)
  print("PASS scroll: retry exhaustion keeps the last good stitch")
}
