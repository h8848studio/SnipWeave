import AppKit

// Own every Vision task for a single overlay. The worker and timers never
// retain the UI; only one final result can win the preview/fallback race.
@MainActor final class RecognitionSession {
  private weak var owner: ResultOverlay?
  private(set) var job: Task<Void, Never>?
  private var fallback: Task<Void, Never>?
  private var deadline: Task<Void, Never>?
  private(set) var finished = false
  private var hasPreview = false

  init(owner: ResultOverlay) { self.owner = owner }

  deinit {
    job?.cancel()
    fallback?.cancel()
    deadline?.cancel()
  }

  func start(image: CGImage, qr: Bool) {
    guard job == nil, !finished else { return }
    job = Task.detached(priority: .userInitiated) { [weak self] in
      do {
        let result = try await Recognition.results(image, qr: qr) { [weak self] event in
          await self?.progress(event)
        }
        guard !Task.isCancelled else { return }
        await self?.finish(result.text, qr: qr, raw: result.raw)
      } catch {
        guard !Task.isCancelled else { return }
        await self?.finish("", qr: qr, error: (error as NSError).code)
      }
    }
    // Never race a partial crop against the full long-capture result.
    guard !qr else { return }
    if image.height <= 1800 && image.width <= 3000 {
      fallback = Task.detached(priority: .userInitiated) { [weak self] in
        do {
          try await Task.sleep(nanoseconds: 2_000_000_000)
          let lines = try await Recognition.rescan(image)
          guard !Task.isCancelled, !lines.isEmpty else { return }
          let raw = lines.map { $0.text }.joined(separator: "\n")
          let text = Recognition.joinFields(lines).map { Recognition.corrected($0.text) }.joined(separator: "\n")
          await self?.finishFallback(text, raw: raw)
        } catch { return }
      }
    }
    let seconds = UInt64(12 + image.height / 1800 * 5)
    deadline = Task { [weak self] in
      do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) } catch { return }
      self?.finish("", qr: false, error: NSURLErrorTimedOut)
    }
  }

  func progress(_ event: Recognition.Progress) {
    guard !finished, !Task.isCancelled else { return }
    if case let .preview(text) = event {
      guard !text.isEmpty else { return }
      hasPreview = true
      fallback?.cancel()
      deadline?.cancel()
      deadline = Task { [weak self] in
        do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
        self?.finish("", qr: false, error: NSURLErrorTimedOut)
      }
    }
    owner?.presentProgress(event)
  }

  func cancel() {
    finished = true
    job?.cancel()
    fallback?.cancel()
    deadline?.cancel()
  }

  private func finishFallback(_ text: String, raw: String) {
    guard !hasPreview else { return }
    finish(text, qr: false, raw: raw)
  }

  private func finish(_ text: String, qr: Bool, raw: String? = nil, error: Int? = nil) {
    guard !finished else { return }
    cancel()
    owner?.presentFinal(text, qr: qr, raw: raw, error: error, hasPreview: hasPreview)
  }
}
