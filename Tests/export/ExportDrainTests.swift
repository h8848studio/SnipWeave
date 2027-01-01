import AppKit
func testExportDrain() {
  var drain = ExportDrain()
  precondition(!drain.shouldWait())
  drain.begin()
  drain.begin()
  precondition(drain.shouldWait())
  precondition(!drain.complete())
  drain.begin()
  precondition(!drain.complete())
  precondition(drain.complete() && drain.pending == 0)
  drain.begin()
  precondition(!drain.complete())
  print("PASS export: quit waits for all writes and replies once")
}

@MainActor func testPendingSaves(_ source: CGImage) async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: folder) }
  let image = source.cropping(to: CGRect(x: 0, y: 0, width: 240, height: 120))!
  for mode in ["clear", "reopen", "keep"] {
    var shelf = CaptureShelf()
    shelf.limit = 5
    var replies = 0, errors = 0
    let exports = ExportCoordinator(historyGeneration: { shelf.recordingGeneration },
      record: { shelf.insert($0, png: $1) }, reply: { replies += 1 }, onError: { _ in errors += 1 })
    let ready = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
    let file = folder.appendingPathComponent(mode + ".png")
    exports.save(image, to: file, format: .png, quality: 1) { bytes, url in
      ready.signal()
      precondition(release.wait(timeout: .now() + 10) == .success)
      try bytes.write(to: url, options: .atomic)
    }
    precondition(ready.wait(timeout: .now() + 5) == .success)
    // A missing parent forces a real failure on the second write.
    let bad = folder.appendingPathComponent("absent/" + mode + ".png")
    exports.save(image, to: bad, format: .png, quality: 1)
    if mode == "clear" { shelf.clear() }
    if mode == "reopen" { shelf.limit = 0; shelf.limit = 5 }
    precondition(exports.terminationReply() == .terminateLater && replies == 0)
    release.signal()
    let deadline = ProcessInfo.processInfo.systemUptime + 10
    while !exports.isIdle && ProcessInfo.processInfo.systemUptime < deadline {
      try await Task.sleep(nanoseconds: 5_000_000)
    }
    precondition(exports.isIdle && replies == 1 && errors == 1)
    precondition(!FileManager.default.fileExists(atPath: bad.path))
    let bytes = try Data(contentsOf: file)
    let png = NSBitmapImageRep(data: bytes)!
    precondition(png.pixelsWide == 240 && png.pixelsHigh == 120)
    if mode == "keep" { precondition(shelf.entries.count == 1 && shelf.entries[0].png == bytes) }
    else { precondition(shelf.entries.isEmpty) }
    print("PASS pending saves:", mode, "PNG, failed write, history and single quit reply")
  }
}
