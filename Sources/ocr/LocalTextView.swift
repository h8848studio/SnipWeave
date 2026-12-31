import AppKit

final class LocalTextView: NSTextView {
  weak var resultPanel: ResultOverlay?
  override func keyDown(with event: NSEvent) {
    if let resultPanel, event.keyCode == 53 || event.keyCode == 36 {
      resultPanel.keyDown(with: event)
    } else {
      super.keyDown(with: event)
    }
  }
  override func copy(_ sender: Any?) {
    guard let resultPanel, resultPanel.copyButton.isEnabled else { return }
    let range = selectedRange()
    if range.length > 0 {
      _ = resultPanel.copyText((string as NSString).substring(with: range))
    } else {
      resultPanel.copyAll()
    }
  }
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    if e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command {
      if e.keyCode == 8 {
        copy(nil)
        return true
      }
      if e.keyCode == 0 {
        selectAll(nil)
        return true
      }
    }
    return super.performKeyEquivalent(with: e)
  }
}
