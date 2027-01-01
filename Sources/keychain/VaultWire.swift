import Foundation

// The service accepts a slot, never a caller-supplied Keychain service or account.
enum VaultOperation: Int {
  case metadata = 1, read, authorize, store, remove
}

struct VaultReply {
  let status: Int32
  var data: Data?
  var modified: Date?
}

#if SNIPWEAVE_VAULT
enum VaultIdentity {
  static let app = "studio.h8848.snipweave"
  static let service = app + ".Keychain"
  static func requirement(_ identifier: String) -> String {
    "identifier \"\(identifier)\" and certificate leaf = H\"9A2E43F9F221E5618ECF3CF1B48BE1C564DBBEDD\""
  }
}

@objc(SnipWeaveVaultProtocol) protocol VaultProtocol {
  func perform(_ operation: Int, alternate: Bool, input: Data?,
               reply: @escaping (Int32, Data?, Date?) -> Void)
}
#endif
