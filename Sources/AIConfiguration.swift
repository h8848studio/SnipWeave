import Foundation
import Security

enum AIProvider: String, Codable, CaseIterable {
  case openAI, claude
  var base: String {
    self == .openAI ? "https://api.openai.com/v1" : "https://api.anthropic.com/v1"
  }
  var route: String { self == .openAI ? "/chat/completions" : "/messages" }
}

enum TranslationTarget: String, Codable, CaseIterable {
  case simplified = "zh-Hans", traditional = "zh-Hant", english = "en", japanese = "ja"
  case korean = "ko", french = "fr", german = "de", spanish = "es"
  var title: String { L("ai.language." + rawValue) }
}

enum AIError: String, Error {
  case disabled, address, model, missingKey, keychain, keyService, accessRequired, invalidKey, tooLarge, encoding
  case auth, notFound, limited, offline, timeout, server, redirect, response, truncated, refused
  var message: String { L("ai.error." + rawValue) }
  static func describe(_ error: Error) -> String {
    if let known = error as? AIError { return known.message }
    return (error as? URLError)?.code == .timedOut ? AIError.timeout.message : AIError.offline.message
  }
}

struct AIConfiguration: Codable, Equatable {
  static let storage = "ai.configuration.v1"
  var enabled = false
  var provider: AIProvider = .openAI
  var base = AIProvider.openAI.base
  var model = ""
  // Keep the legacy profile field for older builds. Translation always sets it on a request copy.
  var target: TranslationTarget = UILanguage.english ? .english : .simplified

  // Older profiles omit this value. A key alone never opts a user into sending images.
  var preferAI: Bool?
  var aiFirst: Bool {
    get { preferAI == true }
    set { preferAI = newValue ? true : nil }
  }
  // Request-only override; automatic detection and manual changes stay in the current panel.
  var source: TranslationTarget?
  private enum CodingKeys: String, CodingKey { case enabled, provider, base, model, target, preferAI }

  static func load(_ defaults: UserDefaults = .standard) -> Self {
    AIProfiles.load(defaults).active
  }

  func persist(_ defaults: UserDefaults = .standard) throws {
    var profiles = AIProfiles.load(defaults)
    profiles.activate(self)
    defaults.set(try JSONEncoder().encode(profiles), forKey: Self.storage)
  }

  func validated() throws -> Self {
    var result = self
    result.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !result.model.isEmpty, result.model.count <= 200,
          !result.model.contains(where: { $0.isWhitespace || $0.isNewline }) else { throw AIError.model }
    result.base = try normalizedBase()
    return result
  }

  fileprivate func normalizedBase() throws -> String {
    var value = base.trimmingCharacters(in: .whitespacesAndNewlines)
    while value.last == "/" { value.removeLast() }
    guard value.count <= 512, value.utf8.allSatisfy({ $0 > 32 && $0 < 127 }),
          !value.contains("\\"), !value.contains("%"),
          var parts = URLComponents(string: value), let host = parts.host, !host.isEmpty,
          parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
          parts.port.map({ (1...65535).contains($0) }) ?? true,
          !parts.path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }),
          parts.scheme == "https" || (parts.scheme == "http" && ["127.0.0.1", "localhost", "[::1]"].contains(host))
    else { throw AIError.address }
    if parts.path.hasSuffix(provider.route) {
      parts.path.removeLast(provider.route.count)
      guard !parts.path.hasSuffix(provider.route), !parts.path.hasSuffix("/") else { throw AIError.address }
    }
    if parts.path.isEmpty { parts.path = "/v1" }
    guard let url = parts.url, url.host != nil else { throw AIError.address }
    return url.absoluteString
  }

  var endpoint: String { base + provider.route }
  var binding: String { provider.rawValue + ":" + endpoint }
  var serviceName: String { URL(string: base)?.host ?? base }

  enum FormStatus { case off, missingKey, saved, edited }

  func formStatus(saved: Self, hasSavedKey: Bool?, input: String) -> FormStatus {
    guard enabled else { return .off }
    guard input.isEmpty else { return .edited }
    if let base = try? normalizedBase() {
      if !base.hasPrefix("http://") && (hasSavedKey == false || provider != saved.provider || base != saved.base) {
        return .missingKey
      }
    }
    return (try? validated()) == saved ? .saved : .edited
  }

  func canClear(saved: Self, hasSavedKey: Bool?, input: String) -> Bool {
    hasSavedKey != false || !input.isEmpty || self != Self() || saved != Self()
  }

  func authorize(_ input: String) throws -> String {
    let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if base.hasPrefix("http://") {
      guard key.isEmpty else { throw AIError.invalidKey }
      return ""
    }
    guard !key.isEmpty else { throw AIError.missingKey }
    guard key.utf8.allSatisfy({ (33...126).contains($0) }) else { throw AIError.invalidKey }
    return key
  }
}

