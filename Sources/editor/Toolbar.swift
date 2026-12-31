import AppKit

final class GlassBar: NSVisualEffectView {
  let row = NSStackView()
  // A toolbar lives for one capture. Resolve the current language once per bar.
  private let english = UILanguage.english
  private func label(_ key: String) -> String {
    UILanguage.text(key, english: english)
  }
  var arrangedSubviews: [NSView] { row.arrangedSubviews }
  override var fittingSize: NSSize { row.fittingSize }
  init() {
    super.init(frame: .zero)
    material = .popover
    state = .active
    blendingMode = .withinWindow
    wantsLayer = true
    layer?.cornerRadius = 12
    layer?.masksToBounds = true
    layer?.borderWidth = 1
    layer?.borderColor = NSColor.gray.withAlphaComponent(0.35).cgColor
    row.orientation = .horizontal
    row.spacing = 2
    row.edgeInsets = NSEdgeInsets(top: 6, left: 7, bottom: 6, right: 7)
    // The bar starts at zero size. Let the stack measure its contents before
    // the canvas positions the bar; never turn that initial frame into constraints.
    row.translatesAutoresizingMaskIntoConstraints = false
    addSubview(row)
    NSLayoutConstraint.activate([
      row.leadingAnchor.constraint(equalTo: leadingAnchor),
      row.topAnchor.constraint(equalTo: topAnchor),
    ])
  }
  required init?(coder: NSCoder) { fatalError() }
  func divider() {
    let line = NSBox()
    line.boxType = .separator
    line.widthAnchor.constraint(equalToConstant: 1).isActive = true
    line.heightAnchor.constraint(equalToConstant: 19).isActive = true
    row.addArrangedSubview(line)
  }
  @discardableResult func button(
    _ title: String, _ symbol: String, _ owner: Canvas, _ selector: Selector
  ) -> NSButton {
    let name = label(title)
    let b = NSButton(title: name, target: owner, action: selector)
    b.identifier = NSUserInterfaceItemIdentifier(title)
    let hint = [
      "tool.select": "V", "tool.copy": "↩ / ⌘C", "tool.save": "⌘S", "tool.undo": "⌘Z", "tool.redo": "⇧⌘Z", "tool.scroll": "L", "tool.cancel": "Esc",
      "tool.delete": "Delete", "tool.ocr": "O", "tool.qr": "Q", "tool.colorPicker": label("hint.colorPicker"), "tool.magnifier": label("hint.magnifier"),
    ]
    b.toolTip = name + (hint[title].map { "  " + $0 } ?? "")
    b.setAccessibilityLabel(name)
    b.isBordered = false
    b.bezelStyle = .regularSquare
    b.wantsLayer = true
    b.layer?.cornerRadius = 7
    b.widthAnchor.constraint(equalToConstant: 32).isActive = true
    b.heightAnchor.constraint(equalToConstant: 31).isActive = true
    b.font = .systemFont(ofSize: 10)
    if let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: name) {
      b.image = icon.withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
      b.imagePosition = .imageOnly
    }
    row.addArrangedSubview(b)
    return b
  }
}

