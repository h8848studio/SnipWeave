import Foundation

func testLocalization() {
  func entries(_ lang: String) -> [String: String] {
    let url = Bundle.main.resourceURL!.appendingPathComponent("\(lang).lproj/Localizable.strings")
    let file = try! NSString(contentsOf: url, encoding: String.Encoding.utf8.rawValue)
    return file.propertyListFromStringsFileFormat() as! [String: String]
  }
  let en = entries("en"), zh = entries("zh-Hans")
  precondition(!en.isEmpty && Set(en.keys) == Set(zh.keys))
  for (key, value) in en {
    let translated = zh[key]!
    precondition(!value.isEmpty && !translated.isEmpty, key)
    precondition(UILanguage.text(key, english: true) == value, key)
    precondition(UILanguage.text(key, english: false) == translated, key)
    precondition(value.components(separatedBy: "%ld").count == translated.components(separatedBy: "%ld").count, key)
  }
  precondition(JoinStatus.trimmed(42).localized.contains("42"))
  precondition(JoinStatus.noMatch.isWarning && !JoinStatus.stitched.isWarning)
  precondition(LF("scan.errorCode", -12).contains("-12"))
  print("PASS bilingual UI: \(en.count) keys and numeric placeholders")
}
