import AppKit
let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
let app = App()
#if SNIPWEAVE_TESTS
if CommandLine.arguments.contains("--test") {
  testCaptureSession()
  testEditorDocument()
  testExportDrain()
  testJoin()
  testExport()
  exit(0)
}
let _ = NSApplication.shared
if CommandLine.arguments.contains("--display-fixture") {
  MainActor.assumeIsolated { runDisplayFixture() }
  exit(0)
}
if CommandLine.arguments.contains("--settings-test") {
  MainActor.assumeIsolated { testSettings() }
  exit(0)
}
if CommandLine.arguments.contains("--local-test") {
  Task { @MainActor in
    do { try await testLocal(); exit(0) }
    catch { print("Local test failed:", error); exit(1) }
  }
  RunLoop.main.run()
  exit(1)
}
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--scroll-stress" {
  testScrollCapacity(CommandLine.arguments[2])
  exit(0)
}
if CommandLine.arguments.contains("--render-test") {
  testRender()
  if let path = ProcessInfo.processInfo.environment["SNIPWEAVE_EDITOR_EXAMPLE"] {
    try MainActor.assumeIsolated { try editorExample(path) }
  }
  exit(0)
}
exit(2)
#else
let ns = NSApplication.shared
ns.setActivationPolicy(.accessory)
ns.delegate = app
ns.run()
#endif
