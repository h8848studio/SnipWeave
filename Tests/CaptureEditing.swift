import AppKit
import Carbon

func testTrimControls() {
  let session = CaptureCoordinator(testing: ())
  let panel = ScrollControls()
  precondition(panel.canBecomeKey && !panel.becomesKeyOnlyIfNeeded)
  precondition(!panel.styleMask.contains(.nonactivatingPanel) && !panel.hidesOnDeactivate)
  session.panel = panel
  panel.addActions(target: session)
  session.status = NSTextField(labelWithString: "")
  let button = panel.addUndoButton(target: session)
  precondition(!button.isEnabled)
  let c = CGContext(data: nil, width: 120, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
  for y in 0..<600 {
    c.setFillColor(gray: CGFloat((y * y / 7 + y * 37) % 251) / 255, alpha: 1)
    c.fill(CGRect(x: 0, y: y, width: 120, height: 1))
  }
  let page = c.makeImage()!
  func slice(_ y: Int) -> CGImage {
    page.cropping(to: CGRect(x: 0, y: y, width: 120, height: 400))!
  }
  session.join = Join(slice(0))
  precondition(session.join?.add(slice(100)) == .stitched)
  precondition(session.join?.add(slice(60)) == .trimmed(40))
  let old = session.token
  button.isEnabled = true
  let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command],
    timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "z",
    charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!
  precondition(panel.performKeyEquivalent(with: event))
  precondition(session.token != old && session.join?.height == 500)
  precondition(session.status.stringValue.contains(L("scroll.restored")))
  let restored = session.token
  // Even a delayed Build 33-style system event cannot discard this capture.
  precondition(session.routeHotKey(EventHotKeyID(signature: 0x5357_4553, id: 1)) == eventNotHandledErr)
  let other = NSPanel(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
  func escape(_ window: NSWindow) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
      timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
      charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
  }
  _ = other.performKeyEquivalent(with: escape(other))
  precondition(session.token == restored && session.panel === panel && session.join?.height == 500)
  precondition(panel.performKeyEquivalent(with: escape(panel)))
  precondition(session.token != restored && session.panel == nil && session.join == nil)
  print("PASS local Esc cancels; other window and old global event ignored")
  session.panel = panel
  panel.sendEvent(escape(panel))
  precondition(session.panel == nil)
  let a = CGPoint(x: 320, y: 400), b = CGPoint(x: -800, y: 400)
  let crop = CGRect(x: -1100, y: 150, width: 650, height: 600)
  let scope = session.scrollEscape
  session.panel = panel
  session.join = Join(slice(0))
  scope.start(in: crop)
  scope.update(at: b, front: 12, interacting: true)
  if let initial = scope.currentID {
    let live = session.token
    precondition(!panel.isKeyWindow)
    // Move to display A, including another window in the same app.
    scope.update(at: a, front: 12, interacting: false)
    precondition(scope.currentID == nil)
    precondition(session.routeScrollEscape(initial, at: a, front: 12) == eventNotHandledErr)
    scope.update(at: b, front: 13, interacting: false)
    precondition(scope.currentID == nil)
    // Resume scrolling B, then change apps by keyboard without moving.
    scope.update(at: b, front: 12, interacting: true)
    let active = scope.currentID!
    precondition(session.routeScrollEscape(active, at: b, front: 13) == eventNotHandledErr)
    precondition(scope.currentID == nil && session.token == live && session.join != nil)
    scope.update(at: b, front: 12, interacting: true)
    let resumed = scope.currentID!
    precondition(session.routeScrollEscape(initial, at: b, front: 12) == eventNotHandledErr)
    precondition(session.routeScrollEscape(resumed, at: b, front: 12) == noErr)
    precondition(session.token != live && session.join == nil && session.panel == nil)
    precondition(scope.currentID == nil)
    print("PASS Esc: unfocused B scroll, A handoff, switch with stationary pointer, B resume, stale events and release")
  } else {
    session.cancel()
    print("SKIP Esc unavailable for registration")
  }
  print("PASS focused controls undo, late frame invalidation and restored status")
}

