import AppKit

final class GlassBar: NSVisualEffectView {
  let row = NSStackView()
  // A toolbar lives for one capture. Resolve the current language once per bar.
  private let english = UILanguage.english
  private func label(_ key: String) -> String {
    english ? UILanguage.translations[key] ?? key : key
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
    addSubview(row)
  }
  override func layout() {
    super.layout()
    row.frame = bounds
    row.layoutSubtreeIfNeeded()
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
      "选择": "V", "复制": "↩ / ⌘C", "保存": "⌘S", "撤销": "⌘Z", "重做": "⇧⌘Z", "长截图": "L", "取消": "Esc",
      "删除": "Delete", "文字识别": "O", "二维码": "Q", "取色": label("P · 点选原图复制 HEX"), "放大镜": label("M · 拖动画出 2× 放大区"),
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
      ("选择", "cursorarrow"), ("矩形", "rectangle"), ("圆形", "circle"), ("箭头", "arrow.up.right"),
      ("画笔", "pencil"), ("荧光笔", "highlighter"), ("文字", "textformat"), ("序号", "1.circle"),
      ("马赛克", "checkerboard.rectangle"), ("放大镜", "plus.magnifyingglass"),
    ],
    [("颜色与粗细", "circle.fill"), ("删除", "trash")],
    [("撤销", "arrow.uturn.backward"), ("重做", "arrow.uturn.forward")],
    [("文字识别", "text.viewfinder"), ("二维码", "qrcode.viewfinder"), ("取色", "eyedropper")],
    [
      ("长截图", "arrow.up.and.down.square"), ("背景", "photo.artframe"), ("贴图", "pin"),
      ("保存", "square.and.arrow.down"),
    ],
    [("取消", "xmark"), ("复制", "checkmark")],
  ]
  static let editableTools = Array(toolGroups.dropLast().joined())
  static let toolNames = editableTools.map { $0.0 }
  static func ordered(_ order: [String], hidden: [String], stitched: Bool) -> [String] {
    var result = [String]()
    for t in order + toolNames
    where toolNames.contains(t) && !result.contains(t) && !hidden.contains(t)
      && !(stitched && t == "长截图")
    { result.append(t) }
    return result + ["取消", "复制"]
  }
  func makeBar() {
    let pref = UserDefaults.standard
    let visible = Self.ordered(
      pref.stringArray(forKey: "orderedTools") ?? [],
      hidden: pref.stringArray(forKey: "hiddenTools") ?? [], stitched: stitched)
    var last: Int?
    for title in visible {
      let idx = Self.toolGroups.firstIndex { $0.contains { $0.0 == title } }!
      if let last, last != idx { bar.divider() }
      last = idx
      let symbol = Self.toolGroups[idx].first { $0.0 == title }!.1
      bar.button(title, symbol, self, #selector(action(_:)))
    }
    bar.isHidden = true
    addSubview(bar)
    loadStyle()
  }
  private func makePalette() {
    for (i, name) in ["红色", "橙色", "黄色", "绿色", "蓝色", "紫色", "白色", "黑色"].enumerated() {
      let b = palette.button(name, "circle.fill", self, #selector(style(_:)))
      b.tag = i
      b.contentTintColor = Self.colors[i]
      b.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.2).cgColor
    }
    palette.divider()
    for (i, name) in ["细", "标准", "粗", "特粗"].enumerated() {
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
    let key = tool == "荧光笔" ? "markerColor" : "inkColor"
    let index = pref.object(forKey: key) as? Int ?? (tool == "荧光笔" ? 2 : 0)
    if Self.colors.indices.contains(index) { color = Self.colors[index] }
    let width = pref.object(forKey: "inkWidth") as? Int ?? 1
    if Self.widths.indices.contains(width) { thickness = Self.widths[width] }
  }
  @objc func style(_ sender: NSButton) {
    let isColor = sender.tag < 10
    if isColor {
      color = Self.colors[sender.tag]
      let kind = selected.map { marks[$0].tool } ?? tool
      UserDefaults.standard.set(sender.tag, forKey: kind == "荧光笔" ? "markerColor" : "inkColor")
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
    let s = palette.fittingSize
    let up = bar.frame.minY - s.height - 6
    let down = bar.frame.maxY + 6
    var y = down + s.height <= host.bounds.height ? down : up
    if !host.isFlipped && up >= 0 { y = up }
    palette.frame = CGRect(
      x: max(0, min(host.bounds.width - s.width, bar.frame.midX - s.width / 2)), y: max(0, y),
      width: s.width, height: s.height)
    palette.isHidden.toggle()
  }
  func updateButtons() {
    for case let b as NSButton in bar.arrangedSubviews {
      let t = b.identifier!.rawValue
      let active =
        (t == "背景" && decoration.style != 0) || t == tool || (t == "颜色与粗细" && !palette.isHidden)
      b.layer?.backgroundColor =
        active ? NSColor.controlAccentColor.withAlphaComponent(0.2).cgColor : NSColor.clear.cgColor
      b.contentTintColor = active ? .controlAccentColor : .labelColor
      switch t {
      case "撤销": b.isEnabled = !history.isEmpty
      case "重做": b.isEnabled = !future.isEmpty
      case "删除": b.isEnabled = selected != nil
      case "颜色与粗细":
        b.contentTintColor = color
        if !active { b.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.25).cgColor }
      case "取消": b.contentTintColor = .systemRed
      case "复制":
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
