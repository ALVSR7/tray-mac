import AppKit
import SwiftUI

// Photos AirDropped one at a time share full rows with even gaps, whatever their shape.
@MainActor func checkRows(root: URL) async throws {
  let m = Model()
  let window = Controller().panel(size, Tray(m: m))
  window.setFrameOrigin(CGPoint(x: -9000, y: -9000))
  window.orderFrontRegardless()
  defer { window.orderOut(nil) }
  func settle() async {
    try? await Task.sleep(for: .milliseconds(520))
    window.contentView!.layoutSubtreeIfNeeded()
  }
  func frame(_ shot: Shot) -> CGRect? {
    func tree(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(tree) }
    let v = tree(window.contentView!).compactMap { $0 as? GrabView }
      .first { $0.shots.count == 1 && $0.shots[0].id == shot.id && $0.bounds.height > 70 }
    return v.map { $0.convert($0.bounds, to: nil) }
  }
  let files = try (0..<13).map {
    try Checks.fixture(root.appendingPathComponent("single-\($0).png"), 390, 844, $0)
  }
  // Any mix of shapes: every photo once and in order, full rows edge to edge, nothing tiny.
  let width = InboxLayout.rowWidth
  for shapes in [
    [0.46, 0.46, 0.46, 0.46, 0.46, 0.46], [0.75, 0.75, 0.75, 0.75], [1.5, 0.46, 0.75, 1.5, 0.46],
    [0.46, 0.46, 2.6, 0.46], [1.78, 1.78, 1.78], [0.42], [2.6], [0.56, 1.33, 0.75, 0.46, 0.46, 1, 1, 0.75],
  ] as [[CGFloat]] {
    let rows = PhotoRows.split(shapes, width: width)
    precondition(rows.flatMap { Array($0.range) } == Array(shapes.indices))
    for (n, row) in rows.enumerated() {
      let used = shapes[row.range].reduce(0) { $0 + $1 * row.height } + PhotoRows.gap * CGFloat(row.range.count - 1)
      let next = row.range.upperBound < shapes.count ? shapes[row.range.upperBound] : 0
      let squashed = (width - PhotoRows.gap * CGFloat(row.range.count)) / (shapes[row.range].reduce(0, +) + next)
      precondition(used <= width + 0.01, "\(shapes) row \(n) is \(used)")
      precondition(used > width - 0.01 || n == rows.count - 1 || squashed < PhotoRows.shortest, "\(shapes) row \(n) stops short")
      precondition(row.height <= PhotoRows.tallest * 1.35 && row.height >= 90, "\(shapes) row \(n) is \(row.height) tall")
    }
  }

  m.receive(Array(files[0..<4]), phone: true)
  m.show()
  await settle()
  for n in 4..<10 { m.receive([files[n]], phone: true) }
  await settle()
  precondition(m.lines.map { $0.shots.count } == [6, 4] && m.lines[0].loose && !m.lines[1].loose)
  let name = m.lines[0].id
  func checkGaps() {
    let spots = m.lines[0].shots.map { frame($0)! }
    let left = (size.width - DockLayout.trailing - 360) + 13
    precondition(abs(spots[0].minX - left) < 0.6 && abs(spots[4].minX - left) < 0.6, "\(spots[0].minX) \(left)")
    precondition(abs(spots[3].maxX - left - width) < 0.6, "The first row stops short: \(spots[3].maxX)")
    for i in [0, 1, 2, 4] {
      precondition(abs(spots[i + 1].minX - spots[i].maxX - PhotoRows.gap) < 0.6, "Gap after \(i)")
    }
    precondition(Set(spots.map { "\(Int($0.midX)) \(Int($0.midY))" }).count == spots.count, "Two photos share a spot")
    precondition(abs(spots[0].minY - spots[4].maxY - PhotoRows.gap) < 0.6, "Rows \(spots[0].minY - spots[4].maxY) apart")
  }
  checkGaps()

  // A new photo leads the same run. A group in between still keeps its own place.
  m.receive([files[10]], phone: true)
  await settle()
  await settle()  // The photo that moved to the next row fades out of this one.
  precondition(m.lines[0].id == name && m.lines[0].shots.count == 7)
  precondition(m.lines[0].shots[0].id == m.groups[0].shots[0].id)
  checkGaps()
  // Nothing lights up while the list moves. The photo under the pointer does once it stops.
  let under = m.lines[0].shots[2].id
  m.scrolling = true
  m.point(under, true)
  precondition(m.hot == nil)
  m.scrolling = false
  precondition(m.hot == under)
  m.point(under, false)
  precondition(m.hot == nil)
  // A Shift-click range runs through every photo in the row, not only the first six.
  let row = m.lines[0].shots
  m.select(row[0])
  m.select(m.lines[1].shots[1], extending: true)
  precondition(m.chosen.map(\.id) == (row + m.lines[1].shots.prefix(2)).map(\.id))
  m.cancelSelection()
  m.filter = 2
  await settle()
  precondition(m.lines.map { $0.shots.count } == [7, 4])
  m.filter = 0
  // Mac screenshots end the run, and a photo alone starts at the left edge.
  m.receive([files[11]], phone: false)
  m.receive([files[12]], phone: true)
  await settle()
  precondition(m.lines.map { $0.shots.count } == [1, 1, 7, 4])
  precondition(abs(frame(m.lines[0].shots[0])!.minX - (size.width - DockLayout.trailing - 347)) < 0.6)
  // Removing one keeps the rest together.
  m.dismiss([m.lines[2].shots[2]])
  await settle()
  precondition(m.lines.map { $0.shots.count } == [1, 1, 6, 4])
  print("PASS photos sent one at a time fill even rows, any shape, and stay calm while scrolling")

  // The large preview, from the same tiles.
  let c = Controller()
  // A burst of clicks opens a photo once. Another photo replaces it, X still closes.
  m.cancelSelection()
  m.host = c
  c.screen = NSScreen.main!
  let first = m.all[0], second = m.all[1]
  for _ in 0..<12 { m.pick(first) }
  try await Task.sleep(for: .milliseconds(700))
  let opened = c.preview
  precondition(opened?.isVisible == true && c.previewFile == first.file)
  // Clicked again later it closes, and a burst of clicks still counts as one.
  for _ in 0..<12 {
    m.pick(first)
    try await Task.sleep(for: .milliseconds(30))
    precondition(c.preview == nil && !opened!.isVisible, "Preview reopened")
  }
  try await Task.sleep(for: .milliseconds(400))
  m.pick(first)
  try await Task.sleep(for: .milliseconds(700))
  let reopened = c.preview
  precondition(reopened?.isVisible == true && c.previewFile == first.file)
  m.pick(second)
  precondition(reopened!.isVisible, "Closed before the next photo was ready")
  try await Task.sleep(for: .milliseconds(700))
  precondition(!reopened!.isVisible && c.preview?.isVisible == true && c.previewFile == second.file)
  m.pick(first)
  m.pick(second)
  m.pick(first)
  try await Task.sleep(for: .milliseconds(700))
  precondition(c.preview?.isVisible == true && c.previewFile == first.file)
  c.closePreview()
  precondition(c.preview == nil && c.previewFile == nil)
  m.pick(first)
  try await Task.sleep(for: .milliseconds(700))
  precondition(c.preview?.isVisible == true)
  c.closePreview()
  m.host = nil
  // iPhone screenshots follow the same rows. Taken together they are a stack, with its own header.
  m.fold()
  m.dismiss(m.all)
  for n in 0..<3 {
    m.receiveClip([files[n]], stillCurrent: false)
    m.tuckAway(m.groups[0].id)
  }
  precondition(m.groups.count == 3 && m.lines.map { $0.shots.count } == [3] && m.lines[0].loose)
  m.receiveClip([files[3]], stillCurrent: false)
  precondition(m.lines.map { $0.shots.count } == [4])
  m.receiveClip([files[4]], stillCurrent: false)
  precondition(m.lines.map { $0.shots.count } == [2, 3] && m.lines[0].isBatch && !m.lines[1].isBatch)
  print("PASS a click opens, a later one closes, bursts count once, switching still works")
}
