import SwiftUI

// Photos of any shape in full rows: nothing is cropped, and every gap is the same.
struct PhotoRow: Identifiable {
  // Its place in the list. A new photo then pushes the others along, and no row is rebuilt.
  let id: Int
  let shots: [Shot]
  let widths: [CGFloat]
  let height: CGFloat
}
enum PhotoRows {
  static let gap: CGFloat = 10
  static let tallest: CGFloat = 180
  // A row that can't fill the width, like most last ones, is as tall as a full row of screenshots.
  static let usual: CGFloat = 165
  static let shortest: CGFloat = 100

  static func split(_ ratios: [CGFloat], width: CGFloat) -> [(range: Range<Int>, height: CGFloat)] {
    var rows = [(range: Range<Int>, height: CGFloat)]()
    var start = 0
    var sum: CGFloat = 0
    func height(_ count: Int, _ sum: CGFloat) -> CGFloat { (width - gap * CGFloat(count - 1)) / sum }
    for (i, ratio) in ratios.enumerated() {
      let before = i > start ? height(i - start, sum) : .infinity
      let after = height(i - start + 1, sum + ratio)
      // A wide photo would squash its neighbors, so it starts the next row instead.
      if after < shortest && i > start {
        rows.append((start..<i, before <= tallest * 1.35 ? before : usual))
        start = i
        sum = ratio
      } else {
        sum += ratio
      }
      let now = height(i - start + 1, sum)
      if now <= tallest {
        rows.append((start..<(i + 1), now))
        start = i + 1
        sum = 0
      }
    }
    if start < ratios.count {
      rows.append((start..<ratios.count, min(usual, height(ratios.count - start, sum))))
    }
    return rows
  }
}
extension Model {
  func photoRows(_ shots: [Shot]) -> [PhotoRow] {
    let ratios = shots.map { min(2.6, max(0.42, ratio($0))) }
    return PhotoRows.split(ratios, width: InboxLayout.rowWidth).enumerated().map { n, row in
      PhotoRow(
        id: n, shots: Array(shots[row.range]),
        widths: ratios[row.range].map { $0 * row.height }, height: row.height)
    }
  }
}
struct PhotoRowView: View {
  @ObservedObject var m: Model
  let row: PhotoRow
  var body: some View {
    HStack(spacing: PhotoRows.gap) {
      ForEach(Array(row.shots.enumerated()), id: \.element.id) { n, shot in
        Thumb(m: m, items: [shot], w: row.widths[n], h: row.height)
      }
    }.frame(width: InboxLayout.rowWidth, alignment: .leading)
  }
}
