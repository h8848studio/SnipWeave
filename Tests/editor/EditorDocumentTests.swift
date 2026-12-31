import AppKit

func testEditorDocument() {
  var doc = EditorDocument()
  let dot = Mark(tool: "tool.pen", pts: [.zero], color: .black)
  doc.marks.append(dot)
  doc.commitStroke()
  precondition(doc.marks.isEmpty && !doc.canUndo)
  doc.commitText("one", origin: .zero, color: .black, width: 2)
  doc.selected = 0
  doc.editing = 0
  doc.commitText("two", origin: .zero, color: .black, width: 2)
  doc.changeHistory(false)
  precondition(doc.marks.first?.text == "one" && doc.selected == nil)
  doc.marks.append(dot)
  doc.commitStroke()
  precondition(doc.canRedo)
  doc.changeHistory(true)
  precondition(doc.marks.first?.text == "two")
  doc.selected = 0
  doc.deleteSelection()
  precondition(doc.marks.isEmpty && !doc.canRedo)
  doc.changeHistory(false)
  doc.commitText("branch", origin: .zero, color: .black, width: 2)
  precondition(!doc.canRedo && doc.marks.count == 2)
  doc = EditorDocument()
  for i in 0..<81 { doc.commitText(String(i), origin: .zero, color: .black, width: 2) }
  for _ in 0..<80 { doc.changeHistory(false) }
  precondition(doc.marks.count == 1 && !doc.canUndo)
  print("PASS editor: text, delete, no-op stroke, redo branch and bounded history")
}
