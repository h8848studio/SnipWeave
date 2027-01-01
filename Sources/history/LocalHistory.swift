import AppKit

// This app never observes the pasteboard. Only explicit exports are recorded.
enum LocalClipboard {
  @discardableResult static func put(_ text: String) -> Bool {
    let pb = NSPasteboard.general
    pb.prepareForNewContents(with: .currentHostOnly)
    return pb.setString(text, forType: .string)
  }
  static func putPNG(_ data: Data) -> Bool {
    let pb = NSPasteboard.general
    pb.prepareForNewContents(with: .currentHostOnly)
    return pb.setData(data, forType: .png)
  }
}

struct CaptureShelf {
  struct Entry {
    let png: Data
    let icon: NSImage
    let title: String
  }
  private(set) var entries: [Entry] = []
  // Clearing history must invalidate pending saves even if the shelf is empty.
  private var generation: UInt64 = 0
  var recordingGeneration: UInt64? { limit > 0 ? generation : nil }
  var limit: Int = 0 {
    didSet {
      if limit <= 0 { clear() } else { trim() }
    }
  }
  private mutating func trim() {
    while !entries.isEmpty
      && (entries.count > limit || entries.reduce(0, { $0 + $1.png.count }) > 96 * 1024 * 1024)
    {
      entries.removeLast()
    }
  }
  mutating func clear() {
    generation &+= 1
    entries.removeAll()
  }
  mutating func insert(_ im: CGImage, png: Data) {
    guard limit > 0, png.count <= 96 * 1024 * 1024 else { return }
    if entries.first?.png == png { return }
    let k = min(96 / CGFloat(im.width), 80 / CGFloat(im.height))
    let w = max(1, Int(CGFloat(im.width) * k))
    let h = max(1, Int(CGFloat(im.height) * k))
    guard
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return }
    ctx.draw(im, in: CGRect(x: 0, y: 0, width: w, height: h))
    guard let tiny = ctx.makeImage() else { return }
    let icon = NSImage(cgImage: tiny, size: NSSize(width: CGFloat(w) / 2, height: CGFloat(h) / 2))
    let time = Date().formatted(date: .omitted, time: .standard)
    entries.insert(
      Entry(png: png, icon: icon, title: "\(time)   ·   \(im.width) × \(im.height)"), at: 0)
    trim()
  }
}

extension App {
  func setupShelf(_ menu: NSMenu) {
    shelf.limit = UserDefaults.standard.integer(forKey: "snapHistoryLimit")
    let entry = NSMenuItem(title: L("history.title"), action: nil, keyEquivalent: "")
    menu.addItem(entry)
    entry.submenu = shelfMenu
    rebuildShelf()
  }
  func rebuildShelf() {
    let m = shelfMenu
    m.removeAllItems()
    m.autoenablesItems = false
    let label = m.addItem(withTitle: L("history.session"), action: nil, keyEquivalent: "")
    label.isEnabled = false
    for (idx, entry) in shelf.entries.enumerated() {
      let b = m.addItem(withTitle: entry.title, action: #selector(recall(_:)), keyEquivalent: "")
      b.target = self
      b.image = entry.icon
      b.tag = idx
    }
    m.addItem(.separator())
    for n in [0, 5, 10, 20] {
      let title = n == 0 ? L("history.disable") : (LF("history.keepLast", n))
      let b = m.addItem(withTitle: title, action: #selector(setLimit(_:)), keyEquivalent: "")
      b.tag = n
      b.target = self
      b.state = shelf.limit == n ? .on : .off
    }
    m.addItem(.separator())
    let clear = m.addItem(withTitle: L("history.clearSession"), action: #selector(clearShelf), keyEquivalent: "")
    clear.isEnabled = !shelf.entries.isEmpty
    clear.target = self
  }
  func record(_ im: CGImage, _ png: Data) {
    guard shelf.limit > 0 else { return }
    shelf.insert(im, png: png)
    rebuildShelf()
  }
  @objc func recall(_ b: NSMenuItem) {
    guard shelf.entries.indices.contains(b.tag) else { return }
    if !LocalClipboard.putPNG(shelf.entries[b.tag].png) { alert(L("clipboard.copyFailed")) }
  }
  @objc func setLimit(_ b: NSMenuItem) {
    shelf.limit = b.tag
    UserDefaults.standard.set(b.tag, forKey: "snapHistoryLimit")
    rebuildShelf()
  }
  @objc func clearShelf() {
    shelf.clear()
    rebuildShelf()
  }
}
