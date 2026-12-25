import AppKit

// Render the actual editor over a synthetic sample, never the user's desktop.
@MainActor func editorExample(_ file: String) throws {
  let frame = CGRect(x: 0, y: 0, width: 1032, height: 588)
  let image = Backdrop(style: 3, padding: 96, radius: 20, shadow: true)
    .draw(PreferencesView.sample)!
  let window = Surface(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
  let view = Canvas(frame: frame, image: image, long: false)
  window.contentView = view
  view.region = CGRect(x: 76, y: 76, width: 880, height: 436)
  view.marks = [
    Mark(tool: "tool.rectangle", pts: [.init(x:315,y:135), .init(x:620,y:202)], color: .systemRed, width: 4),
    Mark(tool: "tool.arrow", pts: [.init(x:743,y:294), .init(x:622,y:202)], color: .systemRed, width: 5),
    Mark(tool: "tool.number", pts: [.init(x:763,y:310)], color: .systemRed, text: "1", width: 4)
  ]
  view.tool = "tool.arrow"
  view.toolbar()
  view.layoutSubtreeIfNeeded()
  let rep = view.bitmapImageRepForCachingDisplay(in: frame)!
  view.cacheDisplay(in: frame, to: rep)
  try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
}
