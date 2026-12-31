import AppKit
import CoreImage

enum MosaicStyle: Int {
  case blocks, frost

  private static let context = CIContext(options: [.cacheIntermediates: false])

  // Work on a small raster of just the selected area. Clamp the blur at
  // its edges so that neither transparent borders nor outside pixels leak in.
  func mask(_ crop: CGImage, size: CGSize) -> CGImage? {
    let step: CGFloat = self == .blocks ? 12 : 4
    guard let c = CGContext(
      data: nil, width: max(1, Int(size.width / step)), height: max(1, Int(size.height / step)),
      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    let extent = CGRect(x: 0, y: 0, width: c.width, height: c.height)
    if self == .frost { c.interpolationQuality = .high }
    c.draw(crop, in: extent)
    if self == .blocks { return c.makeImage() }
    c.setFillColor(gray: 1, alpha: 0.16)
    c.fill(extent)
    guard let sample = c.makeImage() else { return nil }
    let blurred = CIImage(cgImage: sample).clampedToExtent().applyingGaussianBlur(sigma: 3)
    return Self.context.createCGImage(blurred, from: extent)
  }
}

extension AnnotationRenderer {
  func drawMosaic(_ style: MosaicStyle, in clip: CGRect) {
    guard !clip.isEmpty else { return }
    let key = NSValue(rect: clip)
    let mask: CGImage?
    if style == .frost, let cached = frostCache.object(forKey: key) {
      mask = cached
    } else {
      let pixels = clip.applying(CGAffineTransform(scaleX: factor, y: factor))
      mask = image.cropping(to: pixels).flatMap { style.mask($0, size: clip.size) }
      if style == .frost, let mask {
        frostCache.setObject(mask, forKey: key, cost: mask.bytesPerRow * mask.height)
      }
    }
    guard let mask else {
      NSColor.black.setFill()
      clip.fill()
      return
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current?.imageInterpolation = style == .blocks ? .none : .high
    NSImage(cgImage: mask, size: clip.size).draw(
      in: clip, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
  }

}

extension Canvas {
  func showMosaicChoices() {
    guard let host = bar.superview else { return }
    if mosaicBar == nil {
      let choices = NSSegmentedControl(labels: [L("mosaic.blocks"), L("mosaic.frost")],
        trackingMode: .selectOne, target: self, action: #selector(chooseMosaic(_:)))
      choices.selectedSegment = mosaicStyle.rawValue
      let panel = GlassBar()
      panel.row.addArrangedSubview(choices)
      host.addSubview(panel)
      mosaicBar = panel
    }
    if let mosaicBar {
      placePalette(mosaicBar, in: host)
      mosaicBar.isHidden = false
    }
  }

  @objc func chooseMosaic(_ sender: NSSegmentedControl) {
    guard let style = MosaicStyle(rawValue: sender.selectedSegment) else { return }
    mosaicStyle = style
    mosaicBar?.isHidden = true
    window?.makeFirstResponder(self)
    updateButtons()
  }
}
