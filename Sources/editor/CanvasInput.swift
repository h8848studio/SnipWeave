import AppKit

extension Canvas {
  func handleKey(with e: NSEvent) {
    switch e.keyCode {
    case 53:
      if toolsReady && (!palette.isHidden || mosaicBar?.isHidden == false) {
        mosaicBar?.isHidden = true
        palette.isHidden = true
        toolbar()
      } else if selected != nil {
        selected = nil
        toolbar()
        needsDisplay = true
      } else {
        app.capture.cancel()
      }
    case _ where region.isEmpty || mode == .draw || didTransform: break
    case 123...126 where !stitched:
      guard e.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return }
      nudge(e.keyCode, fast: e.modifierFlags.contains(.shift))
    case 36, 76: finish(false)
    case 51, 117: deleteSelection()
    case 6 where e.modifierFlags.contains(.command): changeHistory(e.modifierFlags.contains(.shift))
    case 9 where !e.modifierFlags.contains(.command):
      mosaicBar?.isHidden = true
      tool = "tool.select"
      toolbar()
    case 8 where e.modifierFlags.contains(.command): finish(false)
    case 1 where e.modifierFlags.contains(.command): finish(true)
    case 31, 12, 35, 46:
      guard e.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return }
      let name = [31: "tool.ocr", 12: "tool.qr", 35: "tool.colorPicker", 46: "tool.magnifier"][Int(e.keyCode)]
      if let b = bar.arrangedSubviews.compactMap({ $0 as? NSButton }).first(where: {
        $0.identifier?.rawValue == name
      }) {
        action(b)
      }
    case 37 where !stitched: scroll()
    default: break
    }
  }
  func point(_ e: NSEvent) -> CGPoint {
    let p = convert(e.locationInWindow, from: nil)
    return CGPoint(
      x: max(0, min(bounds.width, p.x.rounded())), y: max(0, min(bounds.height, p.y.rounded())))
  }

  func beginCanvasDrag(with e: NSEvent) {
    if let surface = window as? Surface, !stitched { app.capture.choose(surface) }
    commit()
    let p = point(e)
    if toolsReady { palette.isHidden = true; mosaicBar?.isHidden = true }
    didTransform = false
    original = nil
    start = p
    old = region
    cursorPoint = nil
    hoverRect = .zero
    if tool == "tool.colorPicker" {
      mode = .idle
      if let c = sampledColor(at: convert(e.locationInWindow, from: nil)), let hex = hexColor(c) {
        guard LocalClipboard.put(hex) else { return }
        showSample(hex)
        color = c
        tool = stitched ? "tool.rectangle" : ""
        toolbar()
        if let b = bar.arrangedSubviews.compactMap({ $0 as? NSButton }).first(where: {
          $0.identifier?.rawValue == "tool.colorPicker"
        }) {
          b.toolTip = L("color.copied") + hex + L("color.pickerSuffix")
        }
      }
      return
    }
    if tool == "tool.select" && region.contains(p) {
      if e.clickCount == 2
        && !marks.contains(where: { $0.frame.insetBy(dx: -5, dy: -5).contains(p) })
      {
        finish(false)
        return
      }
      selectObject(p, clicks: e.clickCount)
      toolbar()
      needsDisplay = true
      return
    }
    selected = nil
    if region.contains(p) && e.clickCount == 2 {
      if mode == .number, let last = marks.last, last.tool == "tool.number", let a = last.pts.first,
        hypot(p.x - a.x, p.y - a.y) < 5
      {
        marks.removeLast()
      }
      finish(false)
      return
    }
    if !stitched, !region.isEmpty,
      let h = handles.firstIndex(where: { hypot($0.x - p.x, $0.y - p.y) < 7 })
    {
      mode = .resize
      handle = h
    } else if region.contains(p) && tool == "tool.text" {
      beginText(p)
      return
    } else if region.contains(p) && tool == "tool.number" {
      remember()
      let number = (marks.filter { $0.tool == "tool.number" }.compactMap { Int($0.text) }.max() ?? 0) + 1
      marks.append(Mark(tool: tool, pts: [p], color: color, text: String(number), width: thickness))
      mode = .number
    } else if region.contains(p) && !tool.isEmpty {
      mode = .draw
      marks.append(Mark(tool: tool, pts: [p], color: color, width: thickness, mosaic: mosaicStyle))
    } else if stitched {
      mode = .idle
      return
    } else if region.contains(p) {
      mode = .move
    } else {
      mode = .selectRegion
      // Prepare only the chosen display, after mouseDown returns. A quick click
      // still goes through the synchronous toolbar() path on mouseUp.
      if !long && !toolsReady {
        DispatchQueue.main.async { [weak self] in
          guard let self, self.window?.isVisible == true else { return }
          self.prepareTools()
        }
      }
      cursorPoint = p
      region = .zero
      document = EditorDocument()
      tool = ""
    }
    if toolsReady && !stitched {
      if mode == .selectRegion || mode == .move || mode == .resize {
        bar.isHidden = true
      } else if mode == .draw {
        avoidStroke(at: p)
      }
    }
    needsDisplay = true
  }
  private func avoidStroke(at point: CGPoint) {
    // Long shots have a fixed toolbar outside the scroll viewport.
    guard !stitched, toolsReady, region.intersects(bar.frame) else { return }
    // A wider exit margin avoids flickering along the edge of the bar.
    let margin: CGFloat = bar.isHidden ? 32 : 16
    let hide = bar.frame.insetBy(dx: -margin, dy: -margin).contains(point)
    if hide != bar.isHidden { bar.isHidden = hide }
  }
  func continueCanvasDrag(with e: NSEvent) {
    let p = point(e)
    if mode == .selectRegion || mode == .resize { cursorPoint = p }
    switch mode {
    case .selectRegion: region = box(start, p)
    case .move:
      region.origin = CGPoint(
        x: max(0, min(bounds.width - old.width, old.minX + p.x - start.x)),
        y: max(0, min(bounds.height - old.height, old.minY + p.y - start.y)))
    case .resize:
      var a = old.origin
      var b = CGPoint(x: old.maxX, y: old.maxY)
      if [0, 6, 7].contains(handle) { a.x = p.x }
      if [2, 3, 4].contains(handle) { b.x = p.x }
      if [0, 1, 2].contains(handle) { a.y = p.y }
      if [4, 5, 6].contains(handle) { b.y = p.y }
      region = box(a, b)
    case .translate, .stretch: transformObject(p)
    case .draw:
      avoidStroke(at: p)
      guard !marks.isEmpty else { return }
      let i = marks.count - 1
      if marks[i].pts.count > 1 && !["tool.pen", "tool.highlight"].contains(tool) {
        marks[i].pts[1] = p
      } else {
        marks[i].pts.append(p)
      }
    default: break
    }
    needsDisplay = true
  }
  func endCanvasDrag(with e: NSEvent) {
    didTransform = false
    original = nil
    if mode == .draw {
      document.commitStroke()
      mode = .idle
    }
    if mode == .text { return }
    cursorPoint = nil
    if mode == .selectRegion, !long, old.isEmpty {
      let end = point(e)
      if hypot(end.x-start.x, end.y-start.y) < 3, region.width < 3, region.height < 3,
         let target = targets.first(where: { $0.contains(start) }) {
        region = target
      }
    }
    guard region.width >= 3, region.height >= 3 else {
      region = .zero
      needsDisplay = true
      return
    }
    if long && mode == .selectRegion && region.height >= 120 && region.width >= 80 {
      scroll()
      return
    }
    toolbar()
    needsDisplay = true
  }
}
