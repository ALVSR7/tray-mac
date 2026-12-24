import AppKit
import SwiftUI

// The Settings button opens the menu bar menu, and hiding the icon never locks anyone out.
@MainActor func checkSettings(root: URL, pref: UserDefaults) async throws {
  let c = Controller()
  c.preferences = pref
  pref.set(true, forKey: Controller.didSetUp)
  let m = c.model
  m.host = c
  c.screen = NSScreen.main!
  // In its real place for the menu's position, but invisible.
  let window = c.panel(size, Tray(m: m))
  c.tray = window
  window.alphaValue = 0
  window.ignoresMouseEvents = true
  let f = c.screen.visibleFrame
  window.setFrame(
    CGRect(x: f.maxX - size.width, y: c.screen.frame.minY, width: size.width, height: size.height),
    display: true)
  window.orderFrontRegardless()
  defer { window.orderOut(nil) }
  m.receive([try Checks.fixture(root.appendingPathComponent("settings.png"), 390, 844, 3)], phone: true)
  m.show()
  try await Task.sleep(for: .milliseconds(520))
  func press() async -> [String] {
    var titles = [String]()
    c.menuOpened = { menu in
      titles = menu.items.map(\.title)
      let timer = Timer(timeInterval: 0.05, repeats: false) { _ in menu.cancelTrackingWithoutAnimation() }
      RunLoop.main.add(timer, forMode: .common)
    }
    // Two fast clicks open it once.
    let button = CGPoint(x: m.inboxFrame.maxX - 26, y: DockLayout.panelInset + InboxLayout.footer / 2)
    precondition(m.hit(CGPoint(x: button.x, y: size.height - button.y)), "Settings can't be clicked")
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      NSApp.sendEvent(
        NSEvent.mouseEvent(
          with: type, location: button, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    }
    try? await Task.sleep(for: .milliseconds(400))
    c.menuOpened = nil
    return titles
  }
  let first = await press()
  precondition(first == c.trayMenu().items.map(\.title) && first.contains("Hide Menu Bar Icon"), "\(first)")
  precondition(!c.menuOpen && m.mode == 2, "The Inbox closed with its menu")

  precondition(c.menuIconVisible)
  c.toggleMenuIcon()
  precondition(!c.menuIconVisible && pref.bool(forKey: "menuIconHidden") && m.notice != nil)
  let second = await press()
  precondition(second.contains("Show Menu Bar Icon"))
  // Hiding Tray as well brings the icon back, and showing Tray hides it again.
  c.toggleTrayVisibility()
  precondition(c.trayHidden && c.menuIconVisible)
  c.toggleTrayVisibility()
  precondition(!c.trayHidden && !c.menuIconVisible)
  let next = Controller()
  next.preferences = pref
  precondition(!next.menuIconVisible, "The choice was not remembered")
  // Opening Tray again while hidden shows the Inbox.
  c.toggleTrayVisibility()
  _ = c.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
  precondition(!c.trayHidden && m.mode == 2)
  window.orderOut(nil)
  c.toggleMenuIcon()
  precondition(c.menuIconVisible)
  print("PASS Settings opens the same menu from the Inbox, icon hides, returns and is remembered")
}
