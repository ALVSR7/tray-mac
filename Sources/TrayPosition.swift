import SwiftUI

// Where the capsule rests, kept as a share of the room it can move in. That survives a new
// resolution, a moved Dock and a display that is unplugged for a while.
struct TrayPosition: Codable, Equatable {
  static let key = "trayPosition"
  static let dragKey = "dragToMove"
  var display: String?
  var x: CGFloat = 1
  var y: CGFloat = 0
  var left = false  // Which way the Inbox and the images open.
  var isDefault: Bool { x == 1 && y == 0 }

  static func read(_ preferences: UserDefaults) -> Self {
    preferences.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self()
  }
}

// The part of a display the capsule can rest in. Spots are its bottom-left corner on the screen.
struct TrayRoom {
  let frame: CGRect
  let visible: CGRect
  static let magnet: CGFloat = 24
  var left: CGFloat { visible.minX + DockLayout.trailing }
  var right: CGFloat { max(left, visible.maxX - DockLayout.trailing - DockLayout.width) }
  var top: CGFloat { visible.maxY - DockLayout.bottom - DockLayout.height }
  var bottom: CGFloat { visible.minY + DockLayout.bottom }

  // Without room for the Inbox to open from the middle, only the edges will do.
  var narrow: Bool { visible.width < 720 }
  // Let go near an edge, it lines up with that edge. Anywhere else it stays where it was put.
  func rest(_ spot: CGPoint) -> CGPoint {
    func settle(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
      value - low < Self.magnet ? low : high - value < Self.magnet ? high : value.rounded()
    }
    let x = settle(spot.x, left, right)
    return CGPoint(
      x: !narrow ? x : x - left < right - x ? left : right, y: settle(spot.y, bottom, top))
  }
  func spot(_ position: TrayPosition) -> CGPoint {
    let x = left + min(1, max(0, position.x)) * (right - left)
    let y = bottom + min(1, max(0, position.y)) * (top - bottom)
    return CGPoint(x: x.rounded(), y: y.rounded())
  }
  func share(_ spot: CGPoint) -> CGPoint {
    CGPoint(
      x: min(1, max(0, (spot.x - left) / max(1, right - left))),
      y: min(1, max(0, (spot.y - bottom) / max(1, top - bottom))))
  }
  // The border of the screen is a hard stop while the capsule is in hand. Only where another
  // display continues past the edge, with room for the capsule beside it, can it go through.
  func hold(_ r: CGRect, among others: [TrayRoom]) -> CGRect {
    let x = min(visible.maxX - DockLayout.trailing - r.width, max(left, r.minX))
    let y = min(top, max(bottom, r.minY))
    let through = others.contains { o in
      let beside =
        r.minX < x ? abs(o.frame.maxX - frame.minX) < 2 : r.minX > x && abs(o.frame.minX - frame.maxX) < 2
      return beside && y >= o.bottom && y <= o.top
    }
    if through { return CGRect(x: r.minX, y: y, width: r.width, height: r.height) }
    let over = others.contains { o in
      let stacked =
        r.minY < y ? abs(o.frame.maxY - frame.minY) < 2 : r.minY > y && abs(o.frame.minY - frame.maxY) < 2
      return stacked && x >= o.left && x + r.width <= o.visible.maxX - DockLayout.trailing
    }
    return CGRect(x: x, y: over ? r.minY : y, width: r.width, height: r.height)
  }
  func opensBelow(_ spot: CGPoint) -> Bool { spot.y + DockLayout.height / 2 > visible.midY }
  // How far the Inbox and an opened stack may reach from the capsule.
  func reach(_ spot: CGPoint) -> CGFloat {
    let free =
      opensBelow(spot)
      ? spot.y + DockLayout.height + DockLayout.bottom - visible.minY
      : visible.maxY - spot.y + DockLayout.bottom
    return min(visible.height, free)
  }
}

extension NSScreen {
  // Stays the same when displays are rearranged or plugged back in.
  var trayID: String? {
    guard let id = cgDirectDisplayID, let uuid = CGDisplayCreateUUIDFromDisplayID(id) else { return nil }
    return CFUUIDCreateString(nil, uuid.takeRetainedValue()) as String
  }
  var trayRoom: TrayRoom { TrayRoom(frame: frame, visible: visibleFrame) }
}