// Only the active profile is visible to OCR and translation. Store both profiles
// together so a reader never sees a new selection with the previous endpoint.
struct AIProfiles: Codable {
  private(set) var active: AIConfiguration
  private(set) var other: AIConfiguration?
  let original: AIProvider

  init(_ initial: AIConfiguration = AIConfiguration()) {
    active = initial
    original = initial.provider
  }

  static func load(_ defaults: UserDefaults = .standard) -> Self {
    guard let data = defaults.data(forKey: AIConfiguration.storage) else { return Self() }
    let decoder = JSONDecoder()
    if let profiles = try? decoder.decode(Self.self, from: data) { return profiles }
    // Build 38: one profile and one Keychain item. No writes or key migration on launch.
    return Self((try? decoder.decode(AIConfiguration.self, from: data)) ?? AIConfiguration())
  }

  func saved(for provider: AIProvider) -> AIConfiguration {
    if active.provider == provider { return active }
    if let other, other.provider == provider { return other }
    return AIConfiguration(provider: provider, base: provider.base)
  }

  mutating func activate(_ config: AIConfiguration) {
    if config.provider != active.provider {
      other = active
      other?.enabled = false
    }
    active = config
  }
}

// Only newly typed credentials live in this form. Saved credentials never enter the draft.
struct AIKeyDraft {
  private(set) var value = ""
  private var approvedBinding: String?

  mutating func edit(_ input: String, for config: AIConfiguration) {
    if input.isEmpty {
      approvedBinding = nil
    } else if value.isEmpty {
      // The user may enter the key before choosing a model or completing the URL.
      var destination = config
      approvedBinding = nil
      if let base = try? config.normalizedBase() {
        destination.base = base
        approvedBinding = destination.binding
      }
    }
    value = input
  }

  func needsConfirmation(for destination: AIConfiguration) -> Bool {
    !value.isEmpty && approvedBinding != destination.binding
  }

  mutating func approve(_ destination: AIConfiguration, current: AIConfiguration) -> Bool {
    guard !value.isEmpty, let validated = try? current.validated(), validated == destination else { return false }
    approvedBinding = validated.binding
    return true
  }
}

// Switching tabs must never save, activate, or forward another provider's credentials.
struct AISettingsForm {
  var profiles: AIProfiles
  var draft: AIConfiguration
  var typedKey = AIKeyDraft()
  private var otherDraft: AIConfiguration?
  private var otherKey = AIKeyDraft()
  var keyPresence: [AIProvider: Bool] = [:]

  init(_ profiles: AIProfiles = .load()) {
    self.profiles = profiles
    draft = profiles.active
  }

  var saved: AIConfiguration { profiles.saved(for: draft.provider) }
  var hasSavedKey: Bool? { keyPresence[draft.provider] }
  private var savedKeyMatches: Bool {
    guard hasSavedKey == true, let base = try? draft.normalizedBase() else { return false }
    return base.hasPrefix("https://") && base == saved.base
  }
  // Presentation only: never populate the editable value with a key or dummy bytes.
  var keyMask: String { typedKey.value.isEmpty && savedKeyMatches ? "••••••••" : "" }
  var status: AIConfiguration.FormStatus {
    draft.formStatus(saved: saved, hasSavedKey: hasSavedKey, input: typedKey.value)
  }
  var canSubmit: Bool {
    guard draft.enabled, !draft.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          !draft.base.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    if !typedKey.value.isEmpty { return !typedKey.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    return savedKeyMatches || (try? draft.normalizedBase())?.hasPrefix("http://") == true
  }
  var canClear: Bool {
    if profiles.other != nil || keyPresence.values.contains(true) || !otherKey.value.isEmpty { return true }
    if let otherDraft, otherDraft != profiles.saved(for: otherDraft.provider) { return true }
    return draft.canClear(saved: saved, hasSavedKey: hasSavedKey, input: typedKey.value)
  }

  var replacesSavedService: Bool {
    guard !saved.model.isEmpty, let base = try? draft.normalizedBase() else { return false }
    return base != saved.base
  }

  // A field edit can arrive after the user has switched tabs.
  // Route the edit to the tab that created the control, not the visible tab.
  func configuration(for provider: AIProvider) -> AIConfiguration {
    if draft.provider == provider { return draft }
    if let otherDraft, otherDraft.provider == provider { return otherDraft }
    return profiles.saved(for: provider)
  }

  mutating func edit<T>(_ field: WritableKeyPath<AIConfiguration, T>, value: T, for provider: AIProvider) {
    if provider == draft.provider {
      draft[keyPath: field] = value
    } else if otherDraft?.provider == provider {
      otherDraft?[keyPath: field] = value
    }
  }

  mutating func select(_ provider: AIProvider) {
    guard provider != draft.provider else { return }
    var next = configuration(for: provider)
    next.enabled = draft.enabled
    otherDraft = draft
    draft = next
    swap(&typedKey, &otherKey)
  }

  mutating func discardKeys() {
    typedKey = AIKeyDraft()
    otherKey = AIKeyDraft()
  }

  mutating func didSave(_ config: AIConfiguration) {
    profiles.activate(config)
    draft = config
    typedKey = AIKeyDraft()
    if !config.base.hasPrefix("http://") { keyPresence[config.provider] = true }
  }
}

// An explicit Settings action is the only place a password prompt is appropriate.
enum AIKeyAccess: Sendable { case silent, settings }

// Separate Keychain accounts. The original provider retains the pre-upgrade account.
struct AIKeychain: Equatable {
  private struct Entry: Codable {
    let binding: String
    let key: String
  }
  private let service: String
  private let original: AIProvider
  init(service: String = (Bundle.main.bundleIdentifier ?? "studio.h8848.snipweave") + ".vision-api",
       original: AIProvider = AIProfiles.load().original) {
    self.service = service
    self.original = original
  }
  // Called from detached tasks. A missing or untrusted peer must fail closed:
  // never retry through the main executable or turn a transport error into a prompt.
  private func perform(_ operation: VaultOperation, for provider: AIProvider,
                       input: Data? = nil) throws -> VaultReply {
    let alternate = provider != original
    #if SNIPWEAVE_VAULT
    guard service == VaultIdentity.app + ".vision-api" else { throw AIError.keyService }
    let connection = NSXPCConnection(serviceName: VaultIdentity.service)
    connection.setCodeSigningRequirement(VaultIdentity.requirement(VaultIdentity.service))
    connection.remoteObjectInterface = NSXPCInterface(with: VaultProtocol.self)
    connection.resume()
    defer { connection.invalidate() }
    guard let proxy = connection.synchronousRemoteObjectProxyWithErrorHandler({ _ in }) as? VaultProtocol
    else { throw AIError.keyService }
    func call(_ action: VaultOperation, _ payload: Data?) throws -> VaultReply {
      var result: VaultReply?
      proxy.perform(action.rawValue, alternate: alternate, input: payload) { status, data, modified in
        result = VaultReply(status: status, data: data, modified: modified)
      }
      guard let result else { throw AIError.keyService }
      return result
    }
    // Require a verified reply on this connection before sending key material.
    if input != nil { _ = try call(.metadata, nil) }
    return try call(operation, input)
    #else
    return LoginItems(service: service).perform(operation, alternate: alternate, input: input)
    #endif
  }

