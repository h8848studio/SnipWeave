import AppKit
import ScreenCaptureKit
import CoreGraphics
import CoreImage
import Foundation

func scrollTestContext() -> CGContext {
  let c = CGContext(
    data: nil, width: 240, height: 1200, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  for y in 0..<1200 {
    c.setFillColor(gray: CGFloat((y * y / 7 + y * 37) % 251) / 255, alpha: 1)
    c.fill(CGRect(x: 0, y: y, width: 240, height: 1))
  }
  return c
}

func testJoin() {
  testAIProtocol()
  testSparseRows()
  testScrollRecovery()
  precondition(Join.fits(width: 1406, height: 64000))
  precondition(!Join.fits(width: 1406, height: 64001))
  precondition(Join.fits(width: 1800, height: 50000))
  precondition(!Join.fits(width: 1800, height: 50001))
  precondition(WebP.supports(width: 8000, height: 8000))
  precondition(!WebP.supports(width: 8000, height: 8001))
  precondition(captureAccessDenied(NSError(domain: SCStreamErrorDomain, code: -3801)))
  precondition(!captureAccessDenied(NSError(domain: NSURLErrorDomain, code: -3801)))
  precondition(!captureAccessDenied(NSError(domain: SCStreamErrorDomain, code: -3802)))
  // The only observation of each seam row came from the opposite crop.
  func row(_ text: String, _ y: CGFloat) -> Recognition.Line {
    .init(text: text, box: CGRect(x: 10, y: y - 10, width: 120, height: 20))
  }
  var tiles: [Recognition.Tile] = [
    (CGRect(x: 0, y: 0, width: 300, height: 1960), 0..<1800,
     [row("first", 1700), row("after", 1830), row("clipped", 1952)]),
    (CGRect(x: 0, y: 1640, width: 300, height: 1960), 160..<1960,
     [row("first", 61), row("before", 130), row("last", 230)])
  ]
  for _ in 0..<2 {
    Recognition.fillSeams(&tiles)
    let text = tiles.flatMap { tile in tile.lines.filter { tile.owned.contains($0.y) }.map { $0.text } }
    precondition(text == ["first", "before", "after", "last"])
  }
  // A straddling window must keep its front-to-back order on either display.
  let rects = [CGRect(x: -80, y: 30, width: 160, height: 60),
               CGRect(x: -200, y: 0, width: 200, height: 100)]
  precondition(windowTargets(display: rects[1], rects: rects) == [
    CGRect(x: 120, y: 30, width: 80, height: 60), CGRect(x: 0, y: 0, width: 200, height: 100)])
  precondition(windowTargets(display: CGRect(x: 0, y: 0, width: 200, height: 100), rects: rects)
    == [CGRect(x: 0, y: 30, width: 80, height: 60)])
  let c = scrollTestContext()
  let im = c.makeImage()!
  func part(_ n: Int) -> CGImage { im.cropping(to: CGRect(x: 0, y: n, width: 240, height: 600))! }
  var j = Join(part(0))
  for n in [0, 75, 75, 202, 360, 600] {
    print(j.add(part(n)), j.height)
    precondition(j.height == 600 + n)
  }
  precondition(Rows(j.finish()!).data == Rows(im).data)
  for size in [CGSize(width: 239, height: 600), CGSize(width: 240, height: 599)] {
    let message = j.add(im.cropping(to: CGRect(origin: .zero, size: size))!)
    precondition(message == .noMatch && Rows(j.finish()!).data == Rows(im).data)
  }
  var undo = j
  precondition(!undo.undoTrim())
  for n in [537, 310, 310, 100, 0] { _ = undo.add(part(n)) }
  precondition(undo.offset == 0 && undo.canUndoTrim && undo.undoTrim())
  precondition(undo.offset == 600 && Rows(undo.finish()!).data == Rows(im).data)
  precondition(!undo.undoTrim() && undo.add(part(483)) == .trimmed(117))
  precondition(undo.add(part(483)) == .direction && undo.canUndoTrim)
  precondition(undo.add(part(550)) == .stitched && !undo.canUndoTrim)
  precondition(undo.add(part(465)) == .trimmed(85) && undo.undoTrim())
  precondition(undo.offset == 550 && undo.add(part(600)) == .stitched)
  precondition(Rows(undo.finish()!).data == Rows(im).data)
  print("PASS undo entire reversal, restore first frame, invalidate on new stitch")
  for n in [537, 310, 310, 265, 300, 1, 0, 175, 409, 600, 240, 0] {
    let msg = j.add(part(n))
    print(msg, j.height)
    precondition(j.offset == n)
    let expected = im.cropping(to: CGRect(x: 0, y: 0, width: 240, height: 600 + n))!
    precondition(Rows(j.finish()!).data == Rows(expected).data)
    let thumb = j.thumbnail()!
    precondition(thumb.width == 240 && thumb.height == 600 + n)
    precondition(Rows(thumb).data == Rows(expected).data)
  }
  func fixed(_ n: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: 240, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(part(n), in: CGRect(x: 0, y: 0, width: 240, height: 600))
    ctx.setFillColor(gray: 0, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 490, width: 240, height: 110))
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 100))
    return ctx.makeImage()!
  }
  var sticky = Join(fixed(0))
  for n in [74, 240, 415, 300, 300, 540] {
    _ = sticky.add(fixed(n))
    precondition(sticky.offset == n)
    let rows = Rows(sticky.finish()!).data
    precondition(rows.prefix(110*64).allSatisfy { $0 == 0 })
    precondition(rows.suffix(100*64).allSatisfy { $0 == 255 })
    precondition(rows[110*64..<(500+n)*64] == Rows(im).data[110*64..<(500+n)*64])
  }
  print("PASS fixed header/footer, reverse and stationary")
  var overshoot = Join(part(120))
  _ = overshoot.add(part(220))
  _ = overshoot.add(part(40))
  precondition(overshoot.offset == 0 && Rows(overshoot.finish()!).data == Rows(part(120)).data)
  _ = overshoot.add(part(260))
  precondition(overshoot.offset == 140)
  c.setFillColor(gray: 1, alpha: 1)
  c.fill(CGRect(x: 0, y: 0, width: 240, height: 1200))
  let white = c.makeImage()!.cropping(to: CGRect(x: 0, y: 0, width: 240, height: 600))!
  _ = overshoot.add(white)
  precondition(overshoot.offset == 140)
  let screen = CGRect(x: -1440, y: 0, width: 1440, height: 900)
  let controls = CGRect(x: -410, y: 810, width: 394, height: 46)
  for x in [-1440, -1200, -650] {
    let f = StripPreview.placement(
      CGRect(x: x, y: 0, width: 650, height: 850), in: screen, avoiding: controls)
    precondition(screen.contains(f) && !f.intersects(controls))
  }
  let big = CGContext(
    data: nil, width: 1200, height: 7200, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  big.setFillColor(gray: 1, alpha: 1)
  big.fill(CGRect(x: 0, y: 0, width: 1200, height: 7200))
  for i in 0..<190 {
    big.setFillColor(gray: CGFloat((i * 13) % 37) / 75, alpha: 1)
    big.fill(CGRect(x: 46, y: i * 37 + 20, width: 130 + (i * 157) % 948, height: 14))
  }
  let page = big.makeImage()!
  func slice(_ y: Int) -> CGImage {
    page.cropping(to: CGRect(x: 0, y: y, width: 1200, height: 1600))!
  }
  var tall = Join(slice(0))
  for n in [345, 762, 1511, 1974, 2551, 3389, 4066, 4900, 5600, 4901, 4150, 4861, 5600] {
    let message = tall.add(slice(n))
    precondition(tall.offset == n, message.localized)
    let tiny = tall.thumbnail()!
    precondition(tiny.width <= 320 && tiny.height <= 1600)
  }
  precondition(Rows(tall.finish()!).data == Rows(page).data)
  print("PASS 1200x7200")
  print("PASS: reverse, partial and multi-strip trim, re-append, fallback, preview")
}

