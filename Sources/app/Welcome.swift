import SwiftUI

struct StartGuide: View {
  @State private var allowed = CGPreflightScreenCaptureAccess()
  @State private var conflicts = app.shortcuts.conflicts
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 14) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 66, height: 66)
        VStack(alignment: .leading, spacing: 4) {
          Text("SnipWeave").font(.largeTitle.bold())
          Text(L("welcome.start")).foregroundStyle(.secondary)
        }
      }
      Divider()
      HStack {
        Label(RecordingCopy.label.text, systemImage: "display").font(.headline)
        Spacer()
        if allowed {
          Label(RecordingCopy.allowed.text, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        } else {
          Button(RecordingCopy.settings.text) { app.privacy() }
        }
      }
      if !allowed {
        Text(RecordingCopy.guide.text)
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      ForEach(0..<2, id: \.self) { i in
        HStack(spacing: 14) {
          Image(systemName: i == 0 ? "viewfinder" : "arrow.up.and.down.square").font(.title2).frame(width: 26)
          VStack(alignment: .leading, spacing: 4) {
            Text(i == 0 ? L("capture.area") : L("capture.scrolling")).font(.headline)
            Text(i == 0 ? L("capture.adjust") : L("welcome.scroll"))
              .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
          Spacer()
          Text(Chord.stored[i].label).font(.system(.body, design: .monospaced))
            .padding(7).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
          if conflicts.contains(i) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        }
      }
      if !conflicts.isEmpty {
        Text(L("shortcut.conflict")).foregroundStyle(.orange)
      }
      Text(L("welcome.finish")).font(.callout)
      Divider()
      HStack {
        Button(L("menu.settings")) {
          app.welcome?.orderOut(nil)
          app.showPreferences()
        }
        Spacer()
        Button(L("clipboard.edit")) { app.editClipboard() }
        Button(L("capture.start")) { app.still() }.disabled(!allowed).keyboardShortcut(.defaultAction)
      }
    }.padding(26).frame(width: 570)
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
        allowed = CGPreflightScreenCaptureAccess()
        conflicts = app.shortcuts.conflicts
      }
  }
}

extension App {
  @objc func guide() {
    let view = NSHostingView(rootView: StartGuide())
    let w = welcome ?? NSWindow(contentRect: .zero, styleMask: [.titled,.closable],
                                backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.title = L("welcome.title")
    w.contentView = view
    w.setContentSize(view.fittingSize)
    if welcome == nil { w.center() }
    welcome = w
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
  }
  @objc func about() {
    NSApp.activate(ignoringOtherApps: true)
    NSApp.orderFrontStandardAboutPanel(options: [
      .applicationName: "SnipWeave", .applicationVersion: appVersion,
      .credits: NSAttributedString(string: L("app.description") + "\n" + L("app.credits"))
    ])
  }
}

enum ReleaseInfo {
  static func valid(_ slug: String) -> Bool {
    slug.range(of: #"^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_][A-Za-z0-9._-]{0,99}$"#,
               options: .regularExpression) != nil && !slug.contains(where: { $0.isWhitespace })
  }
  static func version(_ tag: String) -> [Int]? {
    let text = tag.hasPrefix("v") ? tag.dropFirst() : tag[...]
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.count < 10 && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
    return parts.compactMap { Int($0) }
  }
  struct Release: Decodable {
    let tag_name: String
    let name: String?

    // The stable release title is "SnipWeave vX.Y.Z · Build N (Apple silicon)".
    // Never infer a build from unrelated numbers, notes or old attachments.
    var build: Int? {
      let prefix = "SnipWeave " + tag_name + " · Build "
      guard let name, name.hasPrefix(prefix) else { return nil }
      let suffix = name.dropFirst(prefix.count)
      let digits = suffix.prefix { $0.isASCII && $0.isNumber }
      guard !digits.isEmpty, ["", " (Apple silicon)"].contains(String(suffix.dropFirst(digits.count))),
            let value = Int(digits), value > 0 else { return nil }
      return value
    }

    func updateLabel(version localVersion: String, build localBuild: String?) throws -> String? {
      guard let local = ReleaseInfo.version(localVersion), let remote = ReleaseInfo.version(tag_name)
      else { throw URLError(.cannotParseResponse) }
      if local != remote { return local.lexicographicallyPrecedes(remote) ? tag_name : nil }
      guard let remoteBuild = build, let localBuild, let current = Int(localBuild),
            remoteBuild > current else { return nil }
      return tag_name + " · Build " + String(remoteBuild)
    }
  }
  static func latest(_ slug: String) async throws -> Release {
    guard valid(slug), let url = URL(string: "https://api.github.com/repos/\(slug)/releases/latest")
      else { throw URLError(.badURL) }
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    var request = URLRequest(url: url, timeoutInterval: 12)
    request.setValue("SnipWeave/" + appVersion, forHTTPHeaderField: "User-Agent")
    let (data, response) = try await session.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    return try JSONDecoder().decode(Release.self, from: data)
  }
}
extension App {
  @objc func checkUpdates() {
    guard let repo = Bundle.main.object(forInfoDictionaryKey: "SnipWeaveRepository") as? String,
      ReleaseInfo.valid(repo) else { alert(L("update.notConfigured")); return }
    guard !checking else { return }
    checking = true
    Task { @MainActor in
      defer { checking = false }
      do {
        let release = try await ReleaseInfo.latest(repo)
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        guard let tag = try release.updateLabel(version: appVersion, build: build)
        else { alert(L("update.current")); return }
        let a = NSAlert()
        a.messageText = L("update.available") + tag
        a.addButton(withTitle: L("update.view"))
        a.addButton(withTitle: L("tool.cancel"))
        if a.runModal() == .alertFirstButtonReturn,
          let link = URL(string: "https://github.com/\(repo)/releases/latest") { NSWorkspace.shared.open(link) }
      } catch { alert(L("update.unavailable")) }
    }
  }
}
