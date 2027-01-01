import Foundation
enum UILanguage { static let english = true }
func L(_ key: String) -> String { key }
@main struct WireQA {
  static func main() async throws {
    let port = Int(CommandLine.arguments[1])!
    let vault = AIKeychain(service: "studio.h8848.snipweave.Gate." + UUID().uuidString,original:.openAI)
    let cases:[(String,AIError?)]=[("ok",nil),("disabled",.disabled),("redirect",.redirect),("bad",.response),("large",.response),("auth",.auth),("limited",.limited),("server",.server),("timeout",.timeout),("cut",.truncated),("refusal",.refused)]
    for api in AIProvider.allCases {
      for (name,expected) in cases {
        let config=AIConfiguration(enabled:name != "disabled",provider:api,base:"http://127.0.0.1:\(port)/\(name)",model:"local-test")
        do {
          let result=try await AIClient(vault:vault).run(config,operation:.probe,image:nil)
          guard expected==nil && result=="blue" else {print("FAIL",api,name,"unexpected success");exit(1)}
        } catch let failure as AIError {
          guard expected==failure else {print("FAIL",api,name,failure);exit(1)}
        }
        print("PASS",api,name)
      }
    }
  }
}
