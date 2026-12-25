import Foundation

enum UILanguage {
  static let key = "interfaceLanguage"
  static let defaultChoice = "system"
  static func usesEnglish(_ choice: String?, preferred: String?) -> Bool {
    switch choice ?? defaultChoice {
    case "en": return true
    case "zh-Hans": return false
    default:
      return Locale.Language(identifier: preferred ?? "en").languageCode?.identifier != "zh"
    }
  }
  static var english: Bool {
    usesEnglish(UserDefaults.standard.string(forKey: key), preferred: Locale.preferredLanguages.first)
  }
  private static func bundle(_ language: String) -> Bundle? {
    guard let url = Bundle.main.resourceURL?.appendingPathComponent(language + ".lproj") else { return nil }
    return Bundle(url: url)
  }
  private static let en = bundle("en")
  private static let zh = bundle("zh-Hans")

  static func text(_ key: String, english: Bool, table: String = "Localizable") -> String {
    let fallback = en?.localizedString(forKey: key, value: nil, table: table) ?? key
    if english { return fallback }
    return zh?.localizedString(forKey: key, value: fallback, table: table) ?? fallback
  }
}

func L(_ key: String) -> String { UILanguage.text(key, english: UILanguage.english) }

func LF(_ key: String, _ number: Int) -> String { String(format: L(key), number) }

func resourcePlist<T: Decodable>(_ name: String) -> T {
  guard let url = Bundle.main.url(forResource: name, withExtension: "plist"),
    let data = try? Data(contentsOf: url),
    let result = try? PropertyListDecoder().decode(T.self, from: data)
  else { preconditionFailure("Missing or invalid resource: "+name) }
  return result
}

// Frozen v0.9.5 IDs, independent of later translations. Do not rewrite defaults on launch.
enum LegacyTools {
  static let mapping: [String: String] = resourcePlist("LegacyTools")
  static func normalized(_ values: [String]) -> [String] {
    values.map { mapping[$0] ?? $0 }
  }

  static func read(_ key: String, from defaults: UserDefaults) -> [String] {
    normalized(defaults.stringArray(forKey: key) ?? [])
  }
}

enum RecordingCopy: String, CaseIterable {
  case title, enable, repair, historyWarning, restart, finishExport, saveScroll
  case guide, label, allowed, denied, settings, menu, cancel

  var text: String { UILanguage.text(rawValue, english: UILanguage.english, table: "ScreenRecording") }
}
