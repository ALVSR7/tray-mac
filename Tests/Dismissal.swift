import AppKit

private final class ClickTarget: NSPanel {
  override var canBecomeKey: Bool { true }
  var downs = 0
  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown {
      downs += 1
      return
    }
    super.sendEvent(event)
  }
}

@MainActor func checkDismissal(_ c: Controller, phones: [Incoming], mac: Incoming) async {
  let tray = c.tray!
  let m = c.model
  let ids = m.all.map(\.id)
  let panel = tray as! TrayPanel
  let initialHides = panel.hides
  let target = ClickTarget(
    contentRect: NSRect(x: -8800, y: -8900, width: 100, height: 100),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  target.orderFrontRegardless()
  defer { target.orderOut(nil) }
  func mouse(_ type: NSEvent.EventType, _ window: NSWindow, _ p: CGPoint) {
    let event = NSEvent.mouseEvent(
      with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    NSApp.sendEvent(event)
  }
  func escape() {
    let event = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: tray.windowNumber, context: nil, characters: "\u{1b}",
      charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
    NSApp.sendEvent(event)
  }
  let p = CGPoint(x: 30, y: 30)
  precondition(!tray.canBecomeKey)
  // Keep focus acquisition and the synthetic click in one event turn. Waiting
  // while the panel is key lets a real click elsewhere dismiss it before the test.
  m.show()
  tray.contentView?.layoutSubtreeIfNeeded()
  tray.contentView?.displayIfNeeded()
  precondition(tray.isKeyWindow && m.mode == 2)
  precondition(m.hit(CGPoint(x: 200, y: 300)) && m.hit(CGPoint(x: 363, y: 613)))
  precondition(!m.hit(CGPoint(x: 67, y: 578)) && !m.hit(CGPoint(x: 316, y: 585)))
  // The capsule grows out of the arrow, so click where the pointer already is: on the arrow.
  let collapse = CGPoint(
    x: m.dockFrame.maxX - DockLayout.height / 2, y: size.height - m.dockFrame.midY)
  mouse(.leftMouseDown, tray, collapse)
  mouse(.leftMouseUp, tray, collapse)
  precondition(m.mode == 0 && !tray.isKeyWindow)
  for _ in 0..<24 {
    precondition(panel.isVisible && panel.hides == initialHides)
    try? await Task.sleep(for: .milliseconds(16))
  }
  precondition(m.mode == 0 && !tray.isKeyWindow && NSApp.keyWindow !== tray)
  m.show()
  tray.contentView?.layoutSubtreeIfNeeded()
  tray.contentView?.displayIfNeeded()
  precondition(tray.isKeyWindow && m.mode == 2)
  print("PASS Collapse kept capsule onscreen, released focus and reopened")
  mouse(.leftMouseDown, tray, CGPoint(x: 250, y: 530))
  mouse(.leftMouseUp, tray, CGPoint(x: 250, y: 530))
  precondition(m.mode == 2)
  mouse(.leftMouseDragged, target, p)
  mouse(.leftMouseUp, target, p)
  precondition(m.mode == 2)
  c.preview = target
  mouse(.leftMouseDown, target, p)
  precondition(m.mode == 2 && target.downs == 1)
  c.preview = nil
  m.select(m.all.first!)
  escape()
  precondition(!m.choosing && m.selected.isEmpty && m.mode == 2 && tray.isKeyWindow)
  print("PASS Escape clears selection and keeps the tray open")
  m.choosing = true
  m.pick(m.all.first!)
  mouse(.leftMouseDown, target, p)
  precondition(target.downs == 2 && m.mode == 0 && m.selected.isEmpty)
  precondition(tray.isVisible && !tray.canBecomeKey && !tray.isKeyWindow)
  print(
    "PASS inside clicks, rounded edges, preview, drag motion and release, outside click delivered once"
  )
  c.inbox()
  mouse(.leftMouseDown, tray, CGPoint(x: 10, y: 40))
  precondition(m.mode == 0)
  m.show()
  target.makeKeyAndOrderFront(nil)
  precondition(target.isKeyWindow && m.mode == 0 && tray.isVisible)
  print("PASS focus moved to another window without a mouse event")
  for _ in 0..<8 {
    m.show()
    precondition(tray.isKeyWindow)
    escape()
    precondition(m.mode == 0 && !tray.isKeyWindow && tray.isVisible)
  }
  m.show()
  m.fold()
  mouse(.leftMouseDown, target, p)
  precondition(m.mode == 0 && target.downs == 3 && m.all.map(\.id) == ids)
  print(
    "PASS transparent padding, Escape x8, focus release, capsule still visible, Inbox contents preserved"
  )

  m.receive(phones, phone: true)
  let full = m.floating!
  let allIDs = m.all.map(\.id)
  precondition(!tray.canBecomeKey && !m.unfolded)
  m.toggleSpread()
  precondition(tray.isKeyWindow && m.unfolded)
  m.select(full.shots[0])
  m.select(full.shots[2], extending: true)
  precondition(m.selected.count == 3 && m.hit(CGPoint(x: 185, y: 612)))
  escape()
  precondition(m.unfolded && !m.choosing && m.selected.isEmpty && tray.isKeyWindow)
  print("PASS Shift range in AirDrop stack, Escape exits selection before collapsing")
  precondition(m.hit(CGPoint(x: 161, y: 482)) && m.hit(m.grid(full).closeCenter))
  precondition(m.hit(CGPoint(x: 402, y: 482)) && !m.hit(CGPoint(x: 185, y: 612)))
  precondition(m.hit(CGPoint(x: 347, y: 613)) && !m.hit(CGPoint(x: 347, y: 582)))
  mouse(.leftMouseDragged, target, p)
  mouse(.leftMouseUp, target, p)
  m.dropped([full.shots[0]], .copy)
  precondition(m.unfolded && m.floating?.id == full.id)
  precondition(m.hit(CGPoint(x: 161, y: 295)) && m.hit(CGPoint(x: 347, y: 482)))
  mouse(.leftMouseDown, target, p)
  precondition(!m.unfolded && target.downs == 4 && !tray.canBecomeKey)
  precondition(m.floating?.shots.map(\.id) == full.shots.map(\.id) && m.all.map(\.id) == allIDs)
  c.checkIdle(hovering: false, now: 70)
  precondition(c.idleDeadline?.time == 100)
  print(
    "PASS outside click in a multi-row stack, single-item drag, original batch preserved, idle timer restarted"
  )
  m.toggleSpread()
  escape()
  precondition(!m.unfolded && m.floating?.id == full.id && !tray.isKeyWindow)
  m.toggleSpread()
  mouse(.leftMouseDown, tray, CGPoint(x: 347, y: 58))
  precondition(!m.unfolded && m.floating?.id == full.id)
  m.toggleSpread()
  target.makeKeyAndOrderFront(nil)
  precondition(!m.unfolded && m.floating?.id == full.id && target.isKeyWindow)
  m.toggleSpread()
  m.show()
  m.fold()
  precondition(m.unfolded && tray.isKeyWindow)
  m.show()
  mouse(.leftMouseDown, target, p)
  precondition(!m.unfolded && m.mode == 0 && m.floating?.id == full.id && target.downs == 5)
  print("PASS stack Escape, transparent area, focus transfer and Inbox round trip")
  m.toggleSpread()
  m.receive([mac], phone: false)
  precondition(!m.unfolded && !tray.canBecomeKey && m.floating?.phone == false)
  m.receive(phones, phone: true)
  m.toggleSpread()
  m.dismiss(Array(m.floating!.shots.dropFirst()))
  precondition(!m.unfolded && !tray.canBecomeKey && m.floating?.shots.count == 1)
  m.receive(Array(phones.prefix(3)), phone: true)
  let trio = m.floating!.id
  m.toggleSpread()
  m.tuckAway(trio)
  precondition(m.floating == nil && !tray.canBecomeKey)
  m.receive(Array(phones.prefix(3)), phone: true)
  m.toggleSpread()
  try? await Task.sleep(for: .milliseconds(380))
  mouse(.leftMouseDown, target, p)
  precondition(
    !m.unfolded && m.floating?.shots.count == 3 && target.downs == 6 && !tray.canBecomeKey)
  precondition(panel.hides == initialHides && panel.isVisible)
  print("PASS replacement, file removal, dismissal and continuous panel visibility")
}
