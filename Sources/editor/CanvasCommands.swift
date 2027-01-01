import AppKit

extension Canvas {
  @objc func action(_ b: NSButton) {
    commit()
    let t = b.identifier!.rawValue
    mosaicBar?.isHidden = true
    if t != "tool.style" { palette.isHidden = true }
    switch t {
    case "tool.ocr", "tool.qr":
      guard let host = window?.contentView, let im = render() else { return }
      _ = ResultOverlay(host: host, canvas: self, image: im, qr: t == "tool.qr")
      return
    case "tool.copy": finish(false)
    case "tool.save": finish(true)
    case "tool.background":
      openBackdrop()
      return
    case "tool.pin":
      if let im = outputImage(), let display = app.capture.screen {
        let scale = app.capture.scale
        app.capture.cancel()
        app.pins.pin(im, scale: scale, screen: display)
      }
    case "tool.cancel": app.capture.cancel()
    case "tool.scroll": scroll()
    case "tool.delete": deleteSelection()
    case "tool.undo": changeHistory(false)
    case "tool.redo": changeHistory(true)
    case "tool.style": togglePalette()
    case "tool.pixelate":
      selected = nil
      tool = t
      showMosaicChoices()
    default:
      selected = nil
      tool = !stitched && tool == t ? "" : t
      loadStyle()
    }
    window?.makeFirstResponder(self)
    toolbar()
    needsDisplay = true
  }
  // The display snapshot predates every selection overlay. Never sample
  // the animated transition from the selection surface as the first strip.
  func scrollSeed() -> CGImage? {
    image.cropping(to: region.applying(CGAffineTransform(scaleX: factor, y: factor)))
  }
  func scroll() {
    guard region.height >= 120, region.width >= 80 else {
      alert(L("scroll.minSize"))
      return
    }
    if !marks.isEmpty {
      alert(L("scroll.undoFirst"))
      return
    }
    guard let seed = scrollSeed() else {
      alert(L("scroll.failed"))
      return
    }
    app.capture.scroll(region, firstFrame: seed)
  }
  func commit() {
    guard let field = input else { return }
    document.commitText(field.stringValue, origin: field.frame.origin, color: color, width: thickness)
    editing = nil
    toolbar()
    input = nil
    field.removeFromSuperview()
    window?.makeFirstResponder(self)
    needsDisplay = true
  }
  @objc func enterText() { commit() }
  func finish(_ save: Bool) {
    guard let im = outputImage() else { return }
    app.capture.cancel()
    app.exports.exportImage(im, save: save)
  }
}
