import SwiftUI

struct StartGuide: View {
  @State private var allowed = CGPreflightScreenCaptureAccess()
  @State private var conflicts = app.conflicts
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 14) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 66, height: 66)
        VStack(alignment: .leading, spacing: 4) {
          Text("SnipWeave").font(.largeTitle.bold())
          Text(L("从菜单栏的 S 图标开始，截图与识别都在本机完成。")).foregroundStyle(.secondary)
        }
      }
      Divider()
      HStack {
        Label(L("屏幕录制"), systemImage: "display").font(.headline)
        Spacer()
        if allowed {
          Label(L("已授权"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        } else {
          Button(L("系统设置…")) { app.privacy() }
        }
      }
      if !allowed {
        Text(L("在隐私与安全性中开启屏幕录制，按系统提示重新打开应用。无需辅助功能。"))
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      ForEach(0..<2, id: \.self) { i in
        HStack(spacing: 14) {
          Image(systemName: i == 0 ? "viewfinder" : "arrow.up.and.down.square").font(.title2).frame(width: 26)
          VStack(alignment: .leading, spacing: 4) {
            Text(i == 0 ? L("区域截图") : L("滚动长截图")).font(.headline)
            Text(i == 0 ? L("单击选窗口 · 方向键移动 1 像素 · Shift 加速至 10 像素") : L("框选内容，下滚拼接，上滚裁剪，结束后再编辑。"))
              .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
          Spacer()
          Text(Chord.stored[i].label).font(.system(.body, design: .monospaced))
            .padding(7).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
          if conflicts.contains(i) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        }
      }
      if !conflicts.isEmpty {
        Text(L("快捷键未注册，请在偏好设置中更换或退出冲突应用。")).foregroundStyle(.orange)
      }
      Text(L("双击复制 · ⌘S 保存 · Esc 取消")).font(.callout)
      Divider()
      HStack {
        Button(L("偏好设置…")) {
          app.welcome?.orderOut(nil)
          app.showPreferences()
        }
        Spacer()
        Button(L("编辑剪贴板图片…")) { app.editClipboard() }
        Button(L("开始截图")) { app.still() }.disabled(!allowed).keyboardShortcut(.defaultAction)
      }
    }.padding(26).frame(width: 570)
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
        allowed = CGPreflightScreenCaptureAccess()
        conflicts = app.conflicts
      }
  }
}

extension App {
  @objc func guide() {
    let view = NSHostingView(rootView: StartGuide())
    let w = welcome ?? NSWindow(contentRect: .zero, styleMask: [.titled,.closable],
                                backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.title = L("SnipWeave · 使用指南")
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
      .credits: NSAttributedString(string: L("本地截图与标注") + "\nH8848 Studio · MIT\nSmall tools. High standards.")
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
  struct Release: Decodable { let tag_name: String }
  static func latest(_ slug: String) async throws -> String {
    guard valid(slug), let url = URL(string: "https://api.github.com/repos/\(slug)/releases/latest")
      else { throw URLError(.badURL) }
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    var request = URLRequest(url: url, timeoutInterval: 12)
    request.setValue("SnipWeave/" + appVersion, forHTTPHeaderField: "User-Agent")
    let (data, response) = try await session.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    return try JSONDecoder().decode(Release.self, from: data).tag_name
  }
}
extension App {
  @objc func checkUpdates() {
    guard let repo = Bundle.main.object(forInfoDictionaryKey: "SnipWeaveRepository") as? String,
      ReleaseInfo.valid(repo) else { alert(L("此版本尚未配置发布仓库，未联网。")); return }
    guard !checking else { return }
    checking = true
    Task { @MainActor in
      defer { checking = false }
      do {
        let tag = try await ReleaseInfo.latest(repo)
        guard let remote = ReleaseInfo.version(tag), let local = ReleaseInfo.version(appVersion)
        else { throw URLError(.cannotParseResponse) }
        guard local.lexicographicallyPrecedes(remote) else { alert(L("当前版本已是最新。")); return }
        let a = NSAlert()
        a.messageText = L("发现新版本：") + tag
        a.addButton(withTitle: L("查看发布页"))
        a.addButton(withTitle: L("取消"))
        if a.runModal() == .alertFirstButtonReturn,
          let link = URL(string: "https://github.com/\(repo)/releases/latest") { NSWorkspace.shared.open(link) }
      } catch { alert(L("无法读取正式版本，请检查网络或稍后再试。")) }
    }
  }
}
