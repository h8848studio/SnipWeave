import AppKit
import ServiceManagement

final class MenuBarController {
  private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

  func refresh(owner: App, conflicts: Set<Int>) {
    item.button?.image = snipWeaveMenuIcon()
    let shelfMenu = owner.shelfMenu
    shelfMenu.supermenu?.items.first(where: { $0.submenu === shelfMenu })?.submenu = nil
    let m = NSMenu()
    func line(_ name: String, _ action: Selector) {
      let l = m.addItem(withTitle: name, action: action, keyEquivalent: "")
      l.target = owner
    }
    for (idx, chord) in Chord.stored.enumerated() {
      let title = idx == 0 ? L("capture.area") : L("capture.scrolling")
      let ok = !conflicts.contains(idx)
      line(
        title + "     " + chord.label + (ok ? "" : L("shortcut.inactive")),
        idx == 0 ? #selector(App.still) : #selector(App.longShot))
    }
    m.addItem(.separator())
    line(L("clipboard.edit"), #selector(App.editClipboard))
    line(L("menu.pickColor"), #selector(App.pickScreen))
    owner.setupShelf(m)
    m.addItem(.separator())
    line(L("menu.settings"), #selector(App.showPreferences))
    m.items.last?.keyEquivalent = ","
    line(L("menu.guide"), #selector(App.guide))
    line(L("menu.shortcuts"), #selector(App.refresh))
    line(RecordingCopy.menu.text, #selector(App.privacy))
    line(L("menu.login"), #selector(App.login))
    m.items.last?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    m.addItem(.separator())
    line(L("app.about"), #selector(App.about))
    line(L("update.check"), #selector(App.checkUpdates))
    line(L("menu.quit"), #selector(App.quitApp))
    item.menu = m
    NSLog("SnipWeave: %@ / %@", m.items[0].title, m.items[1].title)
  }
}
