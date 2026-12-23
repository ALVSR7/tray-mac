import SwiftUI

// All coordinates are measured from the original tray's bottom-right anchor.
// The first row can be short. The last row always contains the newest items.
struct StackGrid {
  let count: Int
  let maxColumns: Int
  let card: CGRect
  let limit: CGFloat
  let scrollY: CGFloat?
  let columnGap: CGFloat = 14
  let rowGap: CGFloat = 12

  init(count: Int, card: CGRect, room: CGFloat, scrollY: CGFloat? = nil, maxColumns: Int = 3) {
    self.maxColumns = maxColumns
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
    return CGRect(x: card.maxX - width, y: card.maxY - height, width: width, height: height)
  }
  func indices(in row: Int) -> Range<Int> {
    let end = count - (rowCount - 1 - row) * maxColumns
    return max(0, end - maxColumns)..<end
  }
  func offset(_ index: Int) -> CGSize {
    let fromEnd = count - 1 - index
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
    if point.y < bounds.minY + card.height - hiddenAbove
      && point.x < card.minX + offset(0).width - 2
    {
      return false
    }
    return true
  }
}
