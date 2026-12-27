import CoreGraphics

func testSparseRows() {
  // Thin lines on a tall page can fall entirely between coarse sample rows.
  for dark in [false, true] {
    let c = CGContext(data: nil, width: 256, height: 2000, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
    c.setFillColor(gray: dark ? 0 : 1, alpha: 1)
    c.fill(CGRect(x: 0, y: 0, width: 256, height: 2000))
    func slice(_ n: Int) -> CGImage {
      c.makeImage()!.cropping(to: CGRect(x: 0, y: n, width: 256, height: 1600))!
    }
    let blank = slice(0)
    precondition(Rows(blank).shift(to: Rows(slice(120))) == 0)
    c.setFillColor(gray: dark ? 1 : 0, alpha: 1)
    for (y, width) in [(565, 48), (681, 100), (917, 80), (1169, 152), (1249, 36)] {
      c.fill(CGRect(x: 56, y: 1999 - y, width: width, height: 1))
    }
    var sparse = Join(slice(0))
    for n in [128, 240, 156, 0] {
      let result = sparse.add(slice(n))
      print("Sparse", dark, n, result, sparse.offset)
      precondition(sparse.offset == n)
    }
    precondition(sparse.add(blank) == .noMatch)
    for y in stride(from: 0, to: 2000, by: 40) {
      c.setFillColor(gray: dark ? 0 : 1, alpha: 1)
      c.fill(CGRect(x: 0, y: y, width: 256, height: 40))
      c.setFillColor(gray: dark ? 1 : 0, alpha: 1)
      c.fill(CGRect(x: 56, y: y, width: 120, height: 3))
    }
    let repeated = Rows(slice(0)).shift(to: Rows(slice(17)))
    precondition(repeated == nil || repeated == 0)
  }
  print("PASS sparse lines, blank and ambiguous regions on light and dark pages")
}

// A patterned static page, plus a small overlay changing in just one band.
func testScrollRecovery() {
  let w = 256, h = 600
  let c = CGContext(data: nil, width: w, height: 2400, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
  var value: UInt32 = 77
  for y in 0..<2400 {
    for x in stride(from: 0, to: w, by: 16) {
      value = value &* 1664525 &+ 1013904223
      c.setFillColor(gray: CGFloat(value >> 24) / 255, alpha: 1)
      c.fill(CGRect(x: x, y: y, width: 16, height: 1))
    }
  }
  let page = c.makeImage()!
  func slice(_ y: Int) -> CGImage {
    page.cropping(to: CGRect(x: 0, y: y, width: w, height: h))!
  }
  var j = Join(slice(0))
  precondition(j.add(slice(450)) == .stitched)
  precondition(j.add(slice(880)) == .stitched)
  precondition(j.add(slice(1600)) == .noMatch && j.offset == 880)
  precondition(j.add(slice(1250)) == .stitched)
  precondition(j.add(slice(810)) == .trimmed(440) && j.undoTrim())
  let expected = page.cropping(to: CGRect(x: 0, y: 0, width: w, height: h + 1250))!
  precondition(Rows(j.finish()!).data == Rows(expected).data)
  let changed = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
  changed.draw(slice(1500), in: CGRect(x: 0, y: 0, width: w, height: h))
  changed.setFillColor(gray: 1, alpha: 1)
  changed.fill(CGRect(x: 96, y: 200, width: 48, height: 300))
  precondition(j.add(changed.makeImage()!) == .stitched && j.offset == 1500)
  precondition(j.add(slice(1700)) == .stitched && j.offset == 1700)
  print("PASS rapid scroll, lossless reconnect, reverse undo, local change and no-overlap rejection")
}
