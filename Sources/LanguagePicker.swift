import AppKit

// Keep the standard pop-up button's appearance, selection and target/action.
// AppKit's glass NSMenu window tries to become key even though it cannot.
// A transient popover lets the editor retain its own keyboard focus on dismissal.
final class LanguagePicker: NSPopUpButton {
  private let popover = NSPopover()

  func present(from anchor: NSView, rect: NSRect) {
    guard isEnabled, let window = anchor.window, window.isVisible else { return }
    if popover.isShown { popover.close(); return }
    let list = LanguageList()
    list.show(in: popover, items: itemArray, selected: indexOfSelectedItem,
              anchor: anchor, rect: rect) { [weak self, weak window] index in
      guard let self, let window, self.isEnabled, self.window === window else { return }
      self.selectItem(at: index)
      self.sendAction(self.action, to: self.target)
    }
  }

  private func openList() { present(from: self, rect: bounds) }
  override func mouseDown(with event: NSEvent) { openList() }
  override func performClick(_ sender: Any?) { openList() }
  override func accessibilityPerformPress() -> Bool {
    guard isEnabled else { return false }
    openList()
    return true
  }
  override func accessibilityPerformShowMenu() -> Bool { accessibilityPerformPress() }
  override func keyDown(with event: NSEvent) {
    if [36, 49, 76, 125, 126].contains(event.keyCode) { openList() }
    else { super.keyDown(with: event) }
  }
}

private final class LanguageList: NSViewController {
  private weak var popover: NSPopover?
  private var choose: ((Int) -> Void)?
  private var buttons: [NSButton] = []

  func show(in popover: NSPopover, items: [NSMenuItem], selected: Int, anchor: NSView, rect: NSRect,
            choose: @escaping (Int) -> Void) {
    self.popover = popover
    self.choose = choose
    for (index, item) in items.enumerated() where item.isEnabled && !item.isHidden {
      let button = NSButton(title: item.title, target: self, action: #selector(pick(_:)))
      button.bezelStyle = .accessoryBarAction
      button.showsBorderOnlyWhileMouseInside = true
      button.alignment = .left
      button.tag = index
      button.imagePosition = .imageLeading
      button.image = index == selected ? NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)
                                      : NSImage(size: NSSize(width: 14, height: 14))
      button.setAccessibilitySelected(index == selected)
      buttons.append(button)
    }
    guard !buttons.isEmpty else { return }
    let width = max(166, (buttons.map { $0.fittingSize.width }.max() ?? 0) + 12)
    let height: CGFloat = 28
    view = NSView(frame: NSRect(x: 0, y: 0, width: width + 12, height: CGFloat(buttons.count) * height + 12))
    for (i, button) in buttons.enumerated() {
      button.frame = NSRect(x: 6, y: view.bounds.height - 6 - CGFloat(i + 1) * height,
                            width: width, height: height)
      view.addSubview(button)
    }
    popover.behavior = .transient
    popover.animates = false
    popover.contentViewController = self
    popover.show(relativeTo: rect, of: anchor, preferredEdge: .minY)
    view.window?.makeFirstResponder(buttons.first { $0.tag == selected } ?? buttons[0])
  }

  @objc private func pick(_ sender: NSButton) {
    let action = choose
    popover?.close()
    action?(sender.tag)
  }

  override func keyDown(with event: NSEvent) {
    guard let i = buttons.firstIndex(where: { $0 === view.window?.firstResponder }) else {
      super.keyDown(with: event)
      return
    }
    switch event.keyCode {
    case 125, 126:
      let step = event.keyCode == 125 ? 1 : -1
      view.window?.makeFirstResponder(buttons[(i + step + buttons.count) % buttons.count])
    case 36, 76: pick(buttons[i])
    case 53: popover?.close()
    default: super.keyDown(with: event)
    }
  }
}
