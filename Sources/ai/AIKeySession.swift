import Foundation
import Combine

// Share a single authorized read across probes and captures for a short, fixed interval.
// The handle is scoped to one Keychain account, item version and validated endpoint.
// Do not persist the secret, change the Keychain ACL, or retry a denied read.
@MainActor final class AIKeySession: ObservableObject {
  static let shared = AIKeySession()
  private struct Scope: Equatable {
    let vault: AIKeychain
    let binding: String
    let modified: Date
  }
  private var scope: Scope?
  private var pending: Task<String, Error>?
  private var expires: ContinuousClock.Instant?
  private var timer: Task<Void, Never>?
  private var generation = UUID()
  private let lifetime: Duration
  @Published private var blocked = Set<String>()
  private let read: @Sendable (AIKeychain, AIConfiguration, AIKeyAccess) throws -> String

  init(lifetime: Duration = .seconds(300),
       read: @escaping @Sendable (AIKeychain, AIConfiguration, AIKeyAccess) throws -> String = { try $0.read(for: $1, access: $2) }) {
    self.lifetime = lifetime
    self.read = read
  }

  func invalidate() {
    generation = UUID()
    timer?.cancel()
    timer = nil
    expires = nil
    pending?.cancel()
    pending = nil
    scope = nil
  }

  func reject(_ config: AIConfiguration, vault: AIKeychain) {
    if scope?.vault == vault && scope?.binding == config.binding { invalidate() }
  }

  func needsAccess(_ config: AIConfiguration) -> Bool {
    blocked.contains(config.binding)
  }

  func clearAccessState() {
    invalidate()
    blocked.removeAll()
  }

  // Called only in response to an explicit action in Settings. No network request.
  func authorizeInSettings(_ config: AIConfiguration, vault: AIKeychain) async throws {
    _ = try await resolve(config, vault: vault, access: .settings)
  }

  func credential(for config: AIConfiguration, vault: AIKeychain) async throws -> String {
    try await resolve(config, vault: vault, access: .silent)
  }

  private func resolve(_ config: AIConfiguration, vault: AIKeychain, access: AIKeyAccess) async throws -> String {
    guard config.enabled else { throw AIError.disabled }
    let validated = try config.validated()
    do {
      let key = try await load(validated, vault: vault, access: access)
      if needsAccess(validated) { blocked.remove(validated.binding) }
      return key
    } catch AIError.keychain {
      if !Task.isCancelled { blocked.insert(validated.binding) }
      throw AIError.accessRequired
    }
  }

  private func load(_ c: AIConfiguration, vault: AIKeychain, access: AIKeyAccess) async throws -> String {
    guard c.enabled else { throw AIError.disabled }
    if c.base.hasPrefix("http://") { return "" }
    try Task.checkCancellation()
    // Never reuse a key for a removed or externally updated Keychain item.
    let version: Date?
    let start = generation
    do {
      version = try await Task.detached { try vault.modificationDate(for: c.provider) }.value
    } catch {
      reject(c, vault: vault)
      throw error
    }
    try Task.checkCancellation()
    let id = Scope(vault: vault, binding: c.binding, modified: version ?? .distantPast)
    guard start == generation || scope == id else { throw AIError.disabled }
    if scope != id || (expires.map { $0 <= .now } ?? false) { invalidate() }
    if pending == nil {
      scope = id
      pending = Task.detached { [read] in
        try Task.checkCancellation()
        return try read(vault, c, access)
      }
    }
    guard let task = pending else { throw AIError.keychain }
    let token = generation
    let value: String
    do {
      value = try await task.value
    } catch {
      if generation == token { invalidate() }
      throw error
    }
    guard generation == token else { throw AIError.disabled }
    if version == nil {
      // A store without a modification date cannot safely support reuse.
      invalidate()
    } else if expires == nil {
      let deadline = ContinuousClock.now.advanced(by: lifetime)
      expires = deadline
      timer = Task { [weak self] in
        do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
        if self?.generation == token { self?.invalidate() }
      }
    }
    try Task.checkCancellation()
    return value
  }
}
