import ServiceManagement
import SwiftUI

final class PreferencesModel: ObservableObject {
  @Published var active: Int?
  @Published var chords = Chord.stored
  @Published var conflicts = app.conflicts
  @Published var note = ""
  @Published var launch = SMAppService.mainApp.status == .enabled
  @Published var order = Array(
    Canvas.ordered(
      UserDefaults.standard.stringArray(forKey: "orderedTools") ?? [], hidden: [], stitched: false
    ).dropLast(2))
  @Published var hidden = Set(UserDefaults.standard.stringArray(forKey: "hiddenTools") ?? [])
  weak var window: PreferencesWindow?
  func stop() {
    guard active != nil else { return }
    window?.recorder = nil
    active = nil
    app.refresh()
    conflicts = app.conflicts
    note = ""
  }
  func start(_ slot: Int) {
    if active == slot {
      stop()
      return
    }
    active = slot
    note = L("按下新组合键，Esc 取消")
    app.releaseKeys()
    window?.recorder = { [weak self] key in
      guard let self else { return }
      guard let key else {
        self.stop()
        return
      }
      guard key.valid else {
        self.note = L("请使用 ⌘⇧、⌥ 或 ⌃ 搭配字母或数字，也可使用 F1–F12。")
        return
      }
      var list = self.chords
      list[slot] = key
      self.stop()
      self.apply(list)
    }
  }
  func apply(_ list: [Chord]) {
    stop()
    defer { conflicts = app.conflicts }
    if let error = app.applyKeys(list) {
      note = error
    } else {
      chords = list
      note = L("已更新全局快捷键")
    }
  }
  func saveTools() {
    UserDefaults.standard.set(order, forKey: "orderedTools")
    UserDefaults.standard.set(Array(hidden), forKey: "hiddenTools")
  }
  func move(_ t: String, _ n: Int) {
    guard let i = order.firstIndex(of: t), order.indices.contains(i + n) else { return }
    order.swapAt(i, i + n)
    saveTools()
  }
}