extension Canvas {
  static let colors: [NSColor] = [
    .systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .systemPurple, .white,
    .black,
  ]
  static let widths: [CGFloat] = [1.5, 3, 5, 8]
  static let toolGroups = [
    [
      ("tool.select", "cursorarrow"), ("tool.rectangle", "rectangle"), ("tool.ellipse", "circle"), ("tool.arrow", "arrow.up.right"),
      ("tool.pen", "pencil"), ("tool.highlight", "highlighter"), ("tool.text", "textformat"), ("tool.number", "1.circle"),
      ("tool.pixelate", "checkerboard.rectangle"), ("tool.magnifier", "plus.magnifyingglass"),
    ],
    [("tool.style", "circle.fill"), ("tool.delete", "trash")],
    [("tool.undo", "arrow.uturn.backward"), ("tool.redo", "arrow.uturn.forward")],
    [("tool.ocr", "text.viewfinder"), ("tool.qr", "qrcode.viewfinder"), ("tool.colorPicker", "eyedropper")],
    [
      ("tool.scroll", "arrow.up.and.down.square"), ("tool.background", "photo.artframe"), ("tool.pin", "pin"),
      ("tool.save", "square.and.arrow.down"),
    ],
    [("tool.cancel", "xmark"), ("tool.copy", "checkmark")],
  ]
  static let editableTools = Array(toolGroups.dropLast().joined())
  static let toolNames = editableTools.map { $0.0 }
  static func ordered(_ order: [String], hidden: [String], stitched: Bool) -> [String] {
    var result = [String]()
    for t in order + toolNames
    where toolNames.contains(t) && !result.contains(t) && !hidden.contains(t)
      && !(stitched && t == "tool.scroll")
    { result.append(t) }
    return result + ["tool.cancel", "tool.copy"]
  }
  func makeBar() {
    let pref = UserDefaults.standard
    let visible = Self.ordered(
      LegacyTools.read("orderedTools", from: pref),
      hidden: LegacyTools.read("hiddenTools", from: pref), stitched: stitched)
    var last: Int?
    for title in visible {
      let idx = Self.toolGroups.firstIndex { $0.contains { $0.0 == title } }!
      if let last, last != idx { bar.divider() }
      last = idx
      let symbol = Self.toolGroups[idx].first { $0.0 == title }!.1
      let button = bar.button(title, symbol, self, #selector(action(_:)))
      if title == "tool.pixelate" { button.toolTip = L("mosaic.choose") }
    }
    bar.isHidden = true
    addSubview(bar)
    loadStyle()
  }
  private func makePalette() {
    for (i, name) in ["color.red", "color.orange", "color.yellow", "color.green", "color.blue", "color.purple", "color.white", "color.black"].enumerated() {
      let b = palette.button(name, "circle.fill", self, #selector(style(_:)))
      b.tag = i
      b.contentTintColor = Self.colors[i]
      b.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.2).cgColor
    }
    palette.divider()
    for (i, name) in ["width.thin", "width.regular", "width.thick", "width.extraThick"].enumerated() {
      let b = palette.button(name, "minus", self, #selector(style(_:)))
      b.tag = 10 + i
      let stroke = Self.widths[i]
      b.image = NSImage(size: NSSize(width: 21, height: 12), flipped: false) { r in
        NSColor.black.setFill()
        NSBezierPath(
          roundedRect: NSRect(x: 0, y: 6 - stroke / 2, width: 21, height: stroke),
          xRadius: stroke / 2, yRadius: stroke / 2
        ).fill()
        return true
      }
      b.image?.isTemplate = true
    }
    palette.isHidden = true
  }
  func loadStyle() {
    let pref = UserDefaults.standard
    let key = tool == "tool.highlight" ? "markerColor" : "inkColor"
    let index = pref.object(forKey: key) as? Int ?? (tool == "tool.highlight" ? 2 : 0)
    if Self.colors.indices.contains(index) { color = Self.colors[index] }
    let width = pref.object(forKey: "inkWidth") as? Int ?? 1
    if Self.widths.indices.contains(width) { thickness = Self.widths[width] }
  }
  @objc func style(_ sender: NSButton) {
    let isColor = sender.tag < 10
    if isColor {
      color = Self.colors[sender.tag]
      let kind = selected.map { marks[$0].tool } ?? tool
      UserDefaults.standard.set(sender.tag, forKey: kind == "tool.highlight" ? "markerColor" : "inkColor")
    } else {
      thickness = Self.widths[sender.tag - 10]
      UserDefaults.standard.set(sender.tag - 10, forKey: "inkWidth")
    }
    if let idx = selected {
      remember()
      if isColor { marks[idx].color = color } else { marks[idx].width = thickness }
    }
    toolbar()
    window?.makeFirstResponder(self)
    needsDisplay = true
  }
  func togglePalette() {
    guard let host = bar.superview else { return }
    if palette.arrangedSubviews.isEmpty { makePalette() }
    if palette.superview !== host {
      palette.removeFromSuperview()
      host.addSubview(palette)
    }
    placePalette(palette, in: host)
    palette.isHidden.toggle()
  }
  func placePalette(_ palette: GlassBar, in host: NSView) {
    let s = palette.fittingSize
    let up = bar.frame.minY - s.height - 6
    let down = bar.frame.maxY + 6
    var y = down + s.height <= host.bounds.height ? down : up
    if !host.isFlipped && up >= 0 { y = up }
    palette.frame = CGRect(
      x: max(0, min(host.bounds.width - s.width, bar.frame.midX - s.width / 2)), y: max(0, y),
      width: s.width, height: s.height)
  }
  func updateButtons() {
    for case let b as NSButton in bar.arrangedSubviews {
      let t = b.identifier!.rawValue
      let active =
        (t == "tool.background" && decoration.style != 0) || t == tool || (t == "tool.style" && !palette.isHidden)
      b.layer?.backgroundColor =
        active ? NSColor.controlAccentColor.withAlphaComponent(0.2).cgColor : NSColor.clear.cgColor
      b.contentTintColor = active ? .controlAccentColor : .labelColor
      switch t {
      case "tool.undo": b.isEnabled = document.canUndo
      case "tool.redo": b.isEnabled = document.canRedo
      case "tool.delete": b.isEnabled = selected != nil
      case "tool.style":
        b.contentTintColor = color
        if !active { b.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.25).cgColor }
      case "tool.cancel": b.contentTintColor = .systemRed
      case "tool.copy":
        b.contentTintColor = .white
        b.layer?.backgroundColor =
          NSColor(calibratedRed: 0.02, green: 0.58, blue: 0.4, alpha: 1).cgColor
      default: break
      }
    }
    guard !palette.isHidden else { return }
    for case let b as NSButton in palette.arrangedSubviews {
      let active = b.tag < 10 ? Self.colors[b.tag] == color : Self.widths[b.tag - 10] == thickness
      b.layer?.borderWidth = active ? 2 : 0
      b.layer?.borderColor = NSColor.controlAccentColor.cgColor
    }
  }
}