extension Controller {
  // A saved display that is unplugged keeps its place for when it returns.
  func findScreen(among screens: [NSScreen]) {
    guard let first = screens.first else { return }
    if position.display == nil { position.display = (screen ?? NSScreen.main ?? first).trayID }
    screen = screens.first { $0.trayID == position.display } ?? first
  }
  func trayFrame(_ spot: CGPoint) -> CGRect {
    CGRect(
      x: model.side == .right
        ? spot.x + DockLayout.width + DockLayout.trailing - size.width : spot.x - DockLayout.trailing,
      y: model.below
        ? spot.y + DockLayout.height + DockLayout.bottom - model.canvasHeight : spot.y - DockLayout.bottom,
      width: size.width, height: model.canvasHeight)
  }
  private func face(_ spot: CGPoint, in room: TrayRoom) {
    withTransaction(Transaction(animation: nil)) {
      let side: TraySide = position.left ? .left : .right
      if model.side != side { model.side = side }
      if model.below != room.opensBelow(spot) { model.below = room.opensBelow(spot) }
      model.span = room.visible.height
      if model.room != room.reach(spot) { model.room = room.reach(spot) }
    }
  }
  private func stopGlide() {
    glide?.invalidate()
    glide = nil
    tray.level = .floating
  }
  func placeTray() {
    stopGlide()
    let room = screen.trayRoom
    let spot = room.spot(position)
    face(spot, in: room)
    tray.setFrame(trayFrame(spot), display: true)
  }

