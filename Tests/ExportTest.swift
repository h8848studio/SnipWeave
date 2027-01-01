import AppKit
import ImageIO

func testExport() {
  let stable = try! JSONDecoder().decode(ReleaseInfo.Release.self, from:
    Data(#"{"tag_name":"v1.0.1","name":"SnipWeave v1.0.1 · Build 59 (Apple silicon)"}"#.utf8))
  for old in ["57", "58"] {
    precondition(try! stable.updateLabel(version: "1.0.0", build: old) == "v1.0.1")
  }
  precondition(try! stable.updateLabel(version: "1.0.1", build: "58") == "v1.0.1 · Build 59")
  for current in ["59", "60"] {
    precondition(try! stable.updateLabel(version: "1.0.1", build: current) == nil)
  }
  precondition(try! stable.updateLabel(version: "1.1.0", build: "1") == nil)
  for title in [nil, "SnipWeave v1.0.0 · Build 99", "SnipWeave v1.0.1 · Build 600beta"] {
    let unnumbered = ReleaseInfo.Release(tag_name: "v1.0.1", name: title)
    precondition(try! unnumbered.updateLabel(version: "1.0.1", build: "59") == nil)
    precondition(try! unnumbered.updateLabel(version: "1.0.0", build: "90") == "v1.0.1")
  }
  print("PASS updates: semver first, stable title build tie-break, malformed titles ignored")
  testLongBackdrop()
  testJoinBitmap()
  precondition(FileNaming.name("../a:b-{width}x{height}", width: 123, height: 456) == "-a-b-123x456")
  precondition(FileNaming.name(String(repeating: "图", count: 100), width: 1, height: 1).utf8.count <= 200)
  precondition(FileNaming.name(" ... ", width: 1, height: 1).hasPrefix("SnipWeave-"))
  precondition(ReleaseInfo.version("v0.9.0")!.lexicographicallyPrecedes(ReleaseInfo.version("0.10.0")!))
  precondition(ReleaseInfo.version("v1.0.0-beta") == nil && ReleaseInfo.version("v1.2.3.4") == nil)
  precondition(ReleaseInfo.valid("Example-Org/SnipWeave") && !ReleaseInfo.valid("../test"))
  precondition(!ReleaseInfo.valid("org/repo?extra") && !ReleaseInfo.valid("org/repo/sub"))
  let w = 513, h = 519
  let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
  func context() -> CGContext {
    CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!
  }
  let c = context()
  let ptr = c.data!.assumingMemoryBound(to: UInt8.self)
  for i in 0..<(w*h) {
    let alpha = i < 4098 ? 0 : (i < 8200 ? 128 : 255)
    let t = i < 8200 ? 0 : i
    for j in 0..<3 { ptr[i*4+j] = UInt8((t * (j+1) + j*47) % (alpha+1)) }
    ptr[i*4+3] = UInt8(alpha)
  }
  let src = c.makeImage()!
  for f in OutputFormat.allCases {
    let data = f.encode(src)!
    let file = CGImageSourceCreateWithData(data as CFData, nil)!
    precondition(CGImageSourceGetType(file) as String? == f.type.identifier)
    let decoded = CGImageSourceCreateImageAtIndex(file, 0, nil)!
    precondition(decoded.width == w && decoded.height == h)
    let canvas = context()
    canvas.draw(decoded, in: CGRect(x: 0, y: 0, width: w, height: h))
    let bytes = canvas.data!.assumingMemoryBound(to: UInt8.self)
    if f == .jpeg {
      precondition(bytes[0] > 245 && bytes[3] == 255)
    } else {
      for i in 0..<(w*h*4) { precondition(abs(Int(bytes[i])-Int(ptr[i])) <= 1) }
    }
  }
  let long = CGContext(data: nil, width: 1, height: 16385, bitsPerComponent: 8, bytesPerRow: 4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)!.makeImage()!
  precondition(WebP.encode(long) == nil)
  for screen in [CGRect(x:-1920,y:-330,width:1920,height:1080),
                 CGRect(x:0,y:900,width:1440,height:900), CGRect(x:1440,y:0,width:2560,height:1440)] {
    let controls = CGRect(x:screen.midX-230,y:screen.midY,width:460,height:46)
    let preview = StripPreview.placement(screen, in: screen, avoiding: controls)
    precondition(screen.contains(preview) && !controls.intersects(preview))
  }
  print("PASS: name templates, update parsing, PNG/JPEG/WebP decoding, alpha, display placement")
}

// Compare the clipped long-image path against the full-canvas reference.
// Non-opaque content exposes differences in the shadow behind the image.
private func testLongBackdrop() {
  let w = 251, h = 4121
  let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.setFillColor(gray: 0.7, alpha: 0.4)
  c.fill(CGRect(x: 0, y: 0, width: w, height: h))
  let image = c.makeImage()!
  for style in 1..<Backdrop.names.count {
    autoreleasepool {
      let effect = Backdrop(style: style, padding: 47, radius: 17)
      let reference = effect.draw(image)!
      let optimized = effect.draw(image, stitched: true)!
      precondition(CFEqual(reference.dataProvider!.data!, optimized.dataProvider!.data!),
                   "Backdrop pixel mismatch: style \(style)")
    }
  }
}

private func testJoinBitmap() {
  let w = 1024, h = 2049
  func bitmap(_ space: CGColorSpace) -> CGContext {
    CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  }
  let source = bitmap(CGColorSpaceCreateDeviceRGB())
  for y in 0..<h {
    source.setFillColor(red: CGFloat(y % 31)/30, green: 0.41, blue: 0.83, alpha: CGFloat(y % 256)/255)
    source.fill(CGRect(x: 0, y: y, width: w, height: 1))
  }
  let image = source.makeImage()!
  let space = CGColorSpace(name: CGColorSpace.sRGB)!
  let reference = bitmap(space), target = bitmap(space)
  let rect = CGRect(x: 0, y: 0, width: w, height: h)
  reference.draw(image, in: rect)
  precondition(!copyJoinBitmap(reference.makeImage()!, into: target))
  // Allocator alignment may require the Quartz fallback.
  if !copyJoinBitmap(image, into: target) { target.draw(image, in: rect) }
  let count = reference.bytesPerRow * h
  precondition(memcmp(reference.data!, target.data!, count) == 0)
  target.clear(rect)
  let original = image.dataProvider!.data!
  precondition(memcmp(reference.data!, CFDataGetBytePtr(original)!, count) == 0)
}