  // Opening settings may check metadata, never read the secret.
  func containsKey(for provider: AIProvider) throws -> Bool {
    let reply = try perform(.metadata, for: provider)
    if reply.status == errSecItemNotFound { return false }
    guard reply.status == errSecSuccess else { throw AIError.keychain }
    return true
  }

  func modificationDate(for provider: AIProvider) throws -> Date? {
    let reply = try perform(.metadata, for: provider)
    if reply.status == errSecItemNotFound { throw AIError.missingKey }
    guard reply.status == errSecSuccess else { throw AIError.keychain }
    return reply.modified
  }

  // Changing a model, language or active profile does not require decrypting a saved key.
  func save(_ config: AIConfiguration, input: String, defaults: UserDefaults = .standard) throws {
    let c = try config.validated()
    if !input.isEmpty {
      try write(input, for: c)
    } else if !c.base.hasPrefix("http://") {
      let saved = AIProfiles.load(defaults).saved(for: c.provider)
      guard saved.binding == c.binding, try containsKey(for: c.provider) else { throw AIError.missingKey }
    }
    try c.persist(defaults)
  }

  func clearConfiguration(_ defaults: UserDefaults = .standard) throws {
    // Preserve the settings if Keychain refuses to remove the credential.
    try remove()
    defaults.removeObject(forKey: AIConfiguration.storage)
  }
  func read(for config: AIConfiguration, access: AIKeyAccess = .silent) throws -> String {
    if config.base.hasPrefix("http://") { return "" }
    let reply = try perform(access == .settings ? .authorize : .read, for: config.provider)
    if reply.status == errSecItemNotFound { throw AIError.missingKey }
    guard reply.status == errSecSuccess else { throw AIError.keychain }
    guard let data = reply.data, let entry = try? JSONDecoder().decode(Entry.self, from: data)
    else { throw AIError.invalidKey }
    guard entry.binding == config.binding else { throw AIError.missingKey }
    return try config.authorize(entry.key)
  }
  func write(_ input: String, for config: AIConfiguration) throws {
    let key = try config.authorize(input)
    guard !key.isEmpty else { return }
    let data = try JSONEncoder().encode(Entry(binding: config.binding, key: key))
    let reply = try perform(.store, for: config.provider, input: data)
    guard reply.status == errSecSuccess else { throw AIError.keychain }
  }
  func remove() throws {
    for provider in AIProvider.allCases {
      let status = try perform(.remove, for: provider).status
      guard status == errSecSuccess || status == errSecItemNotFound else { throw AIError.keychain }
    }
  }
}
