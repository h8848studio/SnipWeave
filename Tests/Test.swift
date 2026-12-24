import AppKit
import CoreGraphics
import CoreImage
import Foundation

func testJoin() {
  // A straddling window must keep its front-to-back order on either display.
  let rects = [CGRect(x: -80, y: 30, width: 160, height: 60),
               CGRect(x: -200, y: 0, width: 200, height: 100)]
  precondition(windowTargets(display: rects[1], rects: rects) == [
    CGRect(x: 120, y: 30, width: 80, height: 60), CGRect(x: 0, y: 0, width: 200, height: 100)])
  precondition(windowTargets(display: CGRect(x: 0, y: 0, width: 200, height: 100), rects: rects)
    == [CGRect(x: 0, y: 30, width: 80, height: 60)])
  let c = CGContext(
    data: nil, width: 240, height: 1200, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  for y in 0..<1200 {
    c.setFillColor(gray: CGFloat((y * y / 7 + y * 37) % 251) / 255, alpha: 1)
    c.fill(CGRect(x: 0, y: y, width: 240, height: 1))
  }
  let im = c.makeImage()!
  func part(_ n: Int) -> CGImage { im.cropping(to: CGRect(x: 0, y: n, width: 240, height: 600))! }
  var j = Join(part(0))
  for n in [0, 75, 75, 202, 360, 600] {
    print(j.add(part(n)), j.height)
    precondition(j.height == 600 + n)
  }
  precondition(Rows(j.finish()!).data == Rows(im).data)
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
    precondition(tall.offset == n, message)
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
    if type == .leftMouseDown { v.mouseDown(with: e) } else { v.mouseUp(with: e) }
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
  let buttonCount = v.bar.arrangedSubviews.count
  precondition(buttonCount > 0 && v.bar.superview === v)
  v.toolbar()
  precondition(v.bar.arrangedSubviews.count == buttonCount)
  print("Toolbar", v.bar.frame)
  precondition(v.bar.frame.width > 400)
  let original = v.render()!
  precondition(original.width == 1200 && original.height == 400)
  let data = Rows(original).data
  precondition(data[0] == 255 && data[310 * 64] == 0)
  v.marks = [
    Mark(tool: "矩形", pts: [CGPoint(x: 50, y: 120), CGPoint(x: 230, y: 150)], color: .black)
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
  precondition(doc.tool == "矩形")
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
  let arrow = buttons.first { $0.identifier?.rawValue == "箭头" }!
  precondition(host.hitTest(arrow.convert(CGPoint(x: 16, y: 15), to: nil)) === arrow)
  arrow.performClick(nil)
  precondition(doc.tool == "箭头")
  drag(CGPoint(x: 60, y: 350), CGPoint(x: 200, y: 385))
  buttons.first { $0.identifier?.rawValue == "撤销" }!.performClick(nil)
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
  click("选择")
  drag(CGPoint(x: 80, y: 460), CGPoint(x: 100, y: 450), drawing: false)
  precondition(doc.selected == 1 && doc.marks[1].pts[0] == CGPoint(x: 30, y: 440))
  drag(CGPoint(x: 420, y: 465), CGPoint(x: 460, y: 480), drawing: false)
  precondition(doc.marks[1].frame.maxX == 460)
  click("删除")
  precondition(doc.marks.count == 1)
  click("撤销")
  precondition(doc.marks.count == 2)
  click("重做")
  precondition(doc.marks.count == 1)
  click("序号")
  drag(CGPoint(x: 110, y: 375), CGPoint(x: 110, y: 375), drawing: false)
  precondition(doc.marks.last?.text == "1")
  click("荧光笔")
  drag(CGPoint(x: 200, y: 375), CGPoint(x: 300, y: 375))
  precondition(doc.marks.last?.tool == "荧光笔")
  click("颜色与粗细")
  host.layoutSubtreeIfNeeded()
  precondition(doc.palette.superview === host && host.bounds.contains(doc.palette.frame))
  precondition(doc.render()?.height == 1000)
  if let path = ProcessInfo.processInfo.environment["SNIPWEAVE_TEST_PREVIEW"] {
    let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
  }
  click("选择")
  doc.selectObject(CGPoint(x: 110, y: 375), clicks: 1)
  precondition(doc.selected == 1)
  doc.beginText(CGPoint(x: 185, y: 415))
  doc.input?.stringValue = "SnipWeave"
  doc.commit()
  doc.selectObject(CGPoint(x: 189, y: 420), clicks: 2)
  doc.input?.stringValue = "编辑"
  doc.commit()
  precondition(doc.marks.last?.text == "编辑")
  click("撤销")
  precondition(doc.marks.last?.text == "SnipWeave")
  print("Render PASS · long image, fixed toolbar and full export")
}

func testLocal() throws {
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
  let text = try Recognition.read(page, qr: false)
  print("OCR:", text)
  precondition(
    text.contains("2026") && text.contains("5824") && text.components(separatedBy: "文字").count == 2)
  let code = CIFilter(
    name: "CIQRCodeGenerator", parameters: ["inputMessage": Data("SnipWeave-local-2026".utf8)])!
    .outputImage!.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
  let qr = CIContext().createCGImage(code, from: code.extent)!
  c.setFillColor(gray: 1, alpha: 1)
  c.fill(CGRect(x: 0, y: 0, width: 1000, height: 2600))
  precondition(tryNoCode(c.makeImage()!))
  c.draw(qr, in: CGRect(x: 200, y: 850, width: qr.width, height: qr.height))
  let decoded = try Recognition.read(c.makeImage()!, qr: true)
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
    Mark(tool: "放大镜", pts: [CGPoint(x: 180, y: 580), CGPoint(x: 320, y: 720)], color: .blue)
  ]
  func pixel() -> String {
    let out = v.render()!
    let crop = out.cropping(to: CGRect(x: 580, y: 1300, width: 1, height: 1))!
    return hexColor(readSRGB(crop)!)!
  }
  print("magnified", pixel())
  precondition(pixel() == "#FF0000")
  v.marks.insert(
    Mark(tool: "马赛克", pts: [CGPoint(x: 263, y: 640), CGPoint(x: 279, y: 660)], color: .black), at: 0
  )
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
  panel.job?.cancel()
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
}
func tryNoCode(_ im: CGImage) -> Bool { (try? Recognition.read(im, qr: true)) == "" }
