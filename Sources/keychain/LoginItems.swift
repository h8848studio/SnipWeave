#if !SNIPWEAVE_VAULT || SNIPWEAVE_VAULT_SERVER
import Foundation
import Security
import LocalAuthentication

// Compiled into the stable XPC service for distribution. Standalone developer builds
// and tests use the same implementation directly, with their own item namespace.
struct LoginItems {
  let service: String
  private static let lock = NSLock()

  func perform(_ operation: VaultOperation, alternate: Bool, input: Data?) -> VaultReply {
    Self.lock.lock()
    defer { Self.lock.unlock() }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
      kSecAttrAccount as String: alternate ? "SnipWeave AI (alternate)" : "SnipWeave AI",
      kSecAttrSynchronizable as String: false,
    ]
    var request = query
    switch operation {
    case .remove:
      return VaultReply(status: SecItemDelete(query as CFDictionary))
    case .store:
      guard let input, !input.isEmpty else { return VaultReply(status: errSecParam) }
      request[kSecValueData as String] = input
      var status = SecItemAdd(request as CFDictionary, nil)
      if status == errSecDuplicateItem {
        let changes = [kSecValueData as String: input]
        status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
      }
      return VaultReply(status: status)
    case .metadata:
      request[kSecReturnAttributes as String] = true
    case .read, .authorize:
      request[kSecReturnData as String] = true
    }
    request[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status: OSStatus
    if operation == .authorize {
      status = SecItemCopyMatching(request as CFDictionary, &item)
    } else {
      // The file-based backend also requires the legacy UI flag. Serialize the
      // change with all operations and restore it before replying.
      let context = LAContext()
      context.interactionNotAllowed = true
      request[kSecUseAuthenticationContext as String] = context
      var allowed = DarwinBoolean(false)
      guard SecKeychainGetUserInteractionAllowed(&allowed) == errSecSuccess,
            !allowed.boolValue || SecKeychainSetUserInteractionAllowed(false) == errSecSuccess
      else { return VaultReply(status: errSecInteractionNotAllowed) }
      status = SecItemCopyMatching(request as CFDictionary, &item)
      if allowed.boolValue, SecKeychainSetUserInteractionAllowed(true) != errSecSuccess {
        return VaultReply(status: errSecInteractionNotAllowed)
      }
    }
    guard status == errSecSuccess else { return VaultReply(status: status) }
    if operation == .metadata {
      guard let fields = item as? [String: Any] else { return VaultReply(status: errSecDecode) }
      return VaultReply(status: status, modified: fields[kSecAttrModificationDate as String] as? Date)
    }
    return VaultReply(status: status, data: item as? Data)
  }
}
#endif
