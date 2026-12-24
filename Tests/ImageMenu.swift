import AppKit
import SwiftUI

// Right-click on the card, the strip, an opened tile and a selection, then Trash and Undo.
@MainActor func checkMenu(root: URL) async throws {
  let home = root.appendingPathComponent("menu-source"), bin = root.appendingPathComponent("menu-bin")
  for f in [home, bin] {
    try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
  }
  let board = NSPasteboard(name: .init("local.TrayChecks.Menu." + UUID().uuidString))
  defer { board.releaseGlobally() }
  let c = Controller()
  let m = c.model
  m.host = c
  m.clipboard = board
  c.screen = NSScreen.main!
  m.moveToTrash = { url in
    let place = bin.appendingPathComponent(url.lastPathComponent)
    try FileManager.default.moveItem(at: url, to: place)
    return place
  }
  var revealed = [URL]()
  c.reveal = { revealed = $0 }
  GrabView.menuProvider = { [weak c] in c?.imageMenu($0) }
  defer { GrabView.menuProvider = nil }
  // A plain window: the test must not run the real tray's focus handling.
  let window = c.panel(size, Tray(m: m))
  window.setFrameOrigin(CGPoint(x: -9000, y: -9000))
  window.orderFrontRegardless()
  defer { window.orderOut(nil) }
  func settle() async {
    try? await Task.sleep(for: .milliseconds(520))
    window.contentView!.layoutSubtreeIfNeeded()
  }
  func grab(_ shots: [Shot]) -> GrabView {
    func tree(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(tree) }
    return tree(window.contentView!).compactMap { $0 as? GrabView }
      .filter { $0.shots.map(\.id) == shots.map(\.id) && !$0.visibleRect.isEmpty }
      .max { $0.bounds.height < $1.bounds.height }!
  }
  // A real right-click, delivered through the window. The menu is closed right after it opens.
  func rightClick(_ view: GrabView) -> NSMenu {
    var seen: NSMenu?
    c.menuOpened = { menu in
      seen = menu
      precondition(c.menuOpen && !c.collapseExpandedView(), "The Inbox would close under its menu")
      // Let it open fully first: macOS only reports a close for a menu that opened.
      let timer = Timer(timeInterval: 0.03, repeats: false) { _ in menu.cancelTrackingWithoutAnimation() }
      RunLoop.main.add(timer, forMode: .common)
    }
    defer { c.menuOpened = nil }
    let p = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    NSApp.sendEvent(
      NSEvent.mouseEvent(
        with: .rightMouseDown, location: p, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    precondition(seen != nil, "No menu on right-click")
    return seen!
  }
  func choose(_ menu: NSMenu, _ title: String) {
    menu.performActionForItem(at: menu.indexOfItem(withTitle: title))
  }
  let files = try (0..<4).map { n in
    try Checks.fixture(home.appendingPathComponent("IMG_60\(10 + n).png"), 720, 1280, n)
  }
  m.receive(files, phone: true)
  let shots = m.groups[0].shots
  await settle()
  let card = rightClick(grab(shots))
  let many = ["Copy 4 Images", "Show in Finder", "", "Remove 4 Images from Tray", "Move 4 Images to Trash"]
  precondition(card.items.map(\.title) == many)
  m.show()
  await settle()
  let one = ["Open", "Copy", "Show in Finder", "", "Remove from Tray", "Move to Trash"]
  let menu = rightClick(grab([shots[1]]))
  precondition(menu.items.map(\.title) == one, "\(menu.items.map(\.title))")
  precondition(menu.items.allSatisfy { $0.isSeparatorItem || $0.isEnabled })
  precondition(!c.menuOpen, "Menu still counted as open")
  precondition(m.mode == 2)
  let trash = menu.items[5] as! ActionItem
  precondition(trash.attributedTitle?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .systemRed)
  c.menu(menu, willHighlight: trash)
  precondition(trash.attributedTitle?.string == "Move to Trash", "Hovered row would be blank")
  precondition(trash.attributedTitle?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .selectedMenuItemTextColor)
  c.menu(menu, willHighlight: nil)

  choose(menu, "Copy")
  try await Task.sleep(for: .milliseconds(400))
  try Checks.verify(board, [shots[1]])
  precondition(m.confirmed([shots[1]]))
  choose(menu, "Show in Finder")
  precondition(revealed == [shots[1].file.url])
  choose(menu, "Open")
  precondition(c.peekTask?.isCancelled == false, "Open did nothing")
  c.closePreview()

  choose(menu, "Remove from Tray")
  await settle()
  precondition(shots[1].file.current && m.all.count == 3 && m.notice == "Removed from Tray")
  choose(rightClick(grab([shots[2]])), "Remove from Tray")
  await settle()
  precondition(m.all.count == 2 && m.notice == "Removed 2 images from Tray")
  m.undoTrash()
  await settle()
  precondition(m.all.map(\.id) == shots.map(\.id) && m.notice == nil)

  // Removing, then trashing: Undo covers the Trash and leaves the earlier removal alone.
  m.remove([shots[0]])
  await settle()
  choose(rightClick(grab([shots[3]])), "Move to Trash")
  await settle()
  precondition(!FileManager.default.fileExists(atPath: shots[3].file.url.path))
  precondition(m.notice == "Moved to Trash" && m.all.count == 2)
  m.undoTrash()
  await settle()
  precondition(shots[3].file.current && m.all.map(\.id) == shots.dropFirst().map(\.id))

  m.toggleBatch(m.groups[0].id)
  await settle()
  precondition(rightClick(grab([shots[2]])).items.map(\.title) == one)
  m.select(shots[1])
  m.select(shots[2])
  await settle()
  precondition(rightClick(grab([shots[1], shots[2]])).items[0].title == "Copy 2 Images")
  print("PASS right-click menu on card, strip, tile and selection, every action, Undo for removal")

  // A stack goes as one. Undo keeps the order and anything that arrived meanwhile.
  m.fold()
  m.dismiss(m.all)
  m.notice = nil
  await settle()
  let more = try (0..<5).map { n in
    try Checks.fixture(home.appendingPathComponent("IMG_70\(10 + n).png"), 390, 844, n)
  }
  m.receive([more[0]], phone: false)
  m.receive(Array(more[1..<4]), phone: true)
  let stack = m.groups[0].shots
  let order = m.all.map(\.id)
  func gone(_ shots: [Shot]) -> Bool {
    shots.allSatisfy { !FileManager.default.fileExists(atPath: $0.file.url.path) }
  }
  func clickUndo() {
    let p = CGPoint(x: m.noticeRect.maxX - 28, y: m.noticeRect.midY)
    precondition(CGRect(origin: .zero, size: size).contains(m.noticeRect) && m.hit(p))
    for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      NSApp.sendEvent(
        NSEvent.mouseEvent(
          with: kind, location: CGPoint(x: p.x, y: size.height - p.y), modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    }
  }
  m.trash(stack)
  m.trash(stack)  // A second click while it works changes nothing.
  await settle()
  precondition(gone(stack) && m.all.count == 1 && m.notice == "Moved 3 images to Trash")
  m.receive([more[4]], phone: true)
  let late = m.all[0].id
  await settle()
  clickUndo()
  await settle()
  precondition(stack.allSatisfy(\.file.current) && m.all.map(\.id) == [late] + order)
  precondition(m.notice == nil && m.trashed == nil)

  // An opened stack keeps the message above its top row.
  m.dismiss([m.all[0]])
  m.receive(files, phone: true)
  m.toggleSpread()
  await settle()
  let opened = m.groups[0].shots
  m.trash([opened[1]])
  await settle()
  precondition(gone([opened[1]]) && m.unfolded)
  precondition(m.noticeRect.maxY <= m.grid(m.groups[0]).bounds.minY)
  clickUndo()
  await settle()
  precondition(m.groups[0].shots.map(\.id) == opened.map(\.id) && opened[1].file.current)
  m.toggleSpread()

  // A name that was reused is never overwritten, and a failed move changes nothing.
  m.trash([opened[0], opened[1]])
  await settle()
  let taken = opened[0].file.url
  try Data("newer".utf8).write(to: taken)
  m.undoTrash()
  await settle()
  precondition((try? Data(contentsOf: taken)) == Data("newer".utf8))
  precondition(m.groups[0].shots.map(\.id) == opened.dropFirst().map(\.id))
  precondition(m.notice == "Couldn’t put back 1. Look in the Trash.")
  m.moveToTrash = { _ in throw CocoaError(.fileWriteNoPermission) }
  let count = m.all.count
  m.trash([m.all[0]])
  await settle()
  precondition(m.all.count == count && m.all[0].file.current)
  precondition(m.notice == "Couldn’t move to Trash. Try again.")
  print("PASS Trash and Undo for a stack and one image, late arrival, reused name, failed move")

  // Selected images, from the bar in the Inbox and beside an opened stack. Undo brings them back.
  m.moveToTrash = { url in
    let place = bin.appendingPathComponent(url.lastPathComponent)
    try FileManager.default.moveItem(at: url, to: place)
    return place
  }
  m.dismiss(m.all)
  let picked = try (0..<6).map { n in
    try Checks.fixture(home.appendingPathComponent("IMG_90\(10 + n).png"), 390, 844, n)
  }
  m.receive(picked, phone: true)
  let kept = m.groups[0].shots.map(\.file)
  for inbox in [false, true] {
    if inbox { m.show() } else { m.toggleSpread() }
    await settle()
    let two = [m.groups[0].shots[1], m.groups[0].shots[4]]
    two.forEach { m.select($0) }
    await settle()
    let bar = inbox
      ? CGRect(
        x: DockLayout.frame.maxX - 360, y: size.height - DockLayout.panelInset - 43, width: 347, height: 43)
      : m.stackBar!.insetBy(dx: 3, dy: 0).offsetBy(dx: -3, dy: 0)
    precondition(bar.minX >= 0, "The bar runs off the canvas")
    // Copy is 91 wide at the end of the bar, and Trash sits just before it.
    let p = CGPoint(x: bar.maxX - 91 - 8 - 15, y: bar.midY)
    precondition(m.hit(p))
    for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      NSApp.sendEvent(
        NSEvent.mouseEvent(
          with: kind, location: CGPoint(x: p.x, y: size.height - p.y), modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    }
    for _ in 0..<100 where m.trashed == nil { try? await Task.sleep(for: .milliseconds(20)) }
    precondition(gone(two) && m.trashed?.items.count == 2 && m.notice == "Moved 2 images to Trash", m.notice ?? "")
    precondition(!m.choosing && m.selected.isEmpty && m.groups[0].shots.count == 4)
    await settle()
    clickUndo()
    for _ in 0..<100 where m.trashed != nil { try? await Task.sleep(for: .milliseconds(20)) }
    precondition(two.allSatisfy(\.file.current) && m.groups[0].shots.map(\.file) == kept)
    await settle()
  }
  print("PASS selected images go to Trash from either bar, with Undo")

  // The folder watcher must not treat a restored file as a new arrival.
  let watched = root.appendingPathComponent("menu-watch")
  try FileManager.default.createDirectory(at: watched, withIntermediateDirectories: true)
  var seen = [String]()
  let intake = Intake(
    folders: Folders(mac: watched, downloads: watched), unavailable: { _ in }, removed: { _ in }
  ) { items, _ in
    let names = items.map { $0.file.url.lastPathComponent }
    DispatchQueue.main.async { seen += names }
  }
  intake.start()
  try await Task.sleep(for: .milliseconds(200))
  let shot = try Checks.fixture(watched.appendingPathComponent("IMG_8001.png"), 390, 844, 2)
  try await Task.sleep(for: .milliseconds(1100))
  precondition(seen == ["IMG_8001.png"])
  let away = bin.appendingPathComponent("IMG_8001.png")
  try FileManager.default.moveItem(at: shot.file.url, to: away)
  try await Task.sleep(for: .milliseconds(200))
  intake.expect([shot.file])
  try FileManager.default.moveItem(at: away, to: shot.file.url)
  _ = try Checks.fixture(watched.appendingPathComponent("IMG_8002.png"), 390, 844, 3)
  try await Task.sleep(for: .milliseconds(1100))
  precondition(seen == ["IMG_8001.png", "IMG_8002.png"], "\(seen)")
  intake.stop()
  print("PASS restored file is not announced again")
}
