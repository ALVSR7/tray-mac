import SwiftUI

// All coordinates are measured from the original tray's bottom-corner anchor.
// The first row can be short. The last row always contains the newest items.
struct StackGrid {
  let count: Int
  let maxColumns = 3
  let card: CGRect
  let limit: CGFloat
  let scrollY: CGFloat?
  let side: TraySide
  let columnGap: CGFloat = 14
  let rowGap: CGFloat = 12

  init(count: Int, card: CGRect, room: CGFloat, scrollY: CGFloat? = nil, side: TraySide = .right) {
    self.side = side
    self.count = count
    self.card = card
    self.scrollY = scrollY
    limit = Self.heightLimit(room)
  }

  static func heightLimit(_ room: CGFloat) -> CGFloat {
    max(172, floor(room * 0.70))
  }

  var rowCount: Int { (count + maxColumns - 1) / maxColumns }
  var columns: Int { min(maxColumns, count) }
  var stepX: CGFloat { card.width + columnGap }
  var stepY: CGFloat { card.height + rowGap }
  var contentHeight: CGFloat { CGFloat(rowCount) * stepY - rowGap }
  var scrolls: Bool { contentHeight > limit }
  var bounds: CGRect {
    let height = min(contentHeight, limit)
    let width = CGFloat(columns) * stepX - columnGap
    let x = side == .right ? card.maxX - width : card.minX
    return CGRect(x: x, y: card.maxY - height, width: width, height: height)
  }
  func indices(in row: Int) -> Range<Int> {
    let end = count - (rowCount - 1 - row) * maxColumns
    return max(0, end - maxColumns)..<end
  }
  func offset(_ index: Int) -> CGSize {
    let fromEnd = count - 1 - index
    if side == .left {
      // Rows keep reading left to right, but line up with the left edge.
      let first = indices(in: rowCount - 1 - fromEnd / maxColumns).lowerBound
      return CGSize(width: CGFloat(index - first) * stepX, height: -CGFloat(fromEnd / maxColumns) * stepY)
    }
    return CGSize(width: -CGFloat(fromEnd % maxColumns) * stepX, height: -CGFloat(fromEnd / maxColumns) * stepY)
  }
  var hiddenAbove: CGFloat {
    let excess = max(0, contentHeight - limit)
    return min(excess, max(0, scrollY ?? excess))
  }
  var hiddenBelow: CGFloat { max(0, contentHeight - limit - hiddenAbove) }
  var closeCenter: CGPoint {
    let left = hiddenAbove > card.height - 12 ? bounds.minX : card.minX + offset(0).width
    return CGPoint(x: left + 6.5, y: bounds.minY)
  }
  func contains(_ point: CGPoint) -> Bool {
    let close = CGRect(x: closeCenter.x - 12, y: closeCenter.y - 12, width: 24, height: 24)
    if close.contains(point) { return true }
    guard bounds.insetBy(dx: -2, dy: -2).contains(point) else { return false }
    // The first row can be short. Its empty end lets clicks through.
    if point.y < bounds.minY + card.height - hiddenAbove {
      let firstRow = CGFloat(indices(in: 0).count) * stepX - columnGap
      return side == .right
        ? point.x >= card.minX + offset(0).width - 2 : point.x <= card.minX + firstRow + 2
    }
    return true
  }
}
