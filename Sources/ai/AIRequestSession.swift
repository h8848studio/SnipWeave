import AppKit

// One cache and at most one request per rendered selection. Never share
// screenshots, request configuration or responses between panels.
@MainActor final class AIRequestSession {
  typealias Run = @MainActor (AIConfiguration, AIOperation, CGImage) async throws -> String
  private let config: AIConfiguration
  private let image: CGImage
  private let run: Run
  enum ResultKey: Hashable {
    case ocr, translation(TranslationTarget?, TranslationTarget)
  }
  private var results: [ResultKey: String] = [:]
  private(set) var job: Task<Void, Never>?

  init(config: AIConfiguration, image: CGImage, run: @escaping Run) {
    self.config = config
    self.image = image
    self.run = run
  }

  subscript(key: ResultKey) -> String? { results[key] }

  func cancel() {
    job?.cancel()
    job = nil
  }

  deinit { job?.cancel() }

  func start(_ mode: AIOperation, key: ResultKey, source: TranslationTarget?,
             completion: @escaping (Result<String, Error>) -> Void) {
    guard job == nil else { return }
    guard config.enabled, AIConfiguration.load() == config else {
      completion(.failure(AIError.disabled))
      return
    }
    var request = config
    if case let .translation(_, to) = key { request.target = to; request.source = source }
    job = Task { [weak self, run, request, image] in
      do {
        try Task.checkCancellation()
        let text = try await run(request, mode, image)
        guard let self, !Task.isCancelled else { return }
        results[key] = text
        job = nil
        completion(.success(text))
      } catch {
        guard let self, !Task.isCancelled else { return }
        job = nil
        completion(.failure(error))
      }
    }
  }
}
