import CoreGraphics

extension Recognition {
  struct Line {
    let text: String
    let box: CGRect
    var y: CGFloat { box.midY }
  }

  // Vision occasionally separates a field name from its value on the same row.
  static func joinFields(_ lines: [Line]) -> [Line] {
    var output: [Line] = []
    for item in lines {
      if let prev = output.last, prev.text.hasSuffix(":") || prev.text.hasSuffix("："),
         abs(prev.y - item.y) < min(prev.box.height, item.box.height) * 0.45,
         item.box.minX >= prev.box.maxX - 4,
         item.box.minX - prev.box.maxX < prev.box.height * 1.5 {
        output[output.count - 1] = Line(text: prev.text + " " + item.text, box: prev.box.union(item.box))
      } else { output.append(item) }
    }
    return output
  }

  typealias Tile = (rect: CGRect, owned: Range<CGFloat>, lines: [Line])

  // Vision can see a row only in the neighbouring crop. Borrow complete
  // observations from its margin without another Vision request.
  static func fillSeams(_ tiles: inout [Tile]) {
    guard tiles.count > 1 else { return }
    for i in tiles.indices {
      let tile = tiles[i]
      var rows = tile.lines
      for j in [i - 1, i + 1] where tiles.indices.contains(j) {
        let neighbor = tiles[j]
        for line in neighbor.lines where !neighbor.owned.contains(line.y) {
          guard line.box.minY > 2, line.box.maxY < neighbor.rect.height - 2 else { continue }
          let box = line.box.offsetBy(dx: 0, dy: neighbor.rect.minY - tile.rect.minY)
          guard tile.owned.contains(box.midY) else { continue }
          func matches(_ other: Line, _ target: CGRect) -> Bool {
            abs(other.y - target.midY) < max(other.box.height, target.height) * 0.55 &&
              other.box.intersection(target).width > 0
          }
          guard !rows.contains(where: { tile.owned.contains($0.y) && matches($0, box) }),
                !neighbor.lines.contains(where: { neighbor.owned.contains($0.y) && matches($0, line.box) })
          else { continue }
          let index = rows.firstIndex {
            abs($0.y - box.midY) < min($0.box.height, box.height) * 0.45
              ? $0.box.minX > box.minX : $0.y > box.midY
          } ?? rows.count
          rows.insert(Line(text: line.text, box: box), at: index)
        }
      }
      tiles[i].lines = rows
    }
  }
}