func testRender() {
  let c = CGContext(
    data: nil, width: 1600, height: 1000, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.setFillColor(gray: 1, alpha: 1)
  c.fill(CGRect(x: 0, y: 500, width: 1600, height: 500))
  c.setFillColor(gray: 0, alpha: 1)
  c.fill(CGRect(x: 0, y: 0, width: 1600, height: 500))
  testTrimControls()
  testScrollSeed(c.makeImage()!)
  testMosaic(c.makeImage()!)
  testDisplays(c.makeImage()!)
  let preview = StripPreview(frame: CGRect(x: 0, y: 0, width: 160, height: 340))
  let previewWindow = Surface(
    contentRect: preview.frame, styleMask: .borderless, backing: .buffered, defer: false)
  previewWindow.contentView = preview
  preview.update(c.makeImage()!, height: 1500, visible: 500)
  preview.update(c.makeImage()!, height: 1000, visible: 500)
  let bitmap = preview.bitmapImageRepForCachingDisplay(in: preview.bounds)!
  preview.cacheDisplay(in: preview.bounds, to: bitmap)
  precondition(bitmap.pixelsWide >= 160)
  let v = Canvas(
    frame: NSRect(x: 0, y: 0, width: 800, height: 500), image: c.makeImage()!, long: false)
  v.targets = [CGRect(x: 20, y: 100, width: 600, height: 200), v.bounds]
  let surface = Surface(contentRect: v.bounds, styleMask: .borderless, backing: .buffered, defer: false)
  surface.contentView = v
  let pointer = CGPoint(x: 100, y: 150)
  v.hover(at: pointer)
  precondition(v.hoverRect == v.targets[0])
  precondition(!v.subviews.contains { $0 is GlassBar })
  let previewRep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
  v.cacheDisplay(in: v.bounds, to: previewRep)
  for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
    let e = NSEvent.mouseEvent(with: type, location: v.convert(pointer, to: nil),
      modifierFlags: [], timestamp: 0, windowNumber: surface.windowNumber, context: nil,
      eventNumber: 1, clickCount: 1, pressure: 1)!
    let begin = ProcessInfo.processInfo.systemUptime
    if type == .leftMouseDown { v.mouseDown(with: e) } else { v.mouseUp(with: e) }
    let elapsed = (ProcessInfo.processInfo.systemUptime - begin) * 1000
    print(type == .leftMouseDown ? "Down ms:" : "Up ms:", elapsed)
  }
  precondition(v.region == v.targets[0] && v.cursorPoint == nil)
  v.nudge(124, fast: false)
  v.nudge(126, fast: true)
  precondition(v.region.origin == CGPoint(x: 20.5, y: 95))
  v.nudge(123, fast: false)
  v.nudge(125, fast: true)
  let board = NSPasteboard.withUniqueName()
  defer { board.releaseGlobally() }
  precondition(App.clipboardImage(board) == nil)
  let encoded = NSBitmapImageRep(cgImage: v.image).representation(using: .png, properties: [:])!
  board.setData(encoded, forType: .png)
  let decoded = App.clipboardImage(board)!
  precondition(decoded.width == v.image.width && Rows(decoded).data == Rows(v.image).data)
  print("PASS hover, click, loupe render, Retina nudge, isolated clipboard")
  precondition(v.palette.arrangedSubviews.isEmpty)
  let buttonCount = v.bar.arrangedSubviews.count
  precondition(buttonCount > 0 && v.bar.superview === v)
  v.toolbar()
  precondition(v.bar.arrangedSubviews.count == buttonCount)
  print("Toolbar", v.bar.frame)
  precondition(v.bar.frame.width > 400)
  func verifyBar(_ bar: GlassBar) {
    bar.layoutSubtreeIfNeeded()
    precondition(!bar.row.translatesAutoresizingMaskIntoConstraints && !bar.row.hasAmbiguousLayout)
    precondition(bar.row.frame == bar.bounds && bar.bounds.size == bar.fittingSize)
    for item in bar.arrangedSubviews {
      // AppKit can extend the drawing frame beyond the alignment rect for a symbol.
      let rect = item.alignmentRect(forFrame: item.frame)
      precondition(bar.row.bounds.contains(rect) && !rect.isEmpty)
      if item is NSButton {
        precondition(abs(rect.width - 32) <= 1 && abs(rect.height - 31) <= 1)
      }
    }
  }
  verifyBar(v.bar)
  func gesture(_ type: NSEvent.EventType, _ p: CGPoint, hidden: Bool) {
    let event = NSEvent.mouseEvent(with: type, location: v.convert(p, to: nil),
      modifierFlags: [], timestamp: 0, windowNumber: surface.windowNumber, context: nil,
      eventNumber: 1, clickCount: 1, pressure: 1)!
    switch type {
    case .leftMouseDown: v.mouseDown(with: event)
    case .leftMouseDragged: v.mouseDragged(with: event)
    default: v.mouseUp(with: event)
    }
    precondition(v.bar.isHidden == hidden)
  }
  let savedRegion = v.region
  let center = CGPoint(x: 240, y: 180)
  for tool in ["tool.pen", "tool.arrow", "tool.pixelate", "tool.rectangle"] {
    v.tool = tool
    gesture(.leftMouseDown, center, hidden: false)
    gesture(.leftMouseDragged, CGPoint(x: 240, y: 298), hidden: false)
    gesture(.leftMouseUp, CGPoint(x: 240, y: 298), hidden: false)
  }
  v.region = v.bounds
  v.toolbar()
  v.tool = "tool.pen"
  let edge = v.bar.frame.minY
  gesture(.leftMouseDown, center, hidden: false)
  gesture(.leftMouseDragged, CGPoint(x: 240, y: edge - 8), hidden: true)
  gesture(.leftMouseDragged, CGPoint(x: 240, y: edge - 20), hidden: true)
  gesture(.leftMouseDragged, center, hidden: false)
  gesture(.leftMouseDragged, CGPoint(x: 240, y: edge + 1), hidden: true)
  gesture(.leftMouseUp, CGPoint(x: 240, y: edge + 1), hidden: false)
  v.region = savedRegion
  v.toolbar()
  gesture(.leftMouseDown, v.handles[0], hidden: true)
  gesture(.leftMouseUp, v.handles[0], hidden: false)
  v.marks = []
  v.tool = ""
  print("PASS stable toolbar, overlap avoidance, resize and release")
  let original = v.render()!
  precondition(original.width == 1200 && original.height == 400)
  let data = Rows(original).data
  precondition(data[0] == 255 && data[310 * 64] == 0)
  v.marks = [
    Mark(tool: "tool.rectangle", pts: [CGPoint(x: 50, y: 120), CGPoint(x: 230, y: 150)], color: .black)
  ]
  let out = Rows(v.render()!).data
  precondition(out[40 * 64 + 10] < 100)
  let host = LongEditor(
    frame: NSRect(x: 0, y: 0, width: 1000, height: 380), image: c.makeImage()!, scale: 2,
    anchor: NSRect(x: 50, y: 75, width: 800, height: 200))
  let w = Surface(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
  w.contentView = host
  host.layoutSubtreeIfNeeded()
  let doc = host.canvas
  precondition(host.viewport.frame == NSRect(x: 50, y: 75, width: 800, height: 200))
  precondition(doc.tool == "tool.rectangle")
  func drag(_ a: CGPoint, _ b: CGPoint, drawing: Bool = true) {
    for (kind, p) in [
      (NSEvent.EventType.leftMouseDown, a), (.leftMouseDragged, b), (.leftMouseUp, b),
    ] {
      let loc = doc.convert(p, to: nil)
      precondition(host.hitTest(loc) === doc)
      let event = NSEvent.mouseEvent(
        with: kind, location: loc, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
        context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
      switch kind {
      case .leftMouseDown: doc.mouseDown(with: event)
      case .leftMouseDragged: doc.mouseDragged(with: event)
      default: doc.mouseUp(with: event)
      }
      precondition(!doc.bar.isHidden)
    }
    if drawing { precondition(doc.marks.last?.pts.first == a && doc.marks.last?.pts.last == b) }
  }
  doc.color = .black
  drag(CGPoint(x: 10, y: 20), CGPoint(x: 400, y: 50))
  precondition(doc.bar.superview === host && !doc.bar.isHidden)
  precondition(doc.visibleRect.minY == 0)
  let before = doc.bar.frame
  doc.scrollToVisible(CGRect(x: 0, y: 480, width: 10, height: 18))
  precondition(doc.visibleRect.minY > 0 && doc.bar.frame == before)
  doc.color = .white
  drag(CGPoint(x: 10, y: 450), CGPoint(x: 400, y: 475))
  let buttons = doc.bar.arrangedSubviews.compactMap { $0 as? NSButton }
  let arrow = buttons.first { $0.identifier?.rawValue == "tool.arrow" }!
  precondition(host.hitTest(arrow.convert(CGPoint(x: 16, y: 15), to: nil)) === arrow)
  arrow.performClick(nil)
  precondition(doc.tool == "tool.arrow")
  drag(CGPoint(x: 60, y: 350), CGPoint(x: 200, y: 385))
  buttons.first { $0.identifier?.rawValue == "tool.undo" }!.performClick(nil)
  precondition(doc.marks.count == 2)
  let full = doc.render()!
  precondition(full.width == 1600 && full.height == 1000)
  let pixels = Rows(full).data
  precondition(pixels[40 * 64 + 10] < 100 && pixels[900 * 64 + 10] > 150)
  func click(_ title: String) {
    let b = buttons.first { $0.identifier?.rawValue == title }!
    precondition(b.isEnabled)
    doc.action(b)
  }
  click("tool.select")
  drag(CGPoint(x: 80, y: 460), CGPoint(x: 100, y: 450), drawing: false)
  precondition(doc.selected == 1 && doc.marks[1].pts[0] == CGPoint(x: 30, y: 440))
  drag(CGPoint(x: 420, y: 465), CGPoint(x: 460, y: 480), drawing: false)
  precondition(doc.marks[1].frame.maxX == 460)
  click("tool.delete")
  precondition(doc.marks.count == 1)
  click("tool.undo")
  precondition(doc.marks.count == 2)
  click("tool.redo")
  precondition(doc.marks.count == 1)
  click("tool.number")
  drag(CGPoint(x: 110, y: 375), CGPoint(x: 110, y: 375), drawing: false)
  precondition(doc.marks.last?.text == "1")
  click("tool.highlight")
  drag(CGPoint(x: 200, y: 375), CGPoint(x: 300, y: 375))
  precondition(doc.marks.last?.tool == "tool.highlight")
  click("tool.style")
  host.layoutSubtreeIfNeeded()
  precondition(doc.palette.superview === host && host.bounds.contains(doc.palette.frame))
  verifyBar(doc.bar)
  verifyBar(doc.palette)
  doc.showMosaicChoices()
  host.layoutSubtreeIfNeeded()
  verifyBar(doc.mosaicBar!)
  doc.mosaicBar?.isHidden = true
  print("PASS regular, stitched, color and mosaic toolbars fit their contents")
  precondition(doc.render()?.height == 1000)
  if let path = ProcessInfo.processInfo.environment["SNIPWEAVE_TEST_PREVIEW"] {
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
  }
  click("tool.select")
  doc.selectObject(CGPoint(x: 110, y: 375), clicks: 1)
  precondition(doc.selected == 1)
  doc.beginText(CGPoint(x: 185, y: 415))
  doc.input?.stringValue = "SnipWeave"
  doc.commit()
  doc.selectObject(CGPoint(x: 189, y: 420), clicks: 2)
  doc.input?.stringValue = "编辑"
  doc.commit()
  precondition(doc.marks.last?.text == "编辑")
  click("tool.undo")
  precondition(doc.marks.last?.text == "SnipWeave")
  print("Render PASS · long image, fixed toolbar and full export")
}

@MainActor func testLocal() async throws {
  try await testScrollTransitions()
  await Recognition.warmUp()
  setbuf(stdout, nil)
  let c = CGContext(
    data: nil, width: 1000, height: 2600, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.setFillColor(gray: 1, alpha: 1)
  c.fill(CGRect(x: 0, y: 0, width: 1000, height: 2600))
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
  let attr: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 62, weight: .medium), .foregroundColor: NSColor.black,
  ]
  ("SnipWeave 2026" as NSString).draw(at: CGPoint(x: 80, y: 2250), withAttributes: attr)
  ("本地文字识别" as NSString).draw(at: CGPoint(x: 80, y: 770), withAttributes: attr)
  ("Sample 5824" as NSString).draw(at: CGPoint(x: 80, y: 210), withAttributes: attr)
  NSGraphicsContext.restoreGraphicsState()
  let page = c.makeImage()!
  try await testPendingSaves(page)
  precondition(Recognition.corrected("按8 + Shift + Z") == "按⌘ + Shift + Z")
  precondition(Recognition.corrected("更新 vO.12.5，支持 macos 系统") == "更新 v0.12.5，支持 macOS 系统")
  precondition(Recognition.corrected("电子邮：a@b.com") == "电子邮箱：a@b.com")
  for unchanged in ["8 + A", "按8+2", "https://a.org/vO.1.2", "VO.2.3@example.net", "SN8O12"] {
    precondition(Recognition.corrected(unchanged) == unchanged)
  }
  precondition(Recognition.merged("这是我手机", "这是我的手机") == "这是我的手机")
  precondition(Recognition.merged("订单号1234", "订单号12345") == "订单号1234")
  precondition(Recognition.vote("打开文仵夹", "打开文件夹", "打开文件夹") == "打开文件夹")
  precondition(Recognition.vote("打开文仵夹", "打开文件夹", "打开文档夹") == "打开文仵夹")
  precondition(Recognition.vote("编号：A01", "编号：A02", "编号：A02") == "编号：A01")
  precondition(Recognition.vote("这是我书和你笔", "这是我的书和你的笔", "这是我的书和你的笔") == "这是我的书和你的笔")
  for (dark, sample) in [(false, "帮助中心：下载文件 5824"), (true, "明天上午 1030 开会")] {
    let sampleContext = CGContext(data: nil, width: 400, height: 65, bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    sampleContext.setFillColor(gray: dark ? 0.1 : 1, alpha: 1)
    sampleContext.fill(CGRect(x: 0, y: 0, width: 400, height: 65))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: sampleContext, flipped: false)
    (sample as NSString).draw(at: CGPoint(x: 15, y: 20), withAttributes: [
      .font: NSFont.systemFont(ofSize: 18), .foregroundColor: dark ? NSColor.white : NSColor.black])
    NSGraphicsContext.restoreGraphicsState()
    let result = try await Recognition.results(sampleContext.makeImage()!, qr: false)
    print("Mixed OCR:", sample, "=>", result.text)
    precondition(result.text.contains(dark ? "1030" : "5824"))
  }
  let text = try await Recognition.results(page, qr: false).text
  print("OCR:", text)
  // Simulate a recognizer that returned two valid lines but skipped the middle.
  let full = try Recognition.scan(page, retry: false)
  let sparse = full.filter { !$0.text.contains("文字") }
  let repaired = try await Recognition.recover(page, lines: sparse)
  let checks = repaired.map { $0.text }
  print("Recovered rows:", checks)
  precondition(checks.count == 3 && checks[0].contains("2026")
    && checks[1].contains("文字") && checks[2].contains("5824"))
  precondition(
    text.contains("2026") && text.contains("5824") && text.components(separatedBy: "文字").count == 2)
  // Short single-line selection: verify fallback scaling and line mapping.
  let short = page.cropping(to: CGRect(x: 50, y: 2600 - 210 - 90, width: 530, height: 100))!
  // Exercise the startup recovery path even if normal OCR missed no lines.
  let rescanned = try await Recognition.rescan(short)
  precondition(rescanned.contains { $0.text.contains("5824") })
  print("Vision warm-up and rescan PASS")
  let retry = try Recognition.scan(short, retry: true)
  precondition(retry.contains { $0.text.contains("5824") && $0.y >= 0 && $0.y < 100 })
  let tiny = CGContext(data: nil, width: 134, height: 24, bitsPerComponent: 8,
    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  tiny.interpolationQuality = .high
  tiny.draw(short, in: CGRect(x: 0, y: 0, width: 134, height: 24))
  let tinyText = try await Recognition.results(tiny.makeImage()!, qr: false).text
  print("Small OCR:", tinyText)
  precondition(tinyText.contains("5824"))
  let code = CIFilter(
    name: "CIQRCodeGenerator", parameters: ["inputMessage": Data("SnipWeave-local-2026".utf8)])!
    .outputImage!.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
  let qr = CIContext().createCGImage(code, from: code.extent)!
  c.setFillColor(gray: 1, alpha: 1)
  c.fill(CGRect(x: 0, y: 0, width: 1000, height: 2600))
  let emptyQR = try await Recognition.results(c.makeImage()!, qr: true)
  precondition(emptyQR.text.isEmpty)
  let blank = try await Recognition.results(c.makeImage()!, qr: false).text
  precondition(blank.isEmpty)
  c.draw(qr, in: CGRect(x: 200, y: 850, width: qr.width, height: qr.height))
  let decoded = try await Recognition.results(c.makeImage()!, qr: true).text
  precondition(decoded == "SnipWeave-local-2026")
  print("QR PASS")
  c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
  c.fill(CGRect(x: 450, y: 1250, width: 100, height: 100))
  let red = c.makeImage()!
  let v = Canvas(frame: CGRect(x: 0, y: 0, width: 500, height: 1300), image: red, long: false)
  v.region = v.bounds
  print(
    "raw", v.sampledColor(at: CGPoint(x: 250, y: 650))!,
    hexColor(v.sampledColor(at: CGPoint(x: 250, y: 650))!)!)
  precondition(hexColor(v.sampledColor(at: CGPoint(x: 250, y: 650))!) == "#FF0000")
  let sample = CGPoint(x: 290, y: 650)
  precondition(hexColor(v.sampledColor(at: sample)!) == "#FFFFFF")
  v.marks = [
    Mark(tool: "tool.magnifier", pts: [CGPoint(x: 180, y: 580), CGPoint(x: 320, y: 720)], color: .blue)
  ]
  func pixel() -> String {
    let out = v.render()!
    let crop = out.cropping(to: CGRect(x: 580, y: 1300, width: 1, height: 1))!
    return hexColor(readSRGB(crop)!)!
  }
  print("magnified", pixel())
  precondition(pixel() == "#FF0000")
  v.marks.insert(
    Mark(tool: "tool.pixelate", pts: [CGPoint(x: 263, y: 640), CGPoint(x: 279, y: 660)], color: .black), at: 0
  )
  precondition(pixel() == "#000000")
  v.marks[0].mosaic = .frost
  precondition(pixel() == "#000000")
  print("Color and magnifier PASS")
  var shelf = CaptureShelf()
  let png = NSBitmapImageRep(cgImage: page).representation(using: .png, properties: [:])!
  let other = NSBitmapImageRep(cgImage: red).representation(using: .png, properties: [:])!
  shelf.insert(page, png: png)
  precondition(shelf.entries.isEmpty)
  shelf.limit = 1
  shelf.insert(page, png: png)
  shelf.insert(red, png: other)
  precondition(shelf.entries.count == 1 && shelf.entries.first?.png == other)
  shelf.limit = 0
  precondition(shelf.entries.isEmpty)
  // Deliver postponed save completions in a deterministic order, without disk I/O.
  let saves = ExportCoordinator(historyGeneration: { shelf.recordingGeneration },
                                record: { shelf.insert($0, png: $1) })
  precondition(shelf.recordingGeneration == nil)
  shelf.limit = 5
  let beforeClear = shelf.recordingGeneration!
  shelf.clear()
  saves.recordSavedImage(page, png, generation: beforeClear)
  precondition(shelf.entries.isEmpty)
  let beforeDisable = shelf.recordingGeneration!
  shelf.limit = 0
  shelf.limit = 5
  saves.recordSavedImage(red, other, generation: beforeDisable)
  precondition(shelf.entries.isEmpty)
  let current = shelf.recordingGeneration!
  shelf.limit = 10
  saves.recordSavedImage(page, png, generation: current)
  saves.recordSavedImage(red, other, generation: beforeClear)
  precondition(shelf.entries.count == 1 && shelf.entries.first?.png == png)
  print("PASS history: clear and disable invalidate stale save completions")
  let menu = NSMenu()
  app.setupShelf(menu)
  precondition(menu.items.first?.submenu === app.shelfMenu)
  let win = Surface(
    contentRect: NSRect(x: 0, y: 0, width: 850, height: 560), styleMask: .borderless,
    backing: .buffered, defer: false)
  let host = NSView(frame: NSRect(x: 0, y: 0, width: 850, height: 560))
  win.contentView = host
  host.addSubview(v)
  let panel = ResultOverlay(host: host, canvas: v, image: page, qr: false)
  let deadline = Date().addingTimeInterval(15)
  while !panel.finished && Date() < deadline {
    try await Task.sleep(nanoseconds: 20_000_000)
  }
  precondition(panel.output.string == text && panel.copyButton.isEnabled)
  let canceled = ResultOverlay(host: host, canvas: v, image: page, qr: false)
  canceled.updateProgress(.scanning(1, 2))
  precondition(canceled.title.stringValue.contains("1/2") && !canceled.copyButton.isEnabled)
  canceled.updateProgress(.preview("Draft 5824"))
  precondition(canceled.output.string == "Draft 5824" && canceled.copyButton.isEnabled)
  canceled.dismiss()
  canceled.updateProgress(.preview("Late result"))
  precondition(canceled.finished && canceled.output.string == "Draft 5824")
  panel.show("v0.1.2", qr: false, raw: "vO.1.2")
  precondition(!panel.rawButton.isHidden)
  panel.rawButton.state = .on
  panel.toggleRaw()
  precondition(panel.output.string == "vO.1.2")
  panel.rawButton.state = .off
  panel.toggleRaw()
  precondition(panel.output.string == "v0.1.2")
  panel.show("", qr: false, errorCode: 42)
  precondition(panel.rawButton.isHidden)
  precondition(panel.output.string.contains("42") && !panel.copyButton.isEnabled)
  panel.show("", qr: false)
  precondition(!panel.output.string.isEmpty && !panel.copyButton.isEnabled)
  panel.show(text, qr: false)
  host.layoutSubtreeIfNeeded()
  precondition(
    panel.output.string == text && panel.copyButton.isEnabled && panel.output.frame.width > 200)
  if let path = ProcessInfo.processInfo.environment["SNIPWEAVE_OCR_PREVIEW"] {
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
  }
  panel.dismiss()
  precondition(panel.superview == nil)
  print("History and OCR panel PASS")
  try await testAIOverlay(host, v, page)
}