  // What shows of the capsule right now, on the screen.
  var capsuleOnScreen: CGRect {
    let r = model.dockFrame
    return CGRect(
      x: tray.frame.minX + r.minX, y: tray.frame.minY + size.height - r.maxY, width: r.width, height: r.height)
  }
  // A press stops a glide, so the capsule is still under the pointer. A click lets it finish.
  func holdTray() {
    resumes = glide != nil
    glide?.invalidate()
    glide = nil
  }
  func releaseTray() {
    if resumes { settle(from: capsuleOnScreen) }
    resumes = false
  }
  // The pointer and the window as they were when the capsule was pressed.
  func liftTray(pointer: CGPoint, window: CGPoint) {
    stopGlide()
    resumes = false
    closePreview()
    withAnimation(model.small) { model.moving = true }
    if model.mode == 2 || model.unfolded { model.fold(collapseStack: true) }
    tray.level = .popUpMenu  // Over the Dock and the menu bar while it is in hand.
    NSCursor.closedHand.push()
    // An open Inbox has a wider capsule. Ease the smaller one under the pointer.
    let r = capsuleOnScreen.offsetBy(dx: window.x - tray.frame.minX, dy: 0).insetBy(dx: 12, dy: 0)
    grip = (pointer, window, pointer.x - min(r.maxX, max(r.minX, pointer.x)), CACurrentMediaTime())
    if grip!.slack != 0, tray.screen != nil {
      let link = tray.displayLink(target: self, selector: #selector(easeGrip))
      link.add(to: .main, forMode: .common)
      glide = link
    }
  }
  // Always from where it was picked up, so it stays under the pointer however fast that goes, up to
  // the border of the screen.
  func carryTray(to pointer: CGPoint, settled: Bool = false) {
    guard let grip else { return }
    let t = settled || model.reduced ? 1 : min(1, (CACurrentMediaTime() - grip.time) / 0.2)
    let origin = CGPoint(
      x: grip.window.x + pointer.x - grip.pointer.x + grip.slack * (1 - pow(1 - t, 3)),
      y: grip.window.y + pointer.y - grip.pointer.y)
    let inset = capsuleOnScreen.offsetBy(dx: -tray.frame.minX, dy: -tray.frame.minY)
    let free = inset.offsetBy(dx: origin.x, dy: origin.y)
    let under = display(under: pointer)
    let held = under.trayRoom.hold(
      free, among: NSScreen.screens.filter { $0 != under }.map(\.trayRoom))
    tray.setFrameOrigin(CGPoint(x: held.minX - inset.minX, y: held.minY - inset.minY))
  }
  private func display(under pointer: CGPoint) -> NSScreen {
    NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? screen
  }
  @objc func easeGrip(_ link: CADisplayLink) {
    guard let grip else { return link.invalidate() }
    carryTray(to: CapsuleDrag.Handle.pointer())
    if CACurrentMediaTime() - grip.time > 0.22 { link.invalidate() }
  }
  func dropTray(at pointer: CGPoint) {
    guard model.moving else { return }
    carryTray(to: pointer, settled: true)
    grip = nil
    NSCursor.pop()
    screen = display(under: pointer)
    let shown = capsuleOnScreen
    let room = screen.trayRoom
    position.left = shown.midX < room.visible.midX
    let spot = room.rest(
      CGPoint(x: position.left ? shown.minX : shown.maxX - DockLayout.width, y: shown.minY))
    let share = room.share(spot)
    position.x = share.x
    position.y = share.y
    position.display = screen.trayID
    savePosition()
    settle(from: shown)
    withAnimation(model.small) { model.moving = false }
  }
  // Everything turns to face its new side while the capsule holds still, then the capsule glides in.
  private func settle(from shown: CGRect) {
    let lifted = tray.level
    stopGlide()
    let room = screen.trayRoom
    let home = room.spot(position)
    face(home, in: room)
    let start = CGPoint(
      x: model.side == .right ? shown.maxX - DockLayout.width : shown.minX, y: shown.minY)
    let end = trayFrame(home)
    tray.contentView?.layoutSubtreeIfNeeded()
    guard !model.reduced, tray.isVisible, tray.screen != nil, hypot(start.x - home.x, start.y - home.y) > 1
    else {
      tray.setFrame(end, display: true)
      return
    }
    tray.level = lifted
    tray.setFrame(trayFrame(start), display: true)
    glidePath = (tray.frame.origin, end.origin, CACurrentMediaTime())
    let link = tray.displayLink(target: self, selector: #selector(glideStep))
    link.add(to: .main, forMode: .common)
    glide = link
  }
  @objc func glideStep(_ link: CADisplayLink) {
    let t = min(1, max(0, (link.targetTimestamp - glidePath.start) / 0.3))
    let p = 1 - pow(1 - t, 4)
    let (a, b) = (glidePath.from, glidePath.to)
    tray.setFrameOrigin(CGPoint(x: a.x + (b.x - a.x) * p, y: a.y + (b.y - a.y) * p))
    guard t >= 1 else { return }
    stopGlide()
    track()
  }
  func savePosition() {
    preferences.set(try? JSONEncoder().encode(position), forKey: TrayPosition.key)
    item?.menu = trayMenu()
  }
  @objc func resetPosition() {
    let shown = capsuleOnScreen
    position = TrayPosition(display: screen.trayID)
    savePosition()
    closePreview()
    settle(from: shown)
  }
  @objc func toggleMovable() {
    model.movable.toggle()
    preferences.set(model.movable, forKey: TrayPosition.dragKey)
    item?.menu = trayMenu()
  }
}

// A click still opens the Inbox. Past a few points of travel it moves the capsule instead.
struct CapsuleDrag: NSViewRepresentable {
  let model: Model
  @Binding var pressed: Bool
  let click: () -> Void
  func makeNSView(context: Context) -> Handle { Handle() }
  func updateNSView(_ view: Handle, context: Context) { view.control = self }

  final class Handle: NSView {
    var control: CapsuleDrag!
    // On the screen, not in the window: the window moves along with the pointer.
    static var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    static weak var held: Handle?
    private var grabbed: (pointer: CGPoint, window: CGPoint)?
    private var last = CGPoint.zero
    private var dragging = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
      guard let window else { return }
      control.model.host?.holdTray()
      last = Self.pointer()
      grabbed = (last, window.frame.origin)
      dragging = false
      control.pressed = true
      Self.held = self
    }
    override func mouseDragged(with event: NSEvent) {
      guard let grabbed, let host = control.model.host else { return }
      last = Self.pointer()
      if !dragging {
        guard hypot(last.x - grabbed.pointer.x, last.y - grabbed.pointer.y) > 4 else { return }
        dragging = true
        control.pressed = false
        host.liftTray(pointer: grabbed.pointer, window: grabbed.window)
      }
      host.carryTray(to: last)
    }
    override func mouseUp(with event: NSEvent) {
      guard grabbed != nil else { return }
      last = Self.pointer()
      let clicked = !dragging && bounds.contains(convert(event.locationInWindow, from: nil))
      letGo()
      if clicked { control.click() }
    }
    // Also called when an alert swallows the release. The capsule stays where it was last seen.
    func letGo() {
      Self.held = nil
      grabbed = nil
      control.pressed = false
      if dragging {
        dragging = false
        control.model.host?.dropTray(at: last)
      } else {
        control.model.host?.releaseTray()
      }
    }
  }
}
