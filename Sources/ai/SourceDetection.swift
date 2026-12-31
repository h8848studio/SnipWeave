import AppKit
import NaturalLanguage

// Local hint only. Automatic translation still lets the model read the original image.
enum SourceDetection {
  static func detect(_ text: String) -> TranslationTarget? {
    let sample = String(text.prefix(2048)).trimmingCharacters(in: .whitespacesAndNewlines)
    let letters = sample.unicodeScalars.filter { CharacterSet.letters.contains($0) }
    let shortLatin = sample.count <= 24 && letters.allSatisfy { $0.isASCII }
    guard letters.count >= (shortLatin ? 4 : 2) else { return nil }
    let recognizer = NLLanguageRecognizer()
    // Short Latin snippets have little context. Prefer English among supported
    // languages, but do not constrain long text or force a language on the model.
    if shortLatin && sample.allSatisfy({ $0.isLetter || $0.isWhitespace }) {
      recognizer.languageConstraints = [.english, .french, .german, .spanish]
      recognizer.languageHints = [.english: 0.5, .french: 0.1, .german: 0.1, .spanish: 0.1]
    }
    recognizer.processString(sample)
    guard let best = recognizer.languageHypotheses(withMaximum: 2).max(by: { $0.value < $1.value }),
          best.value >= 0.65 else { return nil }
    guard let language = TranslationTarget(rawValue: best.key.rawValue) else { return nil }
    // A confident majority can still hide a bilingual selection. Ignore isolated
    // Latin initials and short product codes, but don't guess for substantial runs.
    if language == .english || language == .simplified || language == .traditional {
      let han = letters.filter { $0.properties.isIdeographic }.count
      let latin = letters.filter { $0.isASCII }.count
      if han >= 4, latin >= 8, min(han, latin) * 5 >= han + latin { return nil }
    }
    return language
  }
}

extension TranslationTarget {
  func suggestedTarget(englishUI: Bool) -> Self {
    switch self {
    case .simplified, .traditional: return .english
    case .english: return .simplified
    default: return englishUI ? .english : .simplified
    }
  }
}
