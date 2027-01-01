import ServiceManagement
import SwiftUI

final class PreferencesModel: ObservableObject {
  @Published var active: Int?
  @Published var chords = Chord.stored
  @Published var conflicts = app.shortcuts.conflicts
  @Published var note = ""
  @Published var launch = SMAppService.mainApp.status == .enabled
  @Published var order = Array(
    Canvas.ordered(
      LegacyTools.read("orderedTools", from: UserDefaults.standard), hidden: [], stitched: false
    ).dropLast(2))
  @Published var hidden = Set(LegacyTools.read("hiddenTools", from: UserDefaults.standard))
  weak var window: PreferencesWindow?
  func stop() {
    guard active != nil else { return }
    window?.recorder = nil
    active = nil
    app.refresh()
    conflicts = app.shortcuts.conflicts
    note = ""
  }
  func start(_ slot: Int) {
    if active == slot {
      stop()
      return
    }
    active = slot
    note = L("shortcut.record")
    app.shortcuts.releaseKeys()
    window?.recorder = { [weak self] key in
      guard let self else { return }
      guard let key else {
        self.stop()
        return
      }
      guard key.valid else {
        self.note = L("shortcut.requirements")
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
    defer { conflicts = app.shortcuts.conflicts }
    if let error = app.applyKeys(list) {
      note = error
    } else {
      chords = list
      note = L("shortcut.updated")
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

// Shared measurements for the SwiftUI settings and AppKit recognition panel.
// NSBox matches GroupBox's native chrome; SwiftUI adds a 5 pt content inset.
enum PanelStyle {
  static let margin: CGFloat = 24
  static let spacing: CGFloat = 16
  static let groupPadding: CGFloat = 10
  static let groupInset = groupPadding + 5
  static let background = NSColor.windowBackgroundColor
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
    (L("settings.general"), "gearshape"), (L("settings.shortcuts"), "keyboard"), (L("settings.toolbar"), "slider.horizontal.3"), (L("settings.background"), "photo"),
    (L("tool.pin"), "pin"), (L("export.title"), "square.and.arrow.down"), (L("ai.title"), "sparkles"),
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
            if page != i { model.window?.cancelKeychainReturn() }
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
        Label(L("settings.localOnly"), systemImage: "lock").font(.caption).foregroundStyle(.secondary).padding(8)
      }.padding(.horizontal, 12).padding(.vertical, 22).frame(width: 174).background(
        .regularMaterial)
      Divider()
      VStack(alignment: .leading, spacing: PanelStyle.spacing) {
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
            Text(L("background.hint")).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(L("background.reset")) { effect = Backdrop() }
          }
        case 5: ExportSettings()
        case 6: AISettings(window: model.window)
        default:
          GroupBox {
            VStack(alignment: .leading, spacing: 18) {
              Toggle(L("pin.alwaysOnTop"), isOn: $pinTop)
              HStack {
                Text(L("pin.opacity"))
                Slider(value: $opacity, in: 0.25...1, step: 0.05)
                Text("\(Int((opacity*100).rounded()))%").monospacedDigit()
              }
            }.padding(12)
          }
          Text(L("pin.help")).foregroundStyle(.secondary).fixedSize(
            horizontal: false, vertical: true)
          Button(L("settings.reset")) {
            pinTop = true
            opacity = 1
          }
        }
        Spacer(minLength: 0)
      }.padding(PanelStyle.margin).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }.frame(width: 768, height: 492).background(Color(nsColor: PanelStyle.background))
  }
  var general: some View {
    VStack(alignment: .leading, spacing: 18) {
      GroupBox {
        VStack(alignment: .leading, spacing: PanelStyle.spacing) {
          Picker(L("language.title"), selection: $language) {
            Text(L("language.chinese")).tag("zh-Hans")
            Text(L("language.english")).tag("en")
            Text(L("language.system")).tag("system")
          }.pickerStyle(.segmented).onChange(of: language) { _, _ in
            model.note = ""
            model.window?.title = L("settings.title")
            app.refreshLanguage()
          }
          Toggle(
            L("settings.login"),
            isOn: Binding(
              get: { model.launch },
              set: { _ in
                app.login()
                model.launch = SMAppService.mainApp.status == .enabled
              }))
          Divider()
          HStack {
            Text(RecordingCopy.label.text)
            Spacer()
            Text(CGPreflightScreenCaptureAccess() ? RecordingCopy.allowed.text : RecordingCopy.denied.text).foregroundStyle(.secondary)
            Button(RecordingCopy.settings.text) { app.privacy() }
          }
        }.padding(PanelStyle.groupPadding)
      }
      GroupBox {
        VStack(alignment: .leading, spacing: 10) {
          Picker(L("history.title"), selection: $limit) {
            Text(L("history.off")).tag(0)
            ForEach([5, 10, 20], id: \.self) { n in Text(LF("history.last", n)).tag(n) }
          }.onChange(of: limit) { _, n in
            app.shelf.limit = n
            app.rebuildShelf()
          }
          Text(L("history.hint")).foregroundStyle(.secondary).fixedSize(
            horizontal: false, vertical: true)
          if limit > 0 { Button(L("history.clear")) { app.clearShelf() } }
        }.padding(PanelStyle.groupPadding)
      }
      Text(L("shortcut.defaults")).font(.callout).foregroundStyle(.secondary)
    }
  }
  var shortcuts: some View {
    VStack(alignment: .leading, spacing: PanelStyle.spacing) {
      Text(L("shortcut.instructions")).foregroundStyle(.secondary)
      GroupBox {
        VStack(spacing: 14) {
          ForEach(0..<2, id: \.self) { i in
            HStack {
              Label(
                i == 0 ? L("capture.area") : L("capture.scrolling"),
                systemImage: i == 0 ? "viewfinder" : "arrow.up.and.down.square")
              Spacer()
              if model.conflicts.contains(i) {
                Label(L("shortcut.unavailable"), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
              }
              Button {
                model.start(i)
              } label: {
                Text(model.active == i ? L("shortcut.wait") : model.chords[i].label).frame(width: 136)
              }.controlSize(.large)
            }
            if i == 0 { Divider() }
          }
        }.padding(12)
      }
      if !model.conflicts.isEmpty && model.active == nil {
        HStack {
          Text(L("shortcut.conflict")).foregroundStyle(.orange)
          Button(L("shortcut.retry")) { app.refresh(); model.conflicts = app.shortcuts.conflicts }
        }
      }
      Text(model.note).foregroundStyle(.secondary)
      Button(L("shortcut.restore")) { model.apply(Chord.standard) }
      Divider()
      Text(L("shortcut.editor")).font(.callout)
    }
  }
  var tools: some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(L("toolbar.help")).foregroundStyle(.secondary)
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
        Button(L("toolbar.compact")) {
          model.hidden = Set(model.order).subtracting([
            "tool.select", "tool.rectangle", "tool.arrow", "tool.pen", "tool.pixelate", "tool.text", "tool.undo", "tool.style", "tool.save", "tool.scroll", "tool.pin", "tool.background",
          ])
          model.saveTools()
        }
        Spacer()
        Button(L("settings.reset")) {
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
    guard capture.isIdle else { return }
    let w =
      preferences
      ?? PreferencesWindow(
        contentRect: NSRect(x: 0, y: 0, width: 768, height: 492),
        styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    if preferences == nil {
      w.title = L("settings.title")
      w.isReleasedWhenClosed = false
      w.center()
      preferences = w
    }
    if !w.isVisible && !w.isMiniaturized && !w.awaitingKeychain {
      w.recorder?(nil)
      let model = PreferencesModel()
      model.window = w
      w.contentView = NSHostingView(rootView: PreferencesView(model: model))
    }
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
  }
}
