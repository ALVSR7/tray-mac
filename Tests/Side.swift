import AppKit
import SwiftUI

// The left position must mirror the right one, stay on screen, and survive a relaunch.
@MainActor func checkSide(root: URL) async throws {
  let suite = "local.TraySide." + UUID().uuidString
  let pref = UserDefaults(suiteName: suite)!
  defer { pref.removePersistentDomain(forName: suite) }
  pref.set(true, forKey: Controller.didSetUp)
  pref.set(true, forKey: "trayHidden")  // Keep the menu check from showing a real tray.
  let shown = Controller()
  let m = shown.model
  let window = shown.panel(size, Tray(m: m))
  window.setFrameOrigin(CGPoint(x: -9000, y: -9000))
  window.orderFrontRegardless()
  defer { window.orderOut(nil) }
  func snap(_ name: String) async {
    try? await Task.sleep(for: .milliseconds(520))
    let v = window.contentView!
    v.layoutSubtreeIfNeeded()
    v.displayIfNeeded()
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    let out = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
      .appendingPathComponent("side-" + name + ".png")
    try! rep.representation(using: .png, properties: [:])!.write(to: out)
  }
  // Where the drag targets are really drawn, in the same top-left coordinates as the hit test.
  func drawn(_ id: Int) -> [CGRect] {
    func tree(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(tree) }
    return tree(window.contentView!).compactMap { $0 as? GrabView }
      .filter { $0.shots.count == 1 && $0.shots[0].id == id && $0.bounds.height > 100 }
      .map { let r = $0.convert($0.bounds, to: nil); return CGRect(x: r.minX, y: size.height - r.maxY, width: r.width, height: r.height) }
  }
  func mirrored(_ r: CGRect) -> CGRect {
    CGRect(x: size.width - r.maxX, y: r.minY, width: r.width, height: r.height)
  }
  let files = try (0..<5).map { n in
    try Checks.fixture(root.appendingPathComponent("side-\(n).png"), 390, 844, n)
  }
  for count in [1, 3, 5] {
    m.side = .right
    m.receive(Array(files[0..<count]), phone: true)
    let b = m.groups[0]
    let right = (m.dockFrame, m.stickyRect(b), m.collapseRect(b))
    m.side = .left
    precondition(m.dockFrame == mirrored(right.0) && m.dockFrame.minX == DockLayout.trailing)
    precondition(m.stickyRect(b) == mirrored(right.1) && m.collapseRect(b) == mirrored(right.2))
    precondition(count == 1 || m.collapseRect(b).minX >= 0)
    let dock = m.dockFrame
    precondition(m.hit(CGPoint(x: dock.midX, y: dock.midY)))
    precondition(!m.hit(CGPoint(x: right.0.midX, y: right.0.midY)))
    var r = m.stickyRect(b)
    precondition(m.hit(CGPoint(x: r.midX, y: r.midY)))
    // Closed, the card or the whole fan sits centered over the capsule on both sides.
    let fan: CGFloat = count > 1 ? 7.5 : 0
    precondition(abs(r.midX - fan - dock.midX) < 0.01 && abs(right.1.midX + fan - right.0.midX) < 0.01)
    await snap("left-stack-\(count)")
    guard count > 1 else { continue }
    m.toggleSpread()
    await snap("left-open-\(count)")
    let grid = m.grid(b)
    r = grid.card
    precondition(m.collapseRect(b).maxX == r.minX)
    precondition(grid.bounds.minX == r.minX && grid.bounds.maxX <= size.width)
    for (i, shot) in b.shots.enumerated() {
      let o = grid.offset(i)
      let spot = CGRect(x: r.minX + o.width, y: r.minY + o.height, width: r.width, height: r.height)
      precondition(m.hit(CGPoint(x: spot.midX, y: spot.midY)), "No target for card \(i) of \(count)")
      precondition(
        drawn(shot.id).contains { abs($0.midX - spot.midX) < 3 && abs($0.midY - spot.midY) < 3 },
        "Card \(i) of \(count) expected \(spot), drawn \(drawn(shot.id))")
    }
    if count == 5 {
      // Two cards above three: the empty top-right spot must let clicks through.
      precondition(!m.hit(CGPoint(x: grid.bounds.maxX - 20, y: grid.bounds.minY + 40)))
    }
    let c = m.collapseRect(b)
    precondition(m.hit(CGPoint(x: c.midX, y: c.midY)))
    // Choosing images: the bar sits beside the capsule.
    m.select(b.shots[0])
    let bar = m.stackBar!
    precondition(bar.minX == m.dockFrame.maxX + 10 && bar.maxX <= size.width)
    precondition(m.hit(CGPoint(x: bar.midX, y: bar.midY)))
    await snap("left-choosing-\(count)")
    m.side = .right
    precondition(m.stackBar == mirrored(bar) && m.stackBar!.minX >= 0)
    m.side = .left
    m.cancelSelection()
    m.toggleSpread()
  }
  // With nothing to show, the capsule closes down to its arrow. A new image opens it again.
  for side in TraySide.allCases {
    m.side = side
    m.receive([files[0]], phone: true)
    precondition(!m.resting && m.dockFrame == side.place(DockLayout.frame))
    await snap("full-\(side.rawValue)")
    if let b = m.floating { m.tuckAway(b.id) }
    m.hideThumbs()
    await snap("arrow-\(side.rawValue)")
    precondition(m.resting && m.dockFrame == side.place(DockLayout.restFrame) && !m.all.isEmpty)
    let arrow = m.dockFrame
    precondition(m.hit(CGPoint(x: arrow.midX, y: arrow.midY)))
    precondition(!m.hit(CGPoint(x: arrow.midX - 50 * side.outward, y: arrow.midY)))
  }
  m.side = .left
  m.show()
  await snap("left-inbox")
  precondition(m.dockFrame.minX == DockLayout.trailing && m.dockFrame.width == 104)
  precondition(m.hit(CGPoint(x: 20, y: 300)) && !m.hit(CGPoint(x: 380, y: 300)))
  m.fold()

  let c = Controller()
  c.preferences = pref
  c.screen = NSScreen.main!
  c.tray = c.panel(size, Tray(m: c.model))
  let menu = c.trayMenu().item(withTitle: "Position")!.submenu!
  precondition(menu.items.map(\.title) == ["Left", "Right"] && menu.items[1].state == .on)
  let area = c.screen.visibleFrame
  menu.performActionForItem(at: 0)
  precondition(c.model.side == .left && TraySide.read(pref) == .left)
  precondition(menu.items[0].state == .on && menu.items[1].state == .off)
  precondition(c.tray.frame.minX == area.minX && c.tray.frame.minY == c.screen.frame.minY)
  precondition(c.trayMenu().item(withTitle: "Position")!.submenu!.items[0].state == .on)
  menu.performActionForItem(at: 1)
  precondition(c.model.side == .right && c.tray.frame.maxX == area.maxX)
  pref.set("unknown", forKey: TraySide.key)
  precondition(TraySide.read(pref) == .right)
  print("PASS left and right positions, mirrored targets, expanded rows, menu and persistence")
}