func testScrollSeed(_ image: CGImage) {
  let canvas = Canvas(frame: CGRect(x: 0, y: 0, width: 800, height: 500), image: image, long: true)
  canvas.region = CGRect(x: 25, y: 40, width: 610, height: 380)
  let source = image.cropping(to: CGRect(x: 50, y: 80, width: 1220, height: 760))!
  let seed = canvas.scrollSeed()!
  precondition(seed.width == 1220 && seed.height == 760 && Rows(seed).data == Rows(source).data)
  let rect = ScrollOutline.frame(around: canvas.region)
  precondition(rect.insetBy(dx: 2, dy: 2).contains(canvas.region))
  // Rasterize the actual outline over a flat background and verify its hole.
  let outline = ScrollOutline(frame: CGRect(origin: .zero, size: rect.size))
  let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(rect.width),
    pixelsHigh: Int(rect.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  let context = NSGraphicsContext(bitmapImageRep: bitmap)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = context
  NSColor.white.setFill()
  outline.bounds.fill()
  outline.draw(outline.bounds)
  NSGraphicsContext.restoreGraphicsState()
  let raster = bitmap.cgImage!
  precondition(Rows(raster).data.contains(where: { $0 != 255 }))
  let inside = raster.cropping(to: canvas.region.offsetBy(dx: -rect.minX, dy: -rect.minY))!
  precondition(Rows(inside).data.allSatisfy { $0 == 255 })
  print("PASS clean first frame from original Retina pixels and outline outside capture")
}

func testMosaic(_ image: CGImage) {
  for stitched in [false, true] {
    let frame = CGRect(x: 0, y: 0, width: 800, height: 500)
    let window = Surface(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    let canvas = Canvas(frame: frame, image: image, long: false, stitched: stitched)
    window.contentView = canvas
    canvas.region = frame
    canvas.toolbar()
    let button = canvas.bar.arrangedSubviews.compactMap { $0 as? NSButton }
      .first { $0.identifier?.rawValue == "tool.pixelate" }!
    canvas.action(button)
    let choices = canvas.mosaicBar!.arrangedSubviews.first as! NSSegmentedControl
    precondition(choices.selectedSegment == 0 && !canvas.mosaicBar!.isHidden)
    canvas.mosaicBar!.layoutSubtreeIfNeeded()
    precondition(canvas.bounds.contains(canvas.mosaicBar!.frame) && choices.frame.width > 80)
    choices.selectedSegment = 1
    canvas.chooseMosaic(choices)
    precondition(canvas.mosaicBar!.isHidden && canvas.mosaicStyle == .frost)
    func draw(_ x: CGFloat) {
      for (kind, p) in [(NSEvent.EventType.leftMouseDown, CGPoint(x: x, y: 190)),
                        (.leftMouseDragged, CGPoint(x: x + 120, y: 310)),
                        (.leftMouseUp, CGPoint(x: x + 120, y: 310))] {
        let e = NSEvent.mouseEvent(with: kind, location: canvas.convert(p, to: nil),
          modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
          eventNumber: 1, clickCount: 1, pressure: 1)!
        if kind == .leftMouseDown { canvas.mouseDown(with: e) }
        else if kind == .leftMouseDragged { canvas.mouseDragged(with: e) }
        else { canvas.mouseUp(with: e) }
      }
    }
    draw(140)
    canvas.action(button)
    choices.selectedSegment = 0
    canvas.chooseMosaic(choices)
    draw(540)
    precondition(canvas.marks.map(\.mosaic) == [.frost, .blocks])
    let output = Rows(canvas.render()!).data
    // Downsampling into blocks can blend the two rows at the boundary;
    // the next block should be solid black, unlike the smooth blur.
    precondition(output[510 * 64 + 16] > 50 && output[510 * 64 + 16] < 240)
    precondition(output[530 * 64 + 48] == 0 && output[510 * 64 + 32] == 0)
    precondition(output[530 * 64 + 16] > 25 && output[530 * 64 + 16] < output[510 * 64 + 16])
    precondition(output[490 * 64 + 16] > output[510 * 64 + 16])
    canvas.changeHistory(false)
    precondition(canvas.marks.count == 1 && canvas.marks[0].mosaic == .frost)
    canvas.changeHistory(true)
    precondition(Rows(canvas.render()!).data == output)
    print("PASS frosted glass and pixelate gestures, pixels, undo/redo, stitched:", stitched)
  }
}
