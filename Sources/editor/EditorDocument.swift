import AppKit

enum EditorGesture {
  case idle, selectRegion, move, resize, translate, stretch, draw, number, text
}

// COW snapshots share unchanged stroke buffers. Only committed changes
// invalidate redo; a tap without a stroke does not create a history item.
struct EditorDocument {
  var marks: [Mark] = []
  var selected: Int?
  var editing: Int?
  private var history: [[Mark]] = []
  private var future: [[Mark]] = []
  var canUndo: Bool { !history.isEmpty }
  var canRedo: Bool { !future.isEmpty }

  mutating func remember() {
    history.append(marks)
    if history.count > 80 { history.removeFirst() }
    future.removeAll()
  }

  mutating func changeHistory(_ forward: Bool) {
    if forward, let state = future.popLast() {
      history.append(marks)
      marks = state
    }
    if !forward, let state = history.popLast() {
      future.append(marks)
      marks = state
    }
    selected = nil
    editing = nil
  }

  mutating func deleteSelection() {
    guard let idx = selected, marks.indices.contains(idx) else { return }
    remember()
    marks.remove(at: idx)
    selected = nil
  }

  mutating func commitStroke() {
    guard let last = marks.popLast(), let start = last.pts.first,
          last.pts.contains(where: { $0 != start }) else { return }
    remember()
    marks.append(last)
  }

  mutating func commitText(_ text: String, origin: CGPoint, color: NSColor, width: CGFloat) {
    defer { editing = nil }
    if let index = editing {
      guard marks.indices.contains(index), marks[index].text != text else { return }
      remember()
      if text.isEmpty {
        marks.remove(at: index)
        selected = nil
      } else {
        marks[index].text = text
      }
    } else if !text.isEmpty {
      remember()
      marks.append(Mark(tool: "tool.text", pts: [origin], color: color, text: text, width: width))
    }
  }
}
