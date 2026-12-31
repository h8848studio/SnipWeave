import AppKit

// Exercise both directions on connected screens without capturing any desktop pixels.
// Invisible, mouse-transparent surfaces receive events only through direct test calls.
func testDisplays(_ image: CGImage) {
  // Simulate a display change while a scroll frame is still in flight.
  let session = CaptureCoordinator(testing: ())
  // WindowServer and first-run AppKit work can delay the main queue. Keep the
  // timer short, but wait for its observable effect with a hard test deadline.
  func waitForDeadline(_ token: Int) {
    let end = ProcessInfo.processInfo.systemUptime + 2
    while session.token == token && ProcessInfo.processInfo.systemUptime < end {
      RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
  }
  precondition(session.session.begin() != nil)
  let stalled = session.token
  session.armDeadline(scroll: false, seconds: 0.01)
  waitForDeadline(stalled)
  precondition(!session.busy && session.token != stalled && session.window == nil)
  precondition(session.session.begin() != nil)
  session.armDeadline(scroll: false, seconds: 0.01)
  session.stopDeadline()
  let fresh = session.token
  RunLoop.main.run(until: Date().addingTimeInterval(0.06))
  precondition(session.busy && session.token == fresh)
  session.cancel()
  print("PASS capture timeout frees next request; stale timer ignored")
  session.panel = NSPanel(contentRect: CGRect(x: -99999, y: -99999, width: 460, height: 46),
                          styleMask: .borderless, backing: .buffered, defer: false)
  session.status = NSTextField(labelWithString: "")
  session.join = Join(image)
  let waiting = session.token
  session.armDeadline(scroll: true, seconds: 0.01)
  waitForDeadline(waiting)
  precondition(session.token != waiting && session.panel != nil && session.join?.height == image.height)
  precondition(session.status.stringValue == L("scroll.interrupted"))
  print("PASS stalled scrolling preserves stitched content")
  let key = session.token
  let change = Notification(name: NSApplication.didChangeScreenParametersNotification)
  session.invalidateDisplays(change)
  precondition(session.token != key && session.panel != nil && session.join?.height == image.height)
  precondition(session.status.stringValue == L("scroll.interrupted"))
  if let display = session.screen { precondition(display.visibleFrame.contains(session.panel!.frame)) }
  session.cancel()
  precondition(session.join == nil && session.panel == nil)
  precondition(session.session.begin() != nil)
  session.invalidateDisplays(change)
  precondition(!session.busy)
  print("PASS interrupted capture retains pixels and clears stale requests")
  let screens = NSScreen.screens
  guard let first = screens.first, let second = screens.dropFirst().first else {
    print("SKIP cross-display routing: one screen")
    return
  }
  for (origin, target) in [(first, second), (second, first)] {
    for long in [false, true] {
      func choice(_ display: NSScreen) -> CaptureCoordinator.Candidate {
        let rect = CGRect(x: display.frame.midX - 400, y: display.frame.midY - 250,
                          width: 800, height: 500)
        let w = Surface(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        w.alphaValue = 0
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        w.contentView = Canvas(frame: CGRect(origin: .zero, size: rect.size), image: image, long: long)
        return CaptureCoordinator.Candidate(surface: w, display: display, source: nil)
      }
      let a = choice(origin), b = choice(target)
      let pt = CGPoint(x: origin.frame.midX, y: origin.frame.midY)
      precondition(app.capture.session.begin() != nil)
      app.capture.stage([a,b], pointer: pt)
      precondition(app.capture.window === a.surface && a.surface.isVisible && b.surface.isVisible)
      let v = b.surface.contentView as! Canvas
      func event(_ type: NSEvent.EventType, _ x: Int, _ y: Int) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: v.convert(CGPoint(x: x, y: y), to: nil),
          modifierFlags: [], timestamp: 0, windowNumber: b.surface.windowNumber, context: nil,
          eventNumber: 1, clickCount: 1, pressure: 1)!
      }
      let down = event(.leftMouseDown, 45, 60)
      precondition(v.acceptsFirstMouse(for: down))
      v.mouseDown(with: down)
      precondition(app.capture.candidates.isEmpty && !a.surface.isVisible && b.surface.isVisible)
      precondition(app.capture.screen === target && app.capture.window === b.surface)
      precondition(app.capture.scale == target.backingScaleFactor && b.surface.firstResponder === v)
      v.mouseDragged(with: event(.leftMouseDragged, 350, 260))
      // The toolbar is scheduled on the next main-queue turn. Wait for that
      // turn rather than assuming 60 ms is enough on a cold AppKit launch.
      var drained = false
      DispatchQueue.main.async { drained = true }
      let deadline = ProcessInfo.processInfo.systemUptime + 2
      while !drained && ProcessInfo.processInfo.systemUptime < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
      }
      precondition(drained, "Main queue did not deliver the toolbar preparation turn")
      if long {
        precondition(!v.subviews.contains { $0 is GlassBar })
      } else {
        precondition(v.bar.superview === v && v.bar.isHidden)
      }
      let started = ProcessInfo.processInfo.systemUptime
      v.mouseUp(with: event(.leftMouseUp, 350, 260))
      if !long { print("Prepared up ms:", (ProcessInfo.processInfo.systemUptime - started) * 1000) }
      precondition(v.region == CGRect(x:45,y:60,width:305,height:200))
      if !long { precondition(v.render()?.width == 610 && !v.bar.isHidden) }
      app.capture.cancel()
      precondition(!b.surface.isVisible)
      precondition(app.capture.session.begin() != nil)
      app.capture.stage([b,a], pointer: pt)
      let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: 0, windowNumber: a.surface.windowNumber, context: nil,
        characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
      (a.surface.contentView as! Canvas).keyDown(with: escape)
      precondition(app.capture.candidates.isEmpty && app.capture.window == nil && !a.surface.isVisible && !b.surface.isVisible)
      print("PASS \(origin.localizedName) -> \(target.localizedName) long=\(long), selection + Esc")
    }
  }
}
