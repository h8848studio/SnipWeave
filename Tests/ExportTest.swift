import AppKit
import ImageIO

func testExport() {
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
