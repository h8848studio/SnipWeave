import Foundation
enum UILanguage { static let english = true }
func L(_ key: String) -> String { key }
final class Counter: @unchecked Sendable {
  let lock = NSLock()
  private var value = 0
  func bump() { lock.withLock { value += 1 } }
  var count: Int { lock.withLock { value } }
}
@main struct Client {
  @MainActor static func main() async {
    let mode = CommandLine.arguments[1]
    do {
      guard VaultIdentity.app.hasPrefix("studio.h8848.snipweave.UpgradeQA-") else { exit(5) }
      let store = AIKeychain(service: VaultIdentity.app + ".vision-api",original:.openAI)
      let a = AIConfiguration(enabled:true,base:"https://fixture.invalid/v1",model:"test")
      let b = AIConfiguration(enabled:true,provider:.claude,base:"https://other.invalid/v1",model:"test")
      if mode == "deny" {
        do { _ = try store.containsKey(for: .openAI); exit(6) }
        catch AIError.keyService { print("PASS untrusted peer denied");return }
      }
      if mode == "write" {
        guard try !store.containsKey(for: .openAI), try !store.containsKey(for:.claude) else { exit(7) }
        try store.write("fixture-A",for:a)
        try store.write("fixture-B",for:b)
      }
      guard try store.read(for:a) == "fixture-A", try store.read(for:b) == "fixture-B",
            try store.modificationDate(for:.openAI) != nil else { exit(8) }
      var wrong = a; wrong.base = b.base
      do { _ = try store.read(for:wrong); exit(9) } catch AIError.missingKey {}
      print("PASS", mode, "PID",getpid(),"both slots, silent read, binding");fflush(stdout)
      if mode == "expire" {
        // Keep the fixture runnable. Otherwise macOS can delay a pre-expiry
        // sample until after the actual expiry on an idle or sleeping Mac.
        let activity = ProcessInfo.processInfo.beginActivity(
          options: [.userInitiated, .idleSystemSleepDisabled], reason: "Measure key cache expiry")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let start = ContinuousClock.now
        let count = Counter()
        let session = AIKeySession { vault,c,access in
          precondition(access == .silent);count.bump()
          return try vault.read(for:c,access:access)
        }
        func check(_ n: Int) async throws {
          let valid = try await session.credential(for:a,vault:store) == "fixture-A"
          print(Date(), "elapsed", start.duration(to:.now), "silent reads", count.count, "expected", n)
          fflush(stdout)
          guard valid && count.count == n else { exit(10) }
        }
        try await check(1)
        try await Task.sleep(until:start.advanced(by:.seconds(270)), tolerance:.milliseconds(100), clock:.continuous)
        try await check(1)
        try await Task.sleep(until:start.advanced(by:.seconds(305)), tolerance:.milliseconds(100), clock:.continuous)
        try await check(2)
        print("PASS real cache expiry")
      }
      if mode == "clean" {
        try store.remove()
        guard try !store.containsKey(for:.openAI),try !store.containsKey(for:.claude) else { exit(11) }
        print("PASS fixture cleanup")
      }
    } catch { print("FAIL", mode, error);exit(1) }
  }
}
