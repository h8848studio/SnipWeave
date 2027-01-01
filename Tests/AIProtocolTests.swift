import AppKit

func testAIProtocol() {
  testAIConfiguration()
  var config = AIConfiguration()
  precondition(!config.enabled)
  let png = try! AIClient.png(nil)
  let tall = CGContext(data: nil, width: 32, height: 9000, bitsPerComponent: 8, bytesPerRow: 0,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.makeImage()!
  expectAIError(.tooLarge) { try AIClient.png(tall) }
  expectAIError(.disabled) { try AIClient.request(config, key: "dummy", operation: .ocr, png: png) }
  config.enabled = true
  expectAIError(.model) { try config.validated() }
  config.model = "vision-test"
  for bad in ["http://example.org/v1", "https://user:key@example.org", "https://a/?key=s",
              "https://a/#fragment", "file:///tmp/x", "https://a/../b", "http://localhost.example.org"] {
    config.base = bad
    expectAIError(.address) { try config.validated() }
  }
  config.base = "http://127.0.0.1:11434/v1/"
  expectAIError(.invalidKey) { try config.authorize("sample") }
  let loopback = try! AIClient.request(config, key: "", operation: .ocr, png: png)
  precondition(loopback.url?.absoluteString == "http://127.0.0.1:11434/v1/chat/completions")
  precondition(loopback.value(forHTTPHeaderField: "Authorization") == nil)
  for provider in AIProvider.allCases {
    config.provider = provider
    config.base = provider.base + provider.route + "/"
    config.target = .japanese
    expectAIError(.missingKey) { try config.authorize("") }
    expectAIError(.invalidKey) { try config.authorize("abc\r\nother: header") }
    let req = try! AIClient.request(config, key: "mock-secret", operation: .translate, png: png)
    let open = provider == .openAI
    let normalized = try! config.validated()
    precondition((try! normalized.validated()) == normalized)
    precondition(req.httpMethod == "POST" && req.url?.absoluteString == provider.base + provider.route)
    precondition(req.value(forHTTPHeaderField: "Authorization") == (open ? "Bearer mock-secret" : nil))
    precondition(req.value(forHTTPHeaderField: "x-api-key") == (open ? nil : "mock-secret"))
    precondition(req.value(forHTTPHeaderField: "anthropic-version") == (open ? nil : "2023-06-01"))
    let body = try! JSONSerialization.jsonObject(with: req.httpBody!) as! AIClient.JSON
    let message = (body["messages"] as! [AIClient.JSON])[0]
    let parts = message["content"] as! [AIClient.JSON]
    precondition((parts[1]["text"] as! String).contains("tag ja"))
    precondition((parts[1]["text"] as! String).contains("Detect the source language"))
    var manual = config
    manual.source = .korean
    let override = try! AIClient.request(manual, key: "mock-secret", operation: .translate, png: png)
    precondition(String(decoding: override.httpBody!, as: UTF8.self).contains("source language tag ko."))
    let restored = try! JSONDecoder().decode(AIConfiguration.self, from: JSONEncoder().encode(manual))
    precondition(restored == config && restored.source == nil)
    precondition(body["model"] as? String == config.model)
    if open {
      let url = (parts[0]["image_url"] as! AIClient.JSON)["url"] as! String
      precondition(url == "data:image/png;base64," + png.base64EncodedString())
    } else {
      let source = parts[0]["source"] as! AIClient.JSON
      precondition(source["data"] as? String == png.base64EncodedString())
    }
    let data = Data((open ? #"{"choices":[{"message":{"content":"  00A\nB"}}]}"#
                          : #"{"content":[{"type":"thinking","text":"skip"},{"type":"text","text":"  00A\nB"}]}"#).utf8)
    let output = try! AIClient.result(data, status: 200, provider: provider)
    precondition(output == "  00A\nB")
  }
  for (status, issue) in [(301, AIError.redirect), (401, .auth), (404, .notFound), (429, .limited),
                          (413, .tooLarge), (504, .timeout), (503, .server), (200, .response)] {
    expectAIError(issue) { try AIClient.result(Data(), status: status, provider: .openAI) }
  }
  expectAIError(.truncated) {
    try AIClient.result(Data(#"{"stop_reason":"max_tokens"}"#.utf8), status: 200, provider: .claude)
  }
  expectAIError(.refused) {
    try AIClient.result(Data(#"{"choices":[{"message":{"refusal":"no"}}]}"#.utf8), status: 200, provider: .openAI)
  }
  print("PASS AI default off, HTTPS, request formats, prompts, parsing, failure handling")
}
