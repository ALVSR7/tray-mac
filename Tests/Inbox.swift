import AppKit
import SwiftUI

@MainActor func checkInbox(root: URL, board: NSPasteboard, pref: UserDefaults) async throws {
  let controller = Controller()
  let m = controller.model
  m.clipboard = board
  let window = controller.panel(size, Tray(m: m))
  window.setFrameOrigin(CGPoint(x: -9000, y: -9000))
  window.orderFrontRegardless()
  defer { window.orderOut(nil) }
  let view = window.contentView!
  func settle(_ name: String? = nil) async {
    try? await Task.sleep(for: .milliseconds(520))
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()
    guard let name else { return }
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    let out = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
      .appendingPathComponent("inbox-" + name + ".png")
    try! rep.representation(using: .png, properties: [:])!.write(to: out)
  }
  func tree(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(tree) }
  func grabs(_ batch: Batch, circles: Bool = false) -> [GrabView] {
    let ids = Set(batch.shots.map(\.id))
    return tree(view).compactMap { $0 as? GrabView }.filter {
      ($0.bounds.size == CGSize(width: 32, height: 32)) == circles
        && !$0.visibleRect.isEmpty && $0.shots.first.map { ids.contains($0.id) } == true
    }
  }
  func center(_ v: NSView) -> CGPoint {
    v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil)
  }
  func header(_ batch: Batch) -> GrabView {
    guard
      let title = grabs(batch).first(where: { $0.showHand && $0.shots.count == batch.shots.count })
    else {
      fatalError(
        "Missing title for \(batch.shots.count) shots. Visible targets \(grabs(batch).map { center($0) })"
      )
    }
    return title
  }
  func click(_ point: CGPoint, _ flags: NSEvent.ModifierFlags = []) {
    for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      NSApp.sendEvent(
        NSEvent.mouseEvent(
          with: kind, location: point, modifierFlags: kind == .leftMouseDown ? flags : [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
          pressure: 1)!)
    }
  }
  func scrollToNewest() async {
    let list = tree(view).compactMap { $0 as? NSScrollView }.first!
    list.contentView.scroll(to: .zero)
    list.reflectScrolledClipView(list.contentView)
    await settle("backTop")
    precondition(list.contentView.bounds.minY < 1, "Could not return to newest batch")
  }
  func disclosure(_ batch: Batch) {
    click(CGPoint(x: 390, y: center(header(batch)).y))
  }
  func verifyDrag(_ source: GrabView, _ shots: [Shot]) throws {
    let items = GrabView.dragItems(source.shots, bounds: source.bounds)
    precondition(items.count == shots.count && items.allSatisfy { $0.draggingFrame.height > 0 })
    board.clearContents()
    precondition(board.writeObjects(items.map { $0.item as! NSURL }))
    try Checks.verify(board, shots, filesOnly: true)
  }

  let files = try (0..<19).map { n in
    try Checks.fixture(root.appendingPathComponent("strip-\(n).png"), 390, 844, n % 11)
  }
  let macFixture = try (0..<6).map { i in
    try Checks.fixture(root.appendingPathComponent("wide-\(i).png"), 1280, 720, 3 + i)
  }
  func checkAlignment(_ batch: Batch, columns: Int, macEdges: CGRect) {
    let tiles = grabs(batch).filter { $0.shots.count == 1 }
    precondition(tiles.count == 6)
    for i in stride(from: 0, to: 6, by: columns) {
      let row = Set(batch.shots[i..<(i + columns)].map(\.id))
      let bounds = tiles.filter { row.contains($0.shots[0].id) }
        .map { $0.convert($0.bounds, to: nil) }.reduce(CGRect.null) { $0.union($1) }
      precondition(abs(bounds.minX - macEdges.minX) < 1 && abs(bounds.maxX - macEdges.maxX) < 1)
    }
  }
  let dock = DockLayout.frame
  let dockCenter = CGPoint(x: dock.midX, y: dock.midY)
  precondition(m.hit(dockCenter) && m.hit(CGPoint(x: dock.minX + 2, y: dock.midY)))
  precondition(!m.hit(CGPoint(x: dock.minX - 2, y: dock.midY)))
  precondition(!m.hit(CGPoint(x: dock.minX + 1, y: dock.minY + 1)))
  await settle("empty")
  click(CGPoint(x: dock.midX, y: size.height - dock.midY))
  await settle()
  precondition(m.mode == 2 && m.hit(dockCenter))
  precondition(m.hit(CGPoint(x: dock.minX - 8, y: dock.midY)))
  click(CGPoint(x: dock.midX, y: size.height - dock.midY))
  await settle()
  precondition(m.mode == 0)
  let history = History(defaults: pref)
  controller.preferences = pref
  let time = Date().addingTimeInterval(-60)
  func macShot(_ n: Int, _ seconds: Double) {
    m.receive([macFixture[n]], phone: false, at: time.addingTimeInterval(seconds))
  }
  m.history = history
  func checkAutoCopy() async throws {
    let before = board.changeCount
    m.receive([files[0]], phone: true)
    macShot(0, 0)
    await settle()
    let menu = controller.trayMenu()
    precondition(menu.item(withTitle: "Group Mac Screenshots") == nil)
    let item = menu.item(withTitle: "Auto-Copy")!
    func toggle() { menu.performActionForItem(at: menu.index(of: item)) }
    precondition(!m.autoCopy && item.state == .off && board.changeCount == before)
    toggle()
    precondition(pref.bool(forKey: Controller.autoCopyKey))
    precondition(controller.trayMenu().item(withTitle: "Auto-Copy")?.state == .on)
    let relaunched = Model()
    relaunched.clipboard = board
    relaunched.autoCopy = pref.bool(forKey: Controller.autoCopyKey)
    relaunched.restore(history.restore())
    await settle()
    precondition(board.changeCount == before && relaunched.all.count == 2)
    print("PASS Auto-Copy starts off, persists, leaves existing history and clipboard alone")

    func verifyArrival(_ count: Int, _ name: String) async throws {
      await settle(name)
      let shots = m.floating!.shots
      precondition(shots.count == count && m.autoCopiedIDs == shots.map(\.id))
      precondition(m.copiedIDs.isEmpty)
      try Checks.verify(board, shots)
    }
    macShot(1, 1)
    try await verifyArrival(1, "copy-mac-single")
    macShot(2, 1.1)
    macShot(3, 1.2)
    try await verifyArrival(1, "copy-mac-retake")
    precondition(m.floating?.shots.first?.file == macFixture[3].file)
    precondition(m.groups.prefix(4).allSatisfy { $0.shots.count == 1 })
    m.receive(Array(macFixture[4...5]), phone: false)
    try await verifyArrival(1, "copy-mac-together")
    precondition(m.all.prefix(6).map(\.file) == macFixture.reversed().map(\.file))
    m.receive([files[1]], phone: true)
    try await verifyArrival(1, "copy-phone-single")
    m.receive(Array(files[2...4]), phone: true)
    try await verifyArrival(3, "copy-phone-group")
    let batch = m.floating!
    m.toggleSpread()
    await settle()
    precondition(m.unfolded && m.pending?.id == batch.id)
    m.toggleSpread()
    await settle("copy-after")
    precondition(m.autoCopiedIDs.isEmpty && m.pending?.id == batch.id)
    print("PASS Auto-Copy singles, rapid Mac retakes, simultaneous arrivals, AirDrop group, full quality and sticky preview")

    // An unrelated newer clipboard write always wins.
    macShot(5, 17)
    board.clearContents()
    board.setString("Keep me", forType: .string)
    let protected = board.changeCount
    let stale = Transfer.prepare(batch.shots.map(\.file))!
    precondition(!Transfer.write(stale, to: board, ifUnchanged: protected - 1))
    await settle()
    precondition(board.changeCount == protected && m.notice == nil)
    m.receive(Array(files[5...7]), phone: true)
    toggle()
    await settle()
    precondition(!pref.bool(forKey: Controller.autoCopyKey) && item.state == .off)
    precondition(board.changeCount == protected && m.autoCopiedIDs.isEmpty)
    m.copy(batch.shots)
    await settle()
    try Checks.verify(board, batch.shots)
    m.dismiss(m.all)
    await settle()
    print("PASS Auto-Copy yields to a newer clipboard, cancels on disable and preserves manual copy")
  }
  try await checkAutoCopy()
  for i in 0..<4 { macShot(i, Double(i) / 10) }
  let newestFirst = macFixture.prefix(4).reversed().map(\.file)
  precondition(m.groups.count == 4 && m.all.map(\.file) == newestFirst)
  precondition(m.floating?.shots.map(\.file) == [macFixture[3].file])
  m.toggleSpread()
  precondition(!m.unfolded)
  await settle("mac-retake")
  let saved = Model()
  saved.restore(history.restore())
  precondition(saved.groups.count == 4 && saved.all.map(\.file) == newestFirst)
  let legacyMac = History.Record(phone: false, files: newestFirst, receivedAt: time)
  let legacyDrop = History.Record(phone: true, files: files.prefix(3).map(\.file))
  pref.set(try JSONEncoder().encode([legacyMac, legacyDrop]), forKey: History.key)
  let restoredMac = Model()
  restoredMac.restore(history.restore())
  precondition(restoredMac.groups.map { $0.shots.count } == [1, 1, 1, 1, 3])
  precondition(restoredMac.all.map(\.file) == newestFirst + legacyDrop.files)
  precondition(restoredMac.groups.prefix(4).allSatisfy { $0.receivedAt == time })
  precondition(restoredMac.pending == nil)
  m.show(1)
  await settle("mac-retakes")
  precondition(m.lines.count == 2 && m.lines.allSatisfy { !$0.isBatch && $0.shots.count == 2 })
  let newest = m.all[0], oldest = m.all[3]
  let firstTile = grabs(m.lines[0]).first { $0.shots.first?.id == newest.id }!
  let lastTile = grabs(m.lines[1]).first { $0.shots.first?.id == oldest.id }!
  try verifyDrag(firstTile, [newest])
  click(center(firstTile), .command)
  await settle()
  click(center(lastTile), .shift)
  await settle("mac-range")
  precondition(m.chosen.map(\.file) == newestFirst)
  try verifyDrag(grabs(m.lines[0]).first { $0.shots.count == 4 }!, m.chosen)
  m.copy(m.chosen)
  await settle()
  try Checks.verify(board, m.chosen)
  m.fold()
  m.dismiss(m.all)
  await settle()
  print("PASS Mac retakes stay separate, old stacks restore in order, manual range copy and drag")

  m.receive(Array(files.prefix(4)), phone: true)
  await settle("drop-stack")
  let stackBatch = m.floating!
  let grid = m.grid(stackBatch)
  precondition(grid.columns == 3 && grid.rowCount == 2 && grid.bounds.minX > 0)
  m.toggleSpread()
  await settle("drop-grid")
  precondition(m.hit(CGPoint(x: grid.bounds.midX, y: grid.bounds.midY)))
  let points = stackBatch.shots.map { shot in
    center(grabs(stackBatch).first { $0.shots.count == 1 && $0.shots[0].id == shot.id }!)
  }
  let change = board.changeCount
  m.hot = stackBatch.shots[3].id
  await settle("drop-hover")
  click(points[3], .shift)
  precondition(m.choosing && m.selected == [stackBatch.shots[3].id], "Shift-click at \(points[3]) selected \(m.selected), expected \(stackBatch.shots[3].id)")
  await settle("shift-first")
  m.shiftHeld = true
  m.hot = stackBatch.shots[1].id
  await settle("shift-preview")
  precondition(stackBatch.shots.filter(m.highlighted).count == 3 && m.selected.count == 1)
  click(points[1], .shift)
  m.shiftHeld = false
  await settle("shift-stack")
  precondition(m.chosen.map(\.id) == stackBatch.shots.suffix(3).map(\.id) && board.changeCount == change)
  let bar = m.stackBar!
  let clear = CGPoint(x: bar.minX + 108, y: size.height - bar.midY)
  precondition(m.hit(CGPoint(x: clear.x, y: bar.midY)))
  click(clear)
  await settle("shift-stack-cleared")
  precondition(m.choosing && m.selected.isEmpty && m.pending?.shots.count == 4)
  click(points[0], .shift)
  click(points[1], .shift)
  precondition(m.chosen.map(\.id) == stackBatch.shots.prefix(2).map(\.id))
  await settle()
  try verifyDrag(grabs(stackBatch).first { $0.shots.count == 2 }!, m.chosen)
  m.show()
  precondition(!m.choosing && m.selected.isEmpty && m.stackBar == nil)
  precondition(m.expandedBatchID == stackBatch.id)
  m.fold(collapseStack: true)
  m.dismiss(m.all)
  await settle()
  print("PASS AirDrop Shift-click on Copy, reverse range preview, sticky Clear, fresh anchor and original drag")
  m.receive(Array(files[0..<2]), phone: true)
  m.receive(Array(files[2..<5]), phone: true)
  m.receive([macFixture[0]], phone: false, at: Date().addingTimeInterval(-6))
  m.receive([macFixture[1]], phone: false)
  m.receive(Array(files[5..<11]), phone: true)
  let stack = m.stickyRect(m.groups[0])
  precondition(stack.midX + 7.5 == dock.midX && stack.width == 79 && stack.height == 172)
  precondition(m.collapseRect(m.groups[0]).maxX <= size.width)
  precondition(m.hit(dockCenter) && dock.width == 88 && dock.height == 41)
  await settle("dock")
  m.toggleSpread()
  await settle("sticky")
  m.show()
  precondition(m.expandedBatchID == m.groups[0].id)
  await settle("handoff")
  m.toggleBatch(m.groups[0].id)
  m.fold()
  precondition(!m.unfolded)
  await settle()
  print("PASS capsule press targets, sticky sizing and expanded batch handoff")
  m.show()
  await settle("aligned")
  let six = m.groups[0]
  let macPair = m.lines[1]
  precondition(macPair.shots.count == 2 && !macPair.isBatch)
  let macEdges = grabs(macPair).map { $0.convert($0.bounds, to: nil) }
    .reduce(CGRect.null) { $0.union($1) }
  precondition(abs(macEdges.width - 334) < 1)
  checkAlignment(six, columns: 6, macEdges: macEdges)
  let mac = macPair.shots[0]
  let phone = six.shots[1]
  let places = six.shots.map { shot in
    center(grabs(six).first { $0.shots.count == 1 && $0.shots[0].id == shot.id }!)
  }
  let macPoint = center(grabs(macPair).first { $0.shots.first?.id == mac.id }!)
  let before = m.all.map(\.id)
  let stored = pref.data(forKey: History.key)
  m.hot = mac.id
  await settle()
  click(macPoint, .command)
  await settle("shift-anchor")
  precondition(m.selected == [mac.id])
  click(places[2], .shift)
  await settle("shift-mixed")
  precondition(m.chosen.map(\.id) == six.shots.suffix(4).map(\.id) + [mac.id])
  click(places[5], .shift)
  precondition(m.selected == [mac.id, six.shots[5].id])
  await settle()
  click(CGPoint(x: dock.maxX - 360 + 112, y: DockLayout.panelInset + 22))
  await settle("shift-clear")
  precondition(m.selected.isEmpty && m.choosing && m.all.map(\.id) == before)
  precondition(pref.data(forKey: History.key) == stored && m.all.allSatisfy { $0.file.current })
  click(places[0], .shift)
  click(places[3], .shift)
  precondition(m.chosen.map(\.id) == six.shots.prefix(4).map(\.id))
  m.filter = 1
  m.select(mac, extending: true)
  precondition(m.hidden == 4 && m.selected.count == 5)
  m.clearSelection()
  m.select(macPair.shots[1], extending: true)
  precondition(m.chosen.map(\.id) == [macPair.shots[1].id])
  m.filter = 0
  m.cancelSelection()
  await settle()
  print("PASS Shift-click across sources, shrink, Clear only selection and select again")
  m.hot = mac.id
  await settle("hover-circle")
  let circle = grabs(macPair, circles: true).first { $0.shots.first?.id == mac.id }!
  click(center(circle))
  precondition(m.choosing && m.selected == [mac.id] && m.hot == nil)
  await settle()
  let phoneTile = grabs(six).first { $0.shots.count == 1 && $0.shots.first?.id == phone.id }!
  click(center(phoneTile))
  await settle("selection")
  precondition(m.selected == [mac.id, phone.id] && grabs(six, circles: true).isEmpty)
  let sources = grabs(six).filter { $0.shots.count == 2 }
  precondition(sources.count == 2)
  for source in sources { try verifyDrag(source, m.chosen) }
  sources[0].didDrop?([])
  precondition(m.choosing && m.selected == [mac.id, phone.id])
  click(CGPoint(x: dock.maxX - 59, y: DockLayout.panelInset + 22))
  await settle("selection-copied")
  precondition(m.confirmed(m.chosen) && m.selected.count == 2)
  try Checks.verify(board, m.chosen)
  sources[1].didDrop?(.copy)
  precondition(!m.choosing && m.selected.isEmpty && m.mode == 2)
  await settle()
  m.hot = phone.id
  await settle()
  let stripCircle = grabs(six, circles: true).first { $0.shots.first?.id == phone.id }!
  click(center(stripCircle))
  precondition(m.choosing && m.selected == [phone.id])
  await settle()
  click(center(phoneTile))
  precondition(m.choosing && m.selected.isEmpty)
  m.cancelSelection()
  await settle()
  print("PASS Mac and compact AirDrop circles, mixed drag from either tile, cancel, Copy and drop")
  disclosure(six)
  await settle("aligned-expanded")
  let opened = grabs(six).filter { $0.shots.count == 1 }.map { $0.convert($0.bounds, to: nil) }
  let topRow = opened.filter { abs($0.midY - opened.map(\.midY).max()!) < 1 }.sorted { $0.minX < $1.minX }
  precondition(abs(topRow[0].minX - macEdges.minX) < 1 && abs(topRow.last!.maxX - macEdges.maxX) < 1)
  precondition(zip(topRow, topRow.dropFirst()).allSatisfy { abs($1.minX - $0.maxX - PhotoRows.gap) < 0.6 })
  print("PASS six-wide strip and the opened rows align to paired Mac screenshots, with even gaps")
  // Switch tabs independently of removing the two temporary Mac files.
  m.filter = 2
  await settle()
  m.dismiss(macPair.shots)
  let three = m.groups[1]
  await settle("strip")
  precondition(m.lines.map { $0.shots.count } == [6, 3, 2] && m.expandedBatchID == nil)
  precondition(grabs(six).filter({ $0.shots.count == 1 }).count == 6)
  try verifyDrag(header(six), six.shots)
  try verifyDrag(grabs(six).first { $0.shots.first?.id == six.shots[2].id }!, [six.shots[2]])
  disclosure(six)
  await settle("expanded")
  precondition(m.expandedBatchID == six.id && grabs(six).filter({ $0.shots.count == 1 }).count == 6)
  let rows = Set(grabs(six).filter { $0.shots.count == 1 }.map { Int(center($0).y.rounded()) })
  precondition(rows.count == 2)
  try verifyDrag(header(six), six.shots)
  let copyGrip = grabs(six).first { !$0.showHand && $0.shots.count == 6 }!
  try verifyDrag(copyGrip, six.shots)
  precondition(
    GrabView.dragItems(six.shots, bounds: copyGrip.bounds).first!.draggingFrame.height == 144)
  click(CGPoint(x: 341, y: center(header(six)).y))
  await settle("copied")
  precondition(m.confirmed(six.shots))
  try Checks.verify(board, six.shots)
  disclosure(six)
  await settle()
  precondition(m.expandedBatchID == nil)
  click(center(header(three)))
  await settle("second")
  precondition(m.expandedBatchID == three.id)
  print(
    "PASS header and tile drag, chevron, two rows of three, Copy all, collapse and expand older")
  precondition(center(header(six)).y < 485)
  disclosure(six)
  await settle("switch")
  precondition(m.expandedBatchID == six.id && grabs(six).filter({ $0.shots.count == 1 }).count == 6)
  m.filter = 1
  precondition(m.lines.isEmpty && m.expandedBatchID == nil)
  m.filter = 0
  m.receive(Array(files[11...]), phone: true)
  let eight = m.groups[0]
  await settle("overflow")
  precondition(grabs(eight).filter({ $0.shots.count == 1 }).count == 6)
  disclosure(six)
  await settle("olderSix")
  precondition(m.expandedBatchID == six.id)
  precondition(
    grabs(six).filter({ $0.shots.count == 1 && $0.visibleRect.height >= 170 }).count == 6)
  disclosure(six)
  await settle()
  precondition(m.expandedBatchID == nil)
  await scrollToNewest()
  try verifyDrag(header(eight), eight.shots)
  click(CGPoint(x: 356, y: center(header(eight)).y))
  await settle()
  precondition(m.confirmed(eight.shots))
  try Checks.verify(board, eight.shots)
  let more = grabs(eight).first {
    $0.shots.count == 8 && center($0).y < center(header(eight)).y - 40
  }!
  click(center(more))
  precondition(m.expandedBatchID == eight.id)
  await settle("eight")
  let scroll = tree(view).compactMap { $0 as? NSScrollView }.first!
  let end = scroll.documentView!.bounds.height - scroll.contentView.bounds.height
  scroll.contentView.scroll(to: CGPoint(x: 0, y: min(189, end)))
  scroll.reflectScrolledClipView(scroll.contentView)
  await settle("eightScroll")
  let last = eight.shots.last!
  try verifyDrag(grabs(eight).first { $0.shots.first?.id == last.id }!, [last])
  m.select(eight.shots[1])
  m.select(last, extending: true)
  precondition(m.chosen.map(\.id) == eight.shots.dropFirst().map(\.id))
  m.toggleBatch(eight.id)
  m.select(six.shots[0], extending: true)
  precondition(m.chosen.map(\.id) == eight.shots[1...5].map(\.id) + [six.shots[0].id])
  m.clearSelection()
  m.pick(last)
  precondition(m.chosen.map(\.id) == [last.id])
  m.fold()
  precondition(m.selected.isEmpty && m.expandedBatchID == nil)
  let restored = Model()
  restored.restore(history.restore())
  precondition(restored.groups.map(\.receivedAt) == m.groups.map(\.receivedAt))
  let legacy = History.Record(phone: true, files: six.shots.map(\.file))
  pref.set(try JSONEncoder().encode([legacy]), forKey: History.key)
  let older = history.restore()
  precondition(older.count == 1 && older[0].2 == nil && older[0].0.count == 6)
  m.show()
  m.toggleBatch(eight.id)
  m.dismiss(Array(eight.shots.dropLast()))
  precondition(m.expandedBatchID == nil && m.lines.first?.shots.count == 1)
  m.receive([files[12]], phone: false)
  m.receive([files[13]], phone: false)
  precondition(m.lines.first?.phone == false && m.lines.first?.shots.count == 2)
  print(
    "PASS 8-file overflow, compact copy, scroll, selection, old and new history, dismissal, Mac pairing"
  )
}
