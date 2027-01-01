import AppKit

extension AIOverlayFixture {
  func keychain() async throws {
    var cfg = configuration
    cfg.enabled = false
    try cfg.persist()
    try await testAIKeySession(page)
    let vault = AIKeychain(service: "studio.h8848.snipweave.Tests." + UUID().uuidString)
    defer { try? vault.remove() }
    precondition(try! !vault.containsKey(for: cfg.provider))
    try vault.write("dummy-A", for: cfg)
    precondition(try! vault.containsKey(for: cfg.provider))
    let key = try vault.read(for: cfg)
    precondition(key == "dummy-A")
    try vault.write("dummy-B", for: cfg)
    let newKey = try vault.read(for: cfg)
    precondition(newKey == "dummy-B")
    cfg.base = "https://other.invalid/v1"
    expectAIError(.missingKey) { try vault.read(for: cfg) }
    precondition(!String(decoding: defaults.data(forKey: AIConfiguration.storage)!, as: UTF8.self).contains("dummy-"))
    let isolatedName = "studio.h8848.snipweave.Tests." + UUID().uuidString
    let isolated = UserDefaults(suiteName: isolatedName)!
    defer { isolated.removePersistentDomain(forName: isolatedName) }
    isolated.set("keep", forKey: "otherSetting")
    cfg.enabled = true
    cfg.target = .japanese
    try vault.remove()
    for original in AIProvider.allCases {
      let alt: AIProvider = original == .openAI ? .claude : .openAI
      let a = AIConfiguration(enabled: true, provider: original, base: original.base, model: "A", target: .japanese)
      let b = AIConfiguration(enabled: true, provider: alt, base: alt.base, model: "B", target: .german)
      let service = isolatedName + "." + original.rawValue
      let legacy = AIKeychain(service: service, original: original)
      defer { try? legacy.remove() }
      let oldBytes = try JSONEncoder().encode(a)
      isolated.set(oldBytes, forKey: AIConfiguration.storage)
      try legacy.write("fixture-A", for: a)
      precondition(AIConfiguration.load(isolated) == a && AIProfiles.load(isolated).original == original)
      precondition(isolated.data(forKey: AIConfiguration.storage) == oldBytes)
      expectAIError(.missingKey) { try legacy.read(for: b) }
      try legacy.write("fixture-B", for: b)
      try b.persist(isolated)
      let reloaded = AIProfiles.load(isolated)
      let restarted = AIKeychain(service: service, original: reloaded.original)
      precondition(AIConfiguration.load(isolated) == b && reloaded.saved(for: original).target == a.target)
      precondition(try! restarted.read(for: a) == "fixture-A")
      precondition(try! restarted.read(for: b) == "fixture-B")
      var off = b
      off.enabled = false
      try off.persist(isolated)
      precondition(!AIConfiguration.load(isolated).enabled)
      try a.persist(isolated)
      precondition(AIConfiguration.load(isolated) == a && AIProfiles.load(isolated).saved(for: alt).model == "B")
      precondition(!String(decoding: isolated.data(forKey: AIConfiguration.storage)!, as: UTF8.self).contains("fixture-"))
      try restarted.clearConfiguration(isolated)
      for provider in AIProvider.allCases { precondition(try! !restarted.containsKey(for: provider)) }
      precondition(isolated.object(forKey: AIConfiguration.storage) == nil)
    }
    print("PASS Build 38 migration in both directions, isolated credentials, restart, disable, activate, clear both")
    try cfg.persist(isolated)
    try vault.clearConfiguration(isolated)
    precondition(try! !vault.containsKey(for: cfg.provider))
    precondition(isolated.object(forKey: AIConfiguration.storage) == nil)
    precondition(AIConfiguration.load(isolated) == AIConfiguration())
    precondition(isolated.string(forKey: "otherSetting") == "keep")
    print("PASS AI reset: local key removed, defaults restored, other settings preserved")
    print("PASS isolated Keychain add, update, endpoint binding, delete, no key in defaults")
  }
}

private final class ReadCount: @unchecked Sendable {
  private let lock = NSLock()
  private var reads = 0
  func increment() { lock.withLock { reads += 1 } }
  var value: Int { lock.withLock { reads } }
}

