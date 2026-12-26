import SwiftUI

// All coordinates are measured from the original tray's corner anchor. Images read left to right,
// top to bottom. The short row is the one farthest from the capsule: first above it, last below it.
struct StackGrid {
  let count: Int
  let maxColumns = 3
  let card: CGRect
  let limit: CGFloat
  let scrollY: CGFloat?
  let side: TraySide
  let below: Bool
  let columnGap: CGFloat = 14
  let rowGap: CGFloat = 12

  init(count: Int, card: CGRect, room: CGFloat, scrollY: CGFloat? = nil, side: TraySide = .right,
    below: Bool = false
  ) {
    self.side = side
    self.below = below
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
    return CGRect(x: x, y: below ? card.minY : card.maxY - height, width: width, height: height)
  }
  func indices(in row: Int) -> Range<Int> {
    if below { return row * maxColumns..<min(count, (row + 1) * maxColumns) }
    let end = count - (rowCount - 1 - row) * maxColumns
    return max(0, end - maxColumns)..<end
  }
  // Rows between an image and the capsule.
  func level(_ index: Int) -> Int { (below ? index : count - 1 - index) / maxColumns }
  // How far scrolling has carried the images from where they rest.
  var scrolled: CGFloat { below ? -hiddenAbove : hiddenBelow }
  func offset(_ index: Int) -> CGSize {
    if below {
      let row = indices(in: level(index))
      let column = side == .left ? index - row.lowerBound : index + 1 - row.upperBound
      return CGSize(width: CGFloat(column) * stepX, height: CGFloat(level(index)) * stepY)
    }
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
    return min(excess, max(0, scrollY ?? (below ? 0 : excess)))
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
    // The empty end of the short row lets clicks through.
    if below {
      guard point.y > bounds.maxY - card.height + hiddenBelow else { return true }
      let lastRow = CGFloat(indices(in: rowCount - 1).count) * stepX - columnGap
      return side == .right ? point.x >= card.maxX - lastRow - 2 : point.x <= card.minX + lastRow + 2
    }
    if point.y < bounds.minY + card.height - hiddenAbove {
      let firstRow = CGFloat(indices(in: 0).count) * stepX - columnGap
      return side == .right
        ? point.x >= card.minX + offset(0).width - 2 : point.x <= card.minX + firstRow + 2
    }
    return true
  }
}
