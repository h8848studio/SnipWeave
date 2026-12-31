import CoreGraphics
import Foundation

// Lossless WebP (RFC 9649 §3). One fixed prefix group and runs of the previous
// pixel. No external encoder, shell commands, temporary files or metadata.
enum WebP {
  private struct Bits {
    var bytes = Data()
    var pending = 0
    var count = 0
    mutating func put(_ value: Int, _ n: Int) {
      pending |= value << count
      count += n
      while count >= 8 {
        bytes.append(UInt8(truncatingIfNeeded: pending))
        pending >>= 8
        count -= 8
      }
    }
    mutating func tree(green: Bool) {
      // The code-length alphabet contains just 8 and 9 (one bit each).
      put(0, 1); put(9, 4)
      for i in 0...12 { put(i >= 11 ? 1 : 0, 3) }
      put(0, 1)
      for i in 0..<(green ? 280 : 256) { put(i < 232 || !green ? 0 : 1, 1) }
    }
  }
  private static let reversed = (0..<512).map { x -> Int in
    var value = 0
    for i in 0..<9 { value = 2 * value + ((x >> i) & 1) }
    return value
  }
  static func supports(width: Int, height: Int) -> Bool {
    max(width, height) <= 16_384 && width * height <= 64_000_000
  }

  static func encode(_ image: CGImage) -> Data? {
    let w = image.width, h = image.height
    guard supports(width: w, height: h) else { return nil }
    var stream = Bits()
    stream.bytes.append(contentsOf: "RIFFxxxxWEBPVP8Lxxxx".utf8)
    stream.put(0x2f, 8)
    stream.put(w-1, 14); stream.put(h-1, 14)
    stream.put(1, 4) // alpha possible, version zero
    stream.put(0, 3) // no transforms, cache or spatial groups
    stream.tree(green: true)
    for _ in 0..<3 { stream.tree(green: false) }
    stream.put(9, 4) // simple single distance symbol 1: one pixel left
    // Bound RGBA scratch space to 8 MiB even for a very tall capture.
    let rows = min(256, 2_097_152 / w)
    for y in stride(from: 0, to: h, by: rows) {
      guard let tile = image.cropping(to: CGRect(x: 0, y: y, width: w, height: min(rows,h-y))),
            append(tile, to: &stream) else { return nil }
    }
    if stream.count > 0 { stream.put(0, 8-stream.count) }
    let size = stream.bytes.count - 20
    if size%2 != 0 { stream.bytes.append(0) }
    for j in 0..<4 {
      stream.bytes[4+j] = UInt8(truncatingIfNeeded: (12+size+size%2) >> (8*j))
      stream.bytes[16+j] = UInt8(truncatingIfNeeded: size >> (8*j))
    }
    return stream.bytes
  }

  private static func append(_ image: CGImage, to stream: inout Bits) -> Bool {
    let w = image.width, h = image.height
    guard
      let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4*w,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
      let base = ctx.data else { return false }
    defer { withExtendedLifetime(ctx) {} }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let pixels = base.assumingMemoryBound(to: UInt32.self)
    let rgba = base.assumingMemoryBound(to: UInt8.self)
    let reverse = reversed
    var i = 0
    while i < w*h {
      if i > 0 && pixels[i] == pixels[i-1] {
        var run = 1
        while run < 4096 && i+run < w*h && pixels[i+run] == pixels[i] { run += 1 }
        let n = run-1
        let extra = max(0, Int.bitWidth - n.leadingZeroBitCount - 2)
        let prefix = extra == 0 ? n : 2*extra + (n >> extra)
        stream.put(reverse[232+256+prefix], 9)
        stream.put(n & ((1 << extra)-1), extra)
        i += run
      } else {
        let a = Int(rgba[i*4+3])
        func channel(_ j: Int) -> Int {
          let v = Int(rgba[i*4+j])
          return a == 255 || a == 0 ? v : min(255, (255*v+a/2)/a)
        }
        let g = channel(1)
        stream.put(g < 232 ? reverse[g] >> 1 : reverse[g+232], g < 232 ? 8 : 9)
        stream.put(reverse[channel(0)] >> 1, 8)
        stream.put(reverse[channel(2)] >> 1, 8)
        stream.put(reverse[a] >> 1, 8)
        i += 1
      }
    }
    return true
  }
}