@MainActor private func testAIKeySession(_ image: CGImage) async throws {
  let name = "studio.h8848.snipweave.Tests." + UUID().uuidString
  let vault = AIKeychain(service: name, original: .openAI)
  let db = UserDefaults(suiteName: name)!
  let count = ReadCount()
  let cache = AIKeySession { store, config, access in
    count.increment()
    precondition(access == .silent)
    return try store.read(for: config, access: access)
  }
  defer {
    cache.invalidate()
    AIKeySession.shared.invalidate()
    try? vault.remove()
    db.removePersistentDomain(forName: name)
  }
  let base = AIConfiguration(enabled: true, base: "https://stub.invalid/v1", model: "model")
  try vault.save(base, input: "not-a-key", defaults: db)
  var edited = base
  edited.target = .french
  edited.model = "changed"
  try vault.save(edited, input: "", defaults: db)
  precondition(AIConfiguration.load(db) == edited)
  let changed = edited
  async let a = cache.credential(for: base, vault: vault)
  async let b = cache.credential(for: changed, vault: vault)
  let pair = try await (a, b)
  precondition(pair.0 == "not-a-key" && pair.1 == pair.0 && count.value == 1)
  _ = try await cache.credential(for: changed, vault: vault)
  precondition(count.value == 1)
  print("PASS concurrent and sequential requests share one authorized read for the same endpoint")
  var moved = base
  moved.base = "https://elsewhere.invalid/v1"
  expectAIError(.missingKey) { try vault.save(moved, input: "", defaults: db) }
  do {
    _ = try await cache.credential(for: moved, vault: vault)
    preconditionFailure("Cross-endpoint key reuse")
  } catch { precondition(error as? AIError == .missingKey) }
  let alternate = AIConfiguration(enabled: true, provider: .claude, base: base.base, model: "model")
  try vault.save(alternate, input: "other-key", defaults: db)
  let alternateValue = try await cache.credential(for: alternate, vault: vault)
  precondition(alternateValue == "other-key")
  cache.reject(alternate, vault: vault)
  let before = count.value
  _ = try await cache.credential(for: alternate, vault: vault)
  precondition(count.value == before + 1)
  cache.invalidate()
  try vault.save(alternate, input: "replacement", defaults: db)
  let replaced = try await cache.credential(for: alternate, vault: vault)
  precondition(replaced == "replacement")
  let fast = AIKeySession(lifetime: .milliseconds(25)) { store, config, access in
    count.increment()
    precondition(access == .silent)
    return try store.read(for: config, access: access)
  }
  let start = count.value
  _ = try await fast.credential(for: base, vault: vault)
  try await Task.sleep(for: .milliseconds(80))
  _ = try await fast.credential(for: base, vault: vault)
  precondition(count.value == start + 2)
  fast.invalidate()
  let denial = AIKeySession { store, config, access in
    count.increment()
    guard access == .settings else { throw AIError.keychain }
    return try store.read(for: config, access: .silent)
  }
  let prior = count.value
  do {
    _ = try await denial.credential(for: base, vault: vault)
    preconditionFailure("Expected denied key")
  } catch { precondition(error as? AIError == .accessRequired && count.value == prior + 1) }
  precondition(denial.needsAccess(base) && !denial.needsAccess(alternate))
  try await denial.authorizeInSettings(base, vault: vault)
  precondition(!denial.needsAccess(base) && count.value == prior + 2)
  let cached = try await denial.credential(for: base, vault: vault)
  precondition(cached == "not-a-key" && count.value == prior + 2)
  denial.invalidate()
  do {
    _ = try await denial.credential(for: base, vault: vault)
    preconditionFailure("Capture must stay silent after invalidation")
  } catch { precondition(error as? AIError == .accessRequired && count.value == prior + 3) }
  denial.clearAccessState()
  precondition(!denial.needsAccess(base))
  print("PASS Settings-only authorization, scoped recovery, reuse and silent capture after invalidation")
  print("PASS binding, provider isolation, replacement, auth rejection, expiry and no retry after denial")
  for op in [AIOperation.probe, .ocr, .translate] {
    let options = URLSessionConfiguration.ephemeral
    options.protocolClasses = [AIFixture.self]
    let client = AIClient(vault: vault, session: URLSession(configuration: options))
    let answer = try await client.run(base, operation: op, image: op == .probe ? nil : image)
    precondition(answer == "transcribed")
  }
  try vault.clearConfiguration(db)
  do {
    _ = try await AIKeySession.shared.credential(for: base, vault: vault)
    preconditionFailure("Deleted item reused")
  } catch { precondition(error as? AIError == .missingKey) }
  print("PASS isolated Keychain with mock API: connection probe, OCR, translation, removal")
}
