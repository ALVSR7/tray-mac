import AppKit
import SwiftUI

// The capsule goes anywhere, stays there, and everything it opens stays on the screen.
@MainActor func checkPosition(root: URL) async throws {
  let suite = "local.TrayPosition." + UUID().uuidString
  let pref = UserDefaults(suiteName: suite)!
  defer { pref.removePersistentDomain(forName: suite) }
  pref.set(true, forKey: Controller.didSetUp)
  pref.set(true, forKey: "trayHidden")  // Never show a real tray here.
  let files = try (0..<12).map { n in
    try Checks.fixture(root.appendingPathComponent("spot-\(n).png"), 390, 844, n)
  }
  func inside(_ r: CGRect, _ area: CGRect) -> Bool { area.insetBy(dx: -0.6, dy: -0.6).contains(r) }

  // Let go anywhere on any display: on screen, never behind the Dock, and it does not creep.
  let displays = [
    ("laptop", TrayRoom(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visible: CGRect(x: 0, y: 47, width: 1512, height: 902))),
    ("big one on the left", TrayRoom(frame: CGRect(x: -2560, y: 200, width: 2560, height: 1440), visible: CGRect(x: -2560, y: 270, width: 2560, height: 1340))),
    ("Dock on the left", TrayRoom(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visible: CGRect(x: 64, y: 0, width: 1448, height: 949))),
    ("narrow", TrayRoom(frame: CGRect(x: 0, y: 0, width: 540, height: 960), visible: CGRect(x: 0, y: 47, width: 540, height: 880))),
    ("small", TrayRoom(frame: CGRect(x: 0, y: 0, width: 1280, height: 800), visible: CGRect(x: 0, y: 70, width: 1280, height: 697))),
  ]
  let c = Controller()
  c.preferences = pref
  let m = c.model
  m.receive(Array(files[0..<8]), phone: true)
  let capsule = CGSize(width: DockLayout.width, height: DockLayout.height)
  for (name, room) in displays {
    for x in stride(from: room.frame.minX - 60, through: room.frame.maxX + 60, by: 97) {
      for y in stride(from: room.frame.minY - 60, through: room.frame.maxY + 60, by: 61) {
        let spot = room.rest(CGPoint(x: x, y: y))
        let r = CGRect(origin: spot, size: capsule)
        precondition(inside(r, room.visible.insetBy(dx: 22, dy: 21)), "\(name): off screen or too close at \(r)")
        precondition(room.rest(spot) == spot, "\(name): moved on its own from \(spot)")
        let share = room.share(spot)
        let back = room.spot(TrayPosition(x: share.x, y: share.y))
        precondition(abs(back.x - spot.x) <= 1 && abs(back.y - spot.y) <= 1, "\(name): \(spot) came back as \(back)")
        // What it opens, in screen coordinates.
        m.side = r.midX < room.visible.midX ? .left : .right
        m.below = room.opensBelow(spot)
        m.room = room.reach(spot)
        let window = c.trayFrame(spot)
        func screen(_ r: CGRect) -> CGRect {
          CGRect(x: window.minX + r.minX, y: window.minY + size.height - r.maxY, width: r.width, height: r.height)
        }
        let area = room.visible
        m.mode = 0
        m.unfolded = false
        precondition(screen(m.dockFrame) == r, "\(name): capsule drawn at \(screen(m.dockFrame)), not \(r)")
        precondition(inside(screen(m.stickyRect(m.groups[0])), area), "\(name): stack off screen from \(spot)")
        m.unfolded = true
        let grid = m.grid(m.groups[0])
        precondition(inside(screen(grid.bounds), area), "\(name): open stack off screen from \(spot)")
        precondition(inside(screen(m.collapseRect(m.groups[0])), room.frame), "\(name): Collapse off screen from \(spot)")
        m.choosing = true
        precondition(inside(screen(m.stackBar!), room.frame) && !m.stackBar!.intersects(m.dockFrame))
        m.choosing = false
        precondition(m.noticeInset + 39 <= m.room, "\(name): Undo off screen from \(spot)")
        m.unfolded = false
        precondition(m.noticeInset + 39 <= m.room)
        m.mode = 2
        precondition(m.noticeInset + 39 <= m.room)
        let inbox = screen(m.inboxFrame)
        precondition(inside(inbox, area) && inbox.height >= 240, "\(name): Inbox \(inbox) from \(spot)")
        precondition(!m.inboxFrame.intersects(m.dockFrame))
        m.mode = 0
      }
    }
    precondition(room.rest(CGPoint(x: room.right - 10, y: room.bottom + 9)) == CGPoint(x: room.right, y: room.bottom))
  }
  m.dismiss(m.all)
  print("PASS every drop on four displays stays on screen, with room for the Inbox")

  // In hand, the border of the screen is a hard stop, unless another display continues past it.
  let main = displays[0].1
  let west = TrayRoom(frame: CGRect(x: -1920, y: 100, width: 1920, height: 1080), visible: CGRect(x: -1920, y: 100, width: 1920, height: 1050))
  let north = TrayRoom(frame: CGRect(x: 0, y: 982, width: 1512, height: 900), visible: CGRect(x: 0, y: 982, width: 1512, height: 870))
  for width in [DockLayout.width, 104] {
    func at(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: width, height: DockLayout.height) }
    let limits = main.visible.insetBy(dx: 22, dy: 21)
    for x in stride(from: CGFloat(-300), through: 1800, by: 50) {
      for y in stride(from: CGFloat(-200), through: 1200, by: 50) {
        let free = at(x, y), held = main.hold(free, among: [])
        precondition(inside(held, limits), "\(free) went past the border to \(held)")
        precondition(!inside(free, limits) || held == free, "\(free) was held for no reason")
        // With a display on the left, the other three borders still stop it.
        let two = main.hold(free, among: [west])
        precondition(two.maxX <= limits.maxX && two.minY >= limits.minY && two.maxY <= limits.maxY)
      }
    }
    precondition(main.hold(at(-50, 400), among: [west]) == at(-50, 400), "Stopped at a border with a display beyond it")
    precondition(west.hold(at(-40, 400), among: [main]) == at(-40, 400), "Can't come back")
    precondition(main.hold(at(-50, 80), among: [west]).minX == 22, "Went left below the other display")
    precondition(main.hold(at(700, 960), among: [north]) == at(700, 960) && main.hold(at(700, 960), among: [west]).maxY == limits.maxY)
  }
  print("PASS hard stop at every border, open only toward another display")

  // Below the capsule, images are drawn where the hit test expects them, in reading order.
  let shown = Controller()
  let v = shown.model
  let window = shown.panel(size, Tray(m: v))
  window.setFrameOrigin(CGPoint(x: -9000, y: -9000))
  window.orderFrontRegardless()
  defer { window.orderOut(nil) }
  func tree(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(tree) }
  func drawn(_ id: Int) -> [CGRect] {
    tree(window.contentView!).compactMap { $0 as? GrabView }
      .filter { $0.shots.count == 1 && $0.shots[0].id == id && $0.bounds.height > 100 }
      .map { let r = $0.convert($0.bounds, to: nil); return CGRect(x: r.minX, y: size.height - r.maxY, width: r.width, height: r.height) }
  }
  for side in TraySide.allCases {
    for count in [1, 3, 5, 12] {
      v.side = side
      v.below = false
      v.receive(Array(files[0..<count]), phone: true)
      let b = v.groups[0], above = v.stickyRect(b)
      v.below = true
      let card = v.stickyRect(b)
      precondition(card.minX == above.minX && card.minY - v.dockFrame.maxY == DockLayout.frame.minY - above.maxY)
      precondition(v.dockFrame.minY == v.ceiling + DockLayout.bottom)
      precondition(v.hit(CGPoint(x: card.midX, y: card.midY)))
      guard count > 1 else { v.dismiss(v.all); continue }
      try await Task.sleep(for: .milliseconds(250))
      v.toggleSpread()
      try await Task.sleep(for: .milliseconds(650))
      let grid = v.grid(b)
      precondition(grid.bounds.minY == card.minY && grid.indices(in: 0).lowerBound == 0)
      for (i, shot) in b.shots.enumerated() {
        let o = grid.offset(i)
        let spot = CGRect(x: grid.card.minX + o.width, y: grid.card.minY + o.height, width: card.width, height: card.height)
        guard spot.maxY <= grid.bounds.maxY + 1 else { continue }  // Further down the list.
        precondition(v.hit(CGPoint(x: spot.midX, y: spot.midY)), "No target for \(i) of \(count)")
        precondition(
          drawn(shot.id).contains { abs($0.midX - spot.midX) < 3 && abs($0.midY - spot.midY) < 3 },
          "\(side) \(i) of \(count) expected \(spot), drawn \(drawn(shot.id))")
      }
      if count == 5 {
        // Three above two: the empty spot in the last row lets clicks through.
        let x = side == .right ? grid.bounds.minX + 20 : grid.bounds.maxX - 20
        precondition(!v.hit(CGPoint(x: x, y: grid.bounds.maxY - 40)))
      }
      v.toggleSpread()
      v.dismiss(v.all)
    }
  }
  print("PASS below the capsule: cards, opened rows and clicks line up on both sides")

  // Through the capsule itself. The pointer is simulated, so the real one is never moved.
  var pointer = CGPoint.zero
  let real = CapsuleDrag.Handle.pointer
  CapsuleDrag.Handle.pointer = { pointer }
  defer { CapsuleDrag.Handle.pointer = real }
  func launch() -> Controller {
    let c = Controller()
    c.preferences = pref
    c.model.host = c
    c.model.movable = pref.object(forKey: TrayPosition.dragKey) as? Bool ?? true
    c.screen = NSScreen.main!
    c.tray = c.panel(size, Tray(m: c.model))
    c.adjust()
    return c
  }
  func handle(_ c: Controller) async -> CapsuleDrag.Handle? {
    try? await Task.sleep(for: .milliseconds(60))
    c.tray.contentView!.layoutSubtreeIfNeeded()
    return tree(c.tray.contentView!).compactMap { $0 as? CapsuleDrag.Handle }.first
  }
  func mouse(_ kind: NSEvent.EventType, _ view: NSView) -> NSEvent {
    let p = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    return NSEvent.mouseEvent(
      with: kind, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
  }
  func drag(_ c: Controller, by d: CGSize, steps: Int = 6) async {
    guard let view = await handle(c) else { fatalError("Nothing to drag") }
    let r = c.capsuleOnScreen
    pointer = CGPoint(x: r.midX, y: r.midY)
    let from = pointer
    view.mouseDown(with: mouse(.leftMouseDown, view))
    for i in 0...steps {
      let t = CGFloat(i) / CGFloat(steps)
      pointer = CGPoint(x: from.x + d.width * t, y: from.y + d.height * t)
      view.mouseDragged(with: mouse(.leftMouseDragged, view))
      let r = c.capsuleOnScreen, area = c.screen.visibleFrame
      precondition(i == 0 || NSScreen.screens.count > 1 || (area.insetBy(dx: 21.9, dy: 20.9).contains(r)), "In hand past the border at \(r)")
    }
    view.mouseUp(with: mouse(.leftMouseUp, view))
    try? await Task.sleep(for: .milliseconds(60))
  }
  let one = launch()
  let area = one.screen.trayRoom
  let corner = CGPoint(x: area.right, y: area.bottom)
  // Until it is dragged, the window is exactly where it always was.
  precondition(one.tray.frame == CGRect(x: area.visible.maxX - size.width, y: area.visible.minY, width: size.width, height: one.model.canvasHeight))
  let tall = CGRect(x: 300, y: 500, width: size.width, height: 900)
  precondition(one.tray.constrainFrameRect(tall, to: one.screen) == tall, "macOS can move the capsule")
  // A click, even a shaky one, opens and closes the Inbox and moves nothing.
  let view = await handle(one)!
  for open in [true, false] {
    pointer = CGPoint(x: 700, y: 400)
    view.mouseDown(with: mouse(.leftMouseDown, view))
    pointer.x += 3
    view.mouseDragged(with: mouse(.leftMouseDragged, view))
    view.mouseUp(with: mouse(.leftMouseUp, view))
    precondition((one.model.mode == 2) == open && !one.model.moving)
  }
  precondition(pref.data(forKey: TrayPosition.key) == nil)
  // Drag it from an open Inbox to the upper left. The Inbox closes and it stays where it was put.
  one.model.receive([files[0]], phone: true)
  one.model.show()
  await drag(one, by: CGSize(width: -area.visible.width * 0.7, height: area.visible.height * 0.6))
  let put = one.capsuleOnScreen
  precondition(one.model.mode == 0 && !one.model.moving && one.tray.level == .floating)
  precondition(one.model.side == .left && one.model.below)
  precondition(abs(put.minX - (corner.x - area.visible.width * 0.7)) < 26, "Landed at \(put)")
  precondition(one.model.hit(CGPoint(x: one.model.dockFrame.midX, y: one.model.dockFrame.midY)))
  // Relaunched, it is still there. A display that is gone keeps its place.
  let two = launch()
  precondition(two.capsuleOnScreen == put && two.model.side == .left && two.model.below, "\(two.capsuleOnScreen) \(put)")
  two.position.display = "unplugged"
  two.adjust()
  precondition(two.position.display == "unplugged" && two.screen != nil && inside(two.capsuleOnScreen, two.screen.frame))
  let three = launch()
  let before = three.capsuleOnScreen
  await drag(three, by: CGSize(width: area.visible.width * 0.52, height: -60))
  precondition(three.model.side == .right && abs(three.capsuleOnScreen.minX - before.minX - area.visible.width * 0.52) <= 1, "\(before) \(three.capsuleOnScreen)")
  // Picked up by the far end of an open Inbox's wider capsule: it stays under the pointer.
  three.model.show()
  let wide = three.capsuleOnScreen
  let held = await handle(three)!
  pointer = CGPoint(x: wide.minX + 4, y: wide.midY)
  held.mouseDown(with: mouse(.leftMouseDown, held))
  pointer.x -= 200
  held.mouseDragged(with: mouse(.leftMouseDragged, held))
  try await Task.sleep(for: .milliseconds(260))
  held.mouseDragged(with: mouse(.leftMouseDragged, held))
  precondition(three.model.moving && three.capsuleOnScreen.width == before.width && three.capsuleOnScreen.contains(pointer), "\(three.capsuleOnScreen) \(pointer)")
  precondition(three.tray.level == .popUpMenu)
  // The last stretch before letting go counts, even with no drag event for it.
  pointer.x += 60
  let expected = three.capsuleOnScreen.minX + 60
  held.mouseUp(with: mouse(.leftMouseUp, held))
  precondition(abs(three.capsuleOnScreen.minX - expected) <= 1 && !three.model.moving && three.tray.level == .floating)
  // A release that never arrives: the next look at the pointer puts it down, once.
  pointer = CGPoint(x: three.capsuleOnScreen.midX, y: three.capsuleOnScreen.midY)
  held.mouseDown(with: mouse(.leftMouseDown, held))
  pointer.y += 90
  held.mouseDragged(with: mouse(.leftMouseDragged, held))
  let seen = three.capsuleOnScreen
  func lose() async {
    pointer.x -= 300  // On its way to the alert's button.
    three.track()
    try? await Task.sleep(for: .milliseconds(280))
    three.track()
  }
  precondition(three.model.moving)
  await lose()
  let down = three.capsuleOnScreen
  precondition(abs(down.minX - seen.minX) <= 24 && abs(down.minY - seen.minY) <= 24, "Followed the pointer to the alert: \(seen) \(down)")
  precondition(!three.model.moving && three.tray.level == .floating && three.grip == nil)
  held.mouseUp(with: mouse(.leftMouseUp, held))
  precondition(three.capsuleOnScreen == down && launch().capsuleOnScreen.origin == down.origin)
  // The same for a press that never became a drag: nothing opens, nothing moves.
  held.mouseDown(with: mouse(.leftMouseDown, held))
  precondition(CapsuleDrag.Handle.held === held)
  await lose()
  held.mouseUp(with: mouse(.leftMouseUp, held))
  precondition(CapsuleDrag.Handle.held == nil && three.model.mode == 0 && three.capsuleOnScreen == down)
  // Thrown at every border in turn, it stops there and rests there.
  for (dx, dy) in [(3000.0, 0.0), (0, 3000), (-3000, 0), (0, -3000), (2500, 2500)] {
    await drag(three, by: CGSize(width: dx, height: dy), steps: 4)
    let r = three.capsuleOnScreen, area = three.screen.visibleFrame
    guard NSScreen.screens.count == 1 else { break }
    precondition(dx <= 0 || r.maxX == area.maxX - 22)
    precondition(dx >= 0 || r.minX == area.minX + 22)
    precondition(dy <= 0 || r.maxY == area.maxY - 21)
    precondition(dy >= 0 || r.minY == area.minY + 21)
  }
  // Settings: lock it, unlock it, send it home.
  func menu(_ c: Controller) -> NSMenu { c.trayMenu().item(withTitle: "Position")!.submenu! }
  precondition(menu(three).items.map(\.title) == ["Drag to Move", "Reset to Bottom Right"])
  precondition(menu(three).items[0].state == .on && menu(three).items[1].isEnabled)
  menu(three).performActionForItem(at: 0)
  precondition(menu(three).items[0].state == .off)
  let locked = await handle(three)
  precondition(locked == nil, "Still draggable when locked")
  let four = launch()
  precondition(!four.model.movable && four.capsuleOnScreen == three.capsuleOnScreen)
  menu(four).performActionForItem(at: 0)
  let unlocked = await handle(four)
  precondition(unlocked != nil)
  menu(four).performActionForItem(at: 1)
  precondition(four.model.side == .right && !four.model.below && !menu(four).items[1].isEnabled)
  precondition(four.capsuleOnScreen.maxX == area.visible.maxX - 22 && four.capsuleOnScreen.minY == area.visible.minY + 21)
  // Unreadable data falls back to the corner.
  pref.set(Data("broken".utf8), forKey: TrayPosition.key)
  precondition(TrayPosition.read(pref) == TrayPosition())
  print("PASS click against drag, drop, lost release, relaunch, missing display, lock and reset")
}
