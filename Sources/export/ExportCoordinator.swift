import AppKit
import UniformTypeIdentifiers

// A modal save can outlive its originating capture. Drain every accepted
// write before replying to AppKit, including failed writes.
struct ExportDrain {
  private(set) var pending = 0
  private var quitting = false

  mutating func begin() { pending += 1 }

  mutating func shouldWait() -> Bool {
    quitting = pending > 0
    return quitting
  }

  mutating func complete() -> Bool {
    precondition(pending > 0)
    pending -= 1
    guard quitting && pending == 0 else { return false }
    quitting = false
    return true
  }
}

final class ExportCoordinator {
  private var drain = ExportDrain()
  private let queue = DispatchQueue(label: "SnipWeave.Export", qos: .userInitiated)
  private let record: (CGImage, Data) -> Void
  private let historyGeneration: () -> UInt64?
  var isIdle: Bool { drain.pending == 0 }

  private let reply: () -> Void
  private let onError: (String) -> Void

  init(historyGeneration: @escaping () -> UInt64?, record: @escaping (CGImage, Data) -> Void,
       reply: @escaping () -> Void = { NSApp.reply(toApplicationShouldTerminate: true) },
       onError: @escaping (String) -> Void = alert) {
    self.reply = reply
    self.onError = onError
    self.historyGeneration = historyGeneration
    self.record = record
  }

  // Main queue only. A late completion may finish the file but not refill cleared history.
  func recordSavedImage(_ image: CGImage, _ bytes: Data, generation: UInt64) {
    guard historyGeneration() == generation else { return }
    record(image, bytes)
  }

  func terminationReply() -> NSApplication.TerminateReply {
    drain.shouldWait() ? .terminateLater : .terminateNow
  }

  func exportImage(_ image: CGImage, save: Bool = false) {
    guard save else {
      guard let png = OutputFormat.png.encode(image) else { alert(L("export.failed")); return }
      if LocalClipboard.putPNG(png) { record(image, png) } else { alert(L("clipboard.writeFailed")) }
      return
    }
    let pref = UserDefaults.standard
    var format = OutputFormat(rawValue: pref.string(forKey: "saveFormat") ?? "") ?? .png
    if format == .webp && !WebP.supports(width: image.width, height: image.height) {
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
    self.save(image, to: url, format: format, quality: quality)
  }

  func save(_ image: CGImage, to url: URL, format chosen: OutputFormat, quality: Double,
            write: @escaping (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }) {
    let generation = historyGeneration()
    let token = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: L("export.title"))
    drain.begin()
    queue.async { [self] in
      defer {
        ProcessInfo.processInfo.endActivity(token)
        DispatchQueue.main.async { [self] in
          if drain.complete() { reply() }
        }
      }
      do {
        let png: Data? = try autoreleasepool {
          guard let data = chosen.encode(image, quality: quality) else {
            throw CocoaError(.fileWriteUnknown)
          }
          try write(data, url)
          return chosen == .png && generation != nil ? data : nil
        }
        if let generation, let bytes = png ?? OutputFormat.png.encode(image) {
          DispatchQueue.main.async { [self] in
            recordSavedImage(image, bytes, generation: generation)
          }
        }
      } catch {
        DispatchQueue.main.async { [self] in onError(error.localizedDescription) }
      }
    }
  }
}