struct PreferencesView: View {
  @ObservedObject var model: PreferencesModel
  @State var page = 0
  @AppStorage("snapHistoryLimit") var limit = 0
  @AppStorage("pinOpacity") var opacity = 1.0
  @AppStorage("pinTop") var pinTop = true
  @State var effect = Backdrop.stored
  @AppStorage(UILanguage.key) var language = UILanguage.defaultChoice
  var sections: [(String, String)] { [
    (L("常规"), "gearshape"), (L("快捷键"), "keyboard"), (L("工具栏"), "slider.horizontal.3"), (L("截图背景"), "photo"),
    (L("贴图"), "pin"), (L("导出"), "square.and.arrow.down"),
  ] }
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 5) {
          Image(nsImage: NSImage(named: "SnipWeaveBlue") ?? NSApp.applicationIconImage).resizable()
            .frame(width: 48, height: 48)
          VStack(alignment: .leading, spacing: 2) {
            Text("SnipWeave").font(.headline).lineLimit(1).minimumScaleFactor(0.85)
            Text(appVersion).font(.caption).foregroundStyle(.secondary)
          }
        }.padding(.bottom, 16)
        ForEach(sections.indices, id: \.self) { i in
          Button {
            model.stop()
            page = i
          } label: {
            HStack(spacing: 10) {
              Image(systemName: sections[i].1).frame(width: 20)
              Text(sections[i].0).lineLimit(1).minimumScaleFactor(0.85)
              Spacer()
            }.padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
              .background(
                page == i ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 8)
              )
              .foregroundStyle(page == i ? Color.white : Color.primary)
          }.buttonStyle(.plain)
        }
        Spacer()
        Label(L("仅在本机处理"), systemImage: "lock").font(.caption).foregroundStyle(.secondary).padding(8)
      }.padding(.horizontal, 12).padding(.vertical, 22).frame(width: 174).background(
        .regularMaterial)
      Divider()
      VStack(alignment: .leading, spacing: 16) {
        Text(sections[page].0).font(.title2.bold())
        switch page {
        case 0: general
        case 1: shortcuts
        case 2: tools
        case 3:
          BackdropPicker(value: $effect, image: Self.sample)
            .onChange(of: effect) { _, b in
              UserDefaults.standard.set(try? JSONEncoder().encode(b), forKey: "backdrop")
            }
          HStack {
            Text(L("下次截图生效，识别和取色不添加背景。")).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(L("恢复原图")) { effect = Backdrop() }
          }
        case 5: ExportSettings()
        default:
          GroupBox {
            VStack(alignment: .leading, spacing: 18) {
              Toggle(L("新贴图默认置顶"), isOn: $pinTop)
              HStack {
                Text(L("不透明度"))
                Slider(value: $opacity, in: 0.25...1, step: 0.05)
                Text("\(Int((opacity*100).rounded()))%").monospacedDigit()
              }
            }.padding(12)
          }
          Text(L("拖动图片移动，滚轮或双指缩放。右键可切换置顶、调整透明度、复制原图或保存图片。")).foregroundStyle(.secondary).fixedSize(
            horizontal: false, vertical: true)
          Button(L("恢复默认")) {
            pinTop = true
            opacity = 1
          }
        }
        Spacer(minLength: 0)
      }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }.frame(width: 768, height: 492).background(Color(nsColor: .windowBackgroundColor))
  }
  var general: some View {
    VStack(alignment: .leading, spacing: 18) {
      GroupBox {
        VStack(alignment: .leading, spacing: 16) {
          Picker(UILanguage.english ? "Language" : "语言 / Language", selection: $language) {
            Text("简体中文").tag("zh-Hans")
            Text("English").tag("en")
            Text(UILanguage.english ? "System" : "跟随系统").tag("system")
          }.pickerStyle(.segmented).onChange(of: language) { _, _ in
            model.note = ""
            model.window?.title = L("SnipWeave 偏好设置")
            app.refreshLanguage()
          }
          Toggle(
            L("登录时启动 SnipWeave"),
            isOn: Binding(
              get: { model.launch },
              set: { _ in
                app.login()
                model.launch = SMAppService.mainApp.status == .enabled
              }))
          Divider()
          HStack {
            Text(L("屏幕录制"))
            Spacer()
            Text(CGPreflightScreenCaptureAccess() ? L("已授权") : L("待授权")).foregroundStyle(.secondary)
            Button(L("系统设置…")) { app.privacy() }
          }
        }.padding(10)
      }
      GroupBox {
        VStack(alignment: .leading, spacing: 10) {
          Picker(L("截图历史"), selection: $limit) {
            Text(L("关闭并清空")).tag(0)
            ForEach([5, 10, 20], id: \.self) { n in Text(UILanguage.english ? "Last \(n)" : "最近 \(n) 张").tag(n) }
          }.onChange(of: limit) { _, n in
            app.shelf.limit = n
            app.rebuildShelf()
          }
          Text(L("仅存于本次运行的内存中。退出或关闭历史会清空记录，不会删除已保存的文件。")).foregroundStyle(.secondary).fixedSize(
            horizontal: false, vertical: true)
          Button(L("清空历史")) { app.clearShelf() }
        }.padding(10)
      }
      Text(L("⇧⌘A / ⇧⌘S 为初始快捷键。滚动长图由你手动控制，下滚拼接，上滚裁剪。")).font(.callout).foregroundStyle(.secondary)
    }
  }
  var shortcuts: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(L("点击右侧按钮，再按下新的组合键。")).foregroundStyle(.secondary)
      GroupBox {
        VStack(spacing: 14) {
          ForEach(0..<2, id: \.self) { i in
            HStack {
              Label(
                i == 0 ? L("区域截图") : L("滚动长截图"),
                systemImage: i == 0 ? "viewfinder" : "arrow.up.and.down.square")
              Spacer()
              if model.conflicts.contains(i) {
                Label(L("未注册"), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
              }
              Button {
                model.start(i)
              } label: {
                Text(model.active == i ? L("等待按键…") : model.chords[i].label).frame(width: 136)
              }.controlSize(.large)
            }
            if i == 0 { Divider() }
          }
        }.padding(12)
      }
      if !model.conflicts.isEmpty && model.active == nil {
        HStack {
          Text(L("快捷键未注册，请在偏好设置中更换或退出冲突应用。")).foregroundStyle(.orange)
          Button(L("重新注册")) { app.refresh(); model.conflicts = app.conflicts }
        }
      }
      Text(model.note).foregroundStyle(.secondary)
      Button(L("恢复默认快捷键")) { model.apply(Chord.standard) }
      Divider()
      Text(L("编辑时：V 选择 · O 文字识别 · Q 二维码 · P 取色 · M 放大镜")).font(.callout)
    }
  }
  var tools: some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(L("勾选显示，使用箭头调整顺序。取消和复制始终保留。")).foregroundStyle(.secondary)
      ScrollView {
        LazyVStack(spacing: 3) {
          ForEach(model.order, id: \.self) { name in
            HStack {
              Toggle(
                "",
                isOn: Binding(
                  get: { !model.hidden.contains(name) },
                  set: { on in
                    if on { model.hidden.remove(name) } else { model.hidden.insert(name) }
                    model.saveTools()
                  })
              ).labelsHidden()
              Image(systemName: Canvas.editableTools.first { $0.0 == name }!.1).frame(width: 26)
              Text(L(name))
              Spacer()
              Button {
                model.move(name, -1)
              } label: {
                Image(systemName: "chevron.up")
              }.disabled(model.order.first == name)
              Button {
                model.move(name, 1)
              } label: {
                Image(systemName: "chevron.down")
              }.disabled(model.order.last == name)
            }.padding(.horizontal, 10).frame(height: 32).background(
              .quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
          }
        }
      }
      HStack {
        Button(L("精简布局")) {
          model.hidden = Set(model.order).subtracting([
            "选择", "矩形", "箭头", "画笔", "马赛克", "文字", "撤销", "颜色与粗细", "保存", "长截图", "贴图", "背景",
          ])
          model.saveTools()
        }
        Spacer()
        Button(L("恢复默认")) {
          model.hidden = []
          model.order = Canvas.toolNames
          model.saveTools()
        }
      }
    }
  }
  static let sample: CGImage = {
    let c = CGContext(
      data: nil, width: 840, height: 396, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: Int, _ radius: CGFloat = 10) {
      c.setFillColor(Backdrop.color(color))
      c.addPath(
        CGPath(
          roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: radius,
          cornerHeight: radius, transform: nil))
      c.fillPath()
    }
    rect(0, 0, 840, 396, 0xfdfdff, 0)
    rect(0, 0, 190, 396, 0xe9eff4, 0)
    for (i, color) in [0xff7163, 0xffbf48, 0x35bc81].enumerated() {
      rect(24 + i * 30, 346, 18, 18, color)
    }
    for i in 0..<4 { rect(25, 270 - i * 52, 140, 23, i == 0 ? 0x13867e : 0xc7d3df) }
    rect(232, 300, 278, 38, 0x19344a)
    rect(232, 240, 504, 18, 0xb4c7ce)
    for i in 0..<8 { rect(235 + i * 68, 45, 46, 45 + (i * 43) % 105, i == 5 ? 0x12817d : 0x9ee7dc) }
    return c.makeImage()!
  }()
}
extension App {
  @objc func showPreferences() {
    guard window == nil, panel == nil else { return }
    let w =
      preferences
      ?? PreferencesWindow(
        contentRect: NSRect(x: 0, y: 0, width: 768, height: 492),
        styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    if preferences == nil {
      w.title = L("SnipWeave 偏好设置")
      w.isReleasedWhenClosed = false
      w.center()
      preferences = w
    }
    w.recorder?(nil)
    let model = PreferencesModel()
    model.window = w
    w.contentView = NSHostingView(rootView: PreferencesView(model: model))
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
  }
}
