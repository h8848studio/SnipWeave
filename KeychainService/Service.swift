import Foundation
import Security

@main final class KeychainService: NSObject, NSXPCListenerDelegate, VaultProtocol {
  static func main() {
    let delegate = KeychainService()
    let listener = NSXPCListener.service()
    listener.delegate = delegate
    withExtendedLifetime(delegate) { listener.resume() }
  }

  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
    guard connection.effectiveUserIdentifier == geteuid() else { return false }
    connection.setCodeSigningRequirement(VaultIdentity.requirement(VaultIdentity.app))
    connection.exportedInterface = NSXPCInterface(with: VaultProtocol.self)
    connection.exportedObject = self
    connection.resume()
    return true
  }

  func perform(_ operation: Int, alternate: Bool, input: Data?,
               reply: @escaping (Int32, Data?, Date?) -> Void) {
    guard let action = VaultOperation(rawValue: operation), (action == .store) == (input != nil)
    else { reply(errSecParam, nil, nil); return }
    let items = LoginItems(service: VaultIdentity.app + ".vision-api")
    let result = items.perform(action, alternate: alternate, input: input)
    reply(result.status, result.data, result.modified)
  }
}
