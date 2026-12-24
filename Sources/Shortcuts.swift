import AppKit
import Carbon

struct Chord: Codable, Equatable {
  let key: Int
  let mods: Int
  static let standard = [
    Chord(key: kVK_ANSI_A, mods: cmdKey | shiftKey),
    Chord(key: kVK_ANSI_S, mods: cmdKey | shiftKey),
  ]
  static let caps: [Int: String] = [
    0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B",
    12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
    18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 25: "9", 26: "7", 28: "8", 29: "0",
    31: "O", 32: "U", 34: "I", 35: "P", 37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
    122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
    109: "F10", 103: "F11", 111: "F12",
  ]
  var valid: Bool {
    guard let name = Self.caps[key], mods & ~(controlKey | optionKey | shiftKey | cmdKey) == 0
    else { return false }
    return name.count > 1 || (mods & (cmdKey | controlKey | optionKey) != 0 && mods != cmdKey)
  }
  var label: String {
    [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].map {
      mods & $0.0 != 0 ? $0.1 : ""
    }.joined() + (Self.caps[key] ?? "?")
  }
  static var stored: [Chord] {
    guard let data = UserDefaults.standard.data(forKey: "captureKeys"),
      let list = try? JSONDecoder().decode([Chord].self, from: data), list.count == 2,
      list[0] != list[1], list.allSatisfy({ $0.valid })
    else { return standard }
    return list
  }
  static func parse(_ e: NSEvent) -> Chord {
    var f = 0
    if e.modifierFlags.contains(.command) { f |= cmdKey }
    if e.modifierFlags.contains(.control) { f |= controlKey }
    if e.modifierFlags.contains(.option) { f |= optionKey }
    if e.modifierFlags.contains(.shift) { f |= shiftKey }
    return Chord(key: Int(e.keyCode), mods: f)
  }
}
extension App {
  func releaseKeys() {
    keys.forEach { UnregisterEventHotKey($0) }
    keys = []
  }
  func register(_ chord: Chord, _ slot: Int) -> Bool {
    var ref: EventHotKeyRef?
    guard chord.valid,
      RegisterEventHotKey(
        UInt32(chord.key), UInt32(chord.mods),
        EventHotKeyID(signature: 0x534E_4150, id: UInt32(slot + 1)), GetApplicationEventTarget(),
        UInt32(kEventHotKeyExclusive), &ref) == noErr, let r = ref
    else { return false }
    keys.append(r)
    return true
  }
  func applyKeys(_ list: [Chord]) -> String? {
    guard list.count == 2, list[0] != list[1] else { return L("普通截图和长截图不能使用相同的组合。") }
    guard list.allSatisfy({ $0.valid }) else { return L("请选择带修饰键的字母、数字，或 F1–F12。") }
    releaseKeys()
    for (i, c) in list.enumerated() {
      if !register(c, i) {
        refresh()
        return c.label + L(" 注册失败，可能已被占用。已保留原设置。")
      }
    }
    UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: "captureKeys")
    refresh()
    return nil
  }
}
final class PreferencesWindow: NSWindow {
  var recorder: ((Chord?) -> Void)?
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, let callback = recorder {
      if !event.isARepeat { callback(event.keyCode == 53 ? nil : Chord.parse(event)) }
      return
    }
    super.sendEvent(event)
  }
  override func resignKey() {
    recorder?(nil)
    super.resignKey()
  }
  override func close() {
    recorder?(nil)
    super.close()
  }
}
