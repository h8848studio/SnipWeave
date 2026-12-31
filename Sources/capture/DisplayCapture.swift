import AppKit
import ScreenCaptureKit

// The cache contains filters, never screen pixels or window targets.
// All writes after a suspension check cancellation before reusing the cache.
final class DisplayCapture {
  private var displayFilters = [CGDirectDisplayID: SCContentFilter]()
  private(set) var filtersExcludeSelf = false

  func invalidate() {
    displayFilters.removeAll()
    filtersExcludeSelf = false
  }

  @MainActor func candidates(long: Bool) async throws -> [CaptureCoordinator.Candidate] {
    try Task.checkCancellation()
    let screens = NSScreen.screens.compactMap { s -> (NSScreen, CGDirectDisplayID)? in
      guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
      else { return nil }
      return (s, id.uint32Value)
    }
    let refresh = screens.contains { displayFilters[$0.1] == nil }
    // Warm area captures overlap discovery of current windows with the snapshots.
    let discovery = Task { () throws -> SCShareableContent? in
      guard refresh || !long else { return nil }
      return try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }
    defer { discovery.cancel() }
    if refresh {
      guard let content = try await discovery.value, !Task.isCancelled else { throw CancellationError() }
      let excluded = content.applications.filter { $0.processID == getpid() }
      filtersExcludeSelf = !excluded.isEmpty
      displayFilters.removeAll()
      for display in content.displays {
        displayFilters[display.displayID] = SCContentFilter(
          display: display, excludingApplications: excluded, exceptingWindows: [])
      }
    }
    let plans = screens.compactMap { s, id -> (NSScreen, SCContentFilter, CGRect, CGFloat, CGRect)? in
      guard let f = displayFilters[id] else { return nil }
      return (s, f, CGRect(origin: .zero, size: s.frame.size), s.backingScaleFactor,
              CGDisplayBounds(id))
    }
    var surfaces = [Surface]()
    var targets = [CGRect]()
    // Submit all captures before waiting. Keep screen order independent of completion order.
    let images = try await withThrowingTaskGroup(of: (Int, CGImage).self) { group in
      for (index, (_, f, bounds, scale, _)) in plans.enumerated() {
        group.addTask { @MainActor in
          try Task.checkCancellation()
          return (index, try await self.frame(f, bounds, scale: scale))
        }
      }
      // Build hidden windows while ScreenCaptureKit renders; keep them off screen.
      await Task.yield()
      try Task.checkCancellation()
      for (s, _, _, _, _) in plans {
        let w = Surface(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.level = .screenSaver
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.isReleasedWhenClosed = false
        w.acceptsMouseMovedEvents = true
        surfaces.append(w)
      }
      // A failed window lookup must not discard successful area snapshots.
      if !long, let current = try? await discovery.value, !Task.isCancelled {
        targets = visibleWindowRects(allowed: Set(current.windows.map { $0.windowID }))
      }
      var results = [Int: CGImage]()
      for try await (index, image) in group { results[index] = image }
      return results
    }
    guard !Task.isCancelled else { throw CancellationError() }
    // No surface may become visible until every snapshot has finished.
    var choices = [CaptureCoordinator.Candidate]()
    for (index, (s, f, bounds, _, displayBounds)) in plans.enumerated() {
      guard let image = images[index] else { continue }
      let w = surfaces[index]
      let v = Canvas(frame: bounds, image: image, long: long)
      if !long {
        v.targets = windowTargets(display: displayBounds, rects: targets)
      }
      w.contentView = v
      choices.append(CaptureCoordinator.Candidate(surface: w, display: s, source: f))
    }
    return choices
  }

  func frame(_ f: SCContentFilter, _ r: CGRect, scale: CGFloat) async throws -> CGImage {
    let c = SCStreamConfiguration()
    c.sourceRect = r
    c.width = Int(r.width * scale)
    c.height = Int(r.height * scale)
    c.showsCursor = false
    return try await SCScreenshotManager.captureImage(contentFilter: f, configuration: c)
  }
}
