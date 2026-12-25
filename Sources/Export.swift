import SwiftUI
import UniformTypeIdentifiers
import ImageIO

enum OutputFormat: String, CaseIterable {
  case png = "PNG", jpeg = "JPEG", webp = "WebP"
  var ext: String { self == .jpeg ? "jpg" : rawValue.lowercased() }
  var type: UTType {
    switch self {
    case .png: return .png
    case .jpeg: return .jpeg
    case .webp: return .webP
    }
  }
  func encode(_ image: CGImage, quality: Double = 0.9) -> Data? {
    if self == .webp { return WebP.encode(image) }
    var source = image
    var options = [CFString: Any]()
    if self == .jpeg {
      guard let c = CGContext(data: nil, width: image.width, height: image.height,
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
      let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
      c.setFillColor(gray: 1, alpha: 1)
      c.fill(rect)
      c.draw(image, in: rect)
      guard let flat = c.makeImage() else { return nil }
      source = flat
      options[kCGImageDestinationLossyCompressionQuality] = min(1, max(0.1, quality))
    }
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(dest, source, options as CFDictionary)
    return CGImageDestinationFinalize(dest) ? data as Data : nil
  }
}

enum FileNaming {
  static let standard = "SnipWeave-{date}-{time}"
  static func name(_ pattern: String, width: Int, height: Int, date: Date = Date()) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    let day = f.string(from: date)
    f.dateFormat = "HH-mm-ss"
    let expanded = pattern.replacingOccurrences(of: "{date}", with: day)
      .replacingOccurrences(of: "{time}", with: f.string(from: date))
      .replacingOccurrences(of: "{width}", with: String(width))
      .replacingOccurrences(of: "{height}", with: String(height))
    let bad = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:"))
    let clean = expanded.components(separatedBy: bad).joined(separator: "-")
      .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    var name = ""
    for ch in clean {
      if name.utf8.count + String(ch).utf8.count > 200 { break }
      name.append(ch)
    }
    return name.isEmpty ? "SnipWeave-" + day + "-" + f.string(from: date) : name
  }
}

struct ExportSettings: View {
  @AppStorage("saveFolder") var folder = ""
  @AppStorage("savePattern") var pattern = FileNaming.standard
  @AppStorage("saveFormat") var format = OutputFormat.png
  @AppStorage("jpegQuality") var quality = 0.9
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      GroupBox {
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Label(folder.isEmpty ? L("export.lastFolder") : NSString(string: folder).abbreviatingWithTildeInPath,
                  systemImage: "folder").lineLimit(1).truncationMode(.middle).help(folder)
            Spacer()
            Button(L("export.chooseFolder")) {
              let p = NSOpenPanel()
              p.canChooseDirectories = true
              p.canChooseFiles = false
              p.canCreateDirectories = true
              if p.runModal() == .OK, let url = p.url { folder = url.path }
            }
          }
          Divider()
          TextField(L("export.template"), text: $pattern)
          Text("{date}   {time}   {width}   {height}").font(.system(.caption, design: .monospaced))
          Text(FileNaming.name(pattern, width: 1280, height: 800) + "." + format.ext)
            .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
        }.padding(10)
      }
      Picker(L("export.format"), selection: $format) {
        ForEach(OutputFormat.allCases, id: \.self) { f in Text(f.rawValue).tag(f) }
      }.pickerStyle(.segmented)
      if format == .jpeg {
        HStack {
          Text(L("export.quality"))
          Slider(value: $quality, in: 0.1...1, step: 0.05)
          Text("\(Int((quality*100).rounded()))%").monospacedDigit()
        }
        Text(L("export.jpegHint")).font(.caption)
      } else if format == .webp {
        Text(L("export.webpHint")).font(.caption)
      }
      Text(L("export.confirmHint")).foregroundStyle(.secondary)
      Button(L("settings.reset")) {
        folder = ""; pattern = FileNaming.standard; quality = 0.9; format = .png
      }
    }
  }
}

func exportImage(_ image: CGImage, save: Bool = false) {
  guard save else {
    guard let png = OutputFormat.png.encode(image) else { alert(L("export.failed")); return }
    if LocalClipboard.putPNG(png) { app.record(image, png) } else { alert(L("clipboard.writeFailed")) }
    return
  }
  let pref = UserDefaults.standard
  var format = OutputFormat(rawValue: pref.string(forKey: "saveFormat") ?? "") ?? .png
  if format == .webp && max(image.width, image.height) > 16384 {
    let a = NSAlert()
    a.messageText = L("export.webpLimit")
    a.addButton(withTitle: "PNG")
    a.addButton(withTitle: L("tool.cancel"))
    guard a.runModal() == .alertFirstButtonReturn else { return }
    format = .png
  }
  let panel = NSSavePanel()
  panel.allowedContentTypes = [format.type]
  panel.isExtensionHidden = false
  panel.canCreateDirectories = true
  if let folder = pref.string(forKey: "saveFolder"), !folder.isEmpty {
    panel.directoryURL = URL(fileURLWithPath: folder, isDirectory: true)
  }
  panel.nameFieldStringValue = FileNaming.name(pref.string(forKey: "savePattern") ?? FileNaming.standard,
    width: image.width, height: image.height) + "." + format.ext
  NSApp.activate(ignoringOtherApps: true)
  guard panel.runModal() == .OK, let url = panel.url else { return }
  let quality = pref.object(forKey: "jpegQuality") as? Double ?? 0.9
  let chosen = format
  let history = app.shelf.limit > 0
  let token = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: L("export.title"))
  app.pendingExports += 1
  exportQueue.async {
    defer {
      ProcessInfo.processInfo.endActivity(token)
      DispatchQueue.main.async {
        app.pendingExports -= 1
        if app.pendingExports == 0 && app.waitingForExports { NSApp.reply(toApplicationShouldTerminate: true) }
      }
    }
    do {
      let png: Data? = try autoreleasepool {
        guard let data = chosen.encode(image, quality: quality) else {
          throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url, options: .atomic)
        return chosen == .png && history ? data : nil
      }
      if history, let bytes = png ?? OutputFormat.png.encode(image) {
        DispatchQueue.main.async { app.record(image, bytes) }
      }
    } catch {
      DispatchQueue.main.async { alert(error.localizedDescription) }
    }
  }
}
private let exportQueue = DispatchQueue(label: "SnipWeave.Export", qos: .userInitiated)
