import AppKit
import ImageIO

// Generate only the visible frame, not another full-sized backing image.
func testScrollCapacity(_ size: String) {
  setbuf(stdout, nil)
  let dims = size.split(separator: "x").compactMap { Int($0) }
  precondition(dims.count == 2)
  let w = dims[0], h = dims[1], frameHeight = 1600
  precondition((600...6000).contains(w) && (3200...64000).contains(h) && w*h <= 90_000_000)
  var last = ProcessInfo.processInfo.systemUptime
  func stage(_ label: String) {
    let now = ProcessInfo.processInfo.systemUptime
    print(size, label, Int((now-last)*1000), "ms")
    last = now
  }
  func frame(_ offset: Int) -> CGImage {
    let c = CGContext(data: nil, width: w, height: frameHeight, bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(gray: 1, alpha: 1)
    c.fill(CGRect(x: 0, y: 0, width: w, height: frameHeight))
    for y in stride(from: offset / 23 * 23, to: offset + frameHeight, by: 23) {
      let width = w/4 + (y*37 + y*y/19) % (w*2/3)
      c.setFillColor(gray: CGFloat((y*13)%71)/150, alpha: 1)
      c.fill(CGRect(x: 20, y: frameHeight - (y-offset) - 12, width: width, height: 12))
    }
    return c.makeImage()!
  }
  func stitch() -> CGImage {
    var join = Join(frame(0))
    let steps = (h - frameHeight + 599) / 600
    for i in 1...steps {
      autoreleasepool {
        let offset = (h-frameHeight)*i/steps
        let status = join.add(frame(offset))
        precondition(status == .stitched && join.offset == offset, "offset \(offset): \(status)")
        precondition(join.thumbnail() != nil)
      }
    }
    if h == 64000 || w*h == 90_000_000 {
      precondition(join.add(frame(h-frameHeight+64)) == .limit && join.height == h)
    }
    let image = join.finish()!
    precondition(image.width == w && image.height == h)
    for y in [0, h/2, h-frameHeight] {
      let slice = image.cropping(to: CGRect(x: 0, y: y, width: w, height: frameHeight))!
      precondition(Rows(slice).data == Rows(frame(y)).data, "stitch mismatch \(y)")
    }
    return image
  }
  let image = autoreleasepool { stitch() }
  stage("stitch+preview")
  let host = LongEditor(frame: CGRect(x: 0, y: 0, width: 1100, height: 800),
    image: image, scale: 2, anchor: CGRect(x: 20, y: 80, width: 900, height: 600))
  let window = Surface(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
  window.contentView = host
  defer { window.orderOut(nil) }
  host.layoutSubtreeIfNeeded()
  let doc = host.canvas
  doc.decoration = Backdrop()
  doc.tool = "tool.rectangle"
  doc.color = .red
  let bar = doc.bar.frame
  for y in [40, h/4, h/2-100] {
    doc.scrollToVisible(CGRect(x: 20, y: y, width: 160, height: 65))
    let a = CGPoint(x: 24, y: y), b = CGPoint(x: 160, y: y+60)
    for (kind, point) in [(NSEvent.EventType.leftMouseDown,a),(.leftMouseDragged,b),(.leftMouseUp,b)] {
      let loc = doc.convert(point, to: nil)
      precondition(host.hitTest(loc) === doc && doc.bar.frame == bar)
      let event = NSEvent.mouseEvent(with: kind, location: loc, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
      switch kind {
      case .leftMouseDown: doc.mouseDown(with: event)
      case .leftMouseDragged: doc.mouseDragged(with: event)
      default: doc.mouseUp(with: event)
      }
    }
    precondition(doc.marks.last?.pts == [a,b])
  }
  precondition(doc.marks.count == 3)
  stage("editor+drag")
  let decorated = ProcessInfo.processInfo.environment["SNIPWEAVE_STRESS_BACKGROUND"] == "1"
  let pad = decorated ? 128 : 0
  if decorated {
    doc.decoration.style = 5
    doc.decoration.padding = Double(pad)
  }
  let output = doc.outputImage()!
  precondition(output.width == w + 2*pad && output.height == h + 2*pad)
  stage("render")
  for format in [OutputFormat.png, .jpeg] {
    autoreleasepool {
      guard let data = format.encode(output) else { fatalError("encode \(format)") }
      stage("\(format) encode \(data.count) bytes")
      let source = CGImageSourceCreateWithData(data as CFData, nil)!
      let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil)!
      precondition(decoded.width == output.width && decoded.height == output.height)
      for y in [80,h/2,h-200] {
        let patch = decoded.cropping(to: CGRect(x: 100+pad, y: y-6+pad, width: 1, height: 12))!
        let rep = NSBitmapImageRep(cgImage: patch)
        precondition((0..<12).contains { row in
          let c = rep.colorAt(x: 0, y: row)!.usingColorSpace(.sRGB)!
          return c.redComponent - c.greenComponent > 0.4
        }, "missing annotation at \(y)")
      }
      stage("\(format) decode+marks")
    }
  }
  if output.width*output.height > 64_000_000 || max(output.width,output.height) > 16384 {
    precondition(OutputFormat.webp.encode(output) == nil)
  }
  print("PASS scroll capacity", size, "padding", pad)
}
