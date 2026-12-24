import AppKit
import SwiftUI

final class GrabView: NSView, NSDraggingSource {
  private static var activeSource: GrabView?
  static var dragging: Bool { activeSource != nil }
  // Every image, stack and batch header answers a right-click with the same menu.
  static var menuProvider: (([Shot]) -> NSMenu?)?
  override func menu(for event: NSEvent) -> NSMenu? {
    shots.isEmpty ? nil : Self.menuProvider?(shots)
  }
  var click: () -> Void = {}
  var modifiedClick: ((Bool) -> Void)?
  private var modifiers: NSEvent.ModifierFlags = []
  var press: ((Bool) -> Void)?
  var shots: [Shot] = []
  var didDrop: ((NSDragOperation) -> Void)?
  var inFlight: ((NSDragOperation) -> Void)?
  func draggingSession(
    _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
  ) {
    Self.activeSource = nil
    let complete = inFlight
    inFlight = nil
    complete?(operation)
  }
  var showHand = false {
    didSet { if oldValue != showHand { window?.invalidateCursorRects(for: self) } }
  }
  override func resetCursorRects() {
    super.resetCursorRects()
    if showHand { addCursorRect(visibleRect, cursor: .openHand) }
  }
  var start: NSPoint?
  override func accessibilityPerformPress() -> Bool {
    click()
    return true
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with e: NSEvent) {
    if e.modifierFlags.contains(.control), let menu = menu(for: e) {
      NSMenu.popUpContextMenu(menu, with: e, for: self)
      return
    }
    start = e.locationInWindow
    modifiers = e.modifierFlags
    press?(true)
  }
  override func mouseUp(with e: NSEvent) {
    press?(false)
    defer { start = nil }
    guard start != nil, bounds.contains(convert(e.locationInWindow, from: nil)) else { return }
    // Use the flags from mouse-down even if Shift was released before the button.
    if let modifiedClick, !modifiers.intersection([.command, .shift]).isEmpty {
      modifiedClick(modifiers.contains(.shift))
    } else {
      click()
    }
  }
  override func mouseDragged(with e: NSEvent) {
    guard let p = start, hypot(p.x - e.locationInWindow.x, p.y - e.locationInWindow.y) > 4 else {
      return
    }
    start = nil
    press?(false)
    guard !shots.isEmpty, shots.allSatisfy({ $0.file.current }) else {
      NSSound.beep()
      return
    }
    let group = Self.dragItems(shots, bounds: bounds, anchor: convert(p, from: nil))
    Self.activeSource = self
    inFlight = didDrop
    let session = beginDraggingSession(with: group, event: e, source: self)
    session.draggingFormation = .pile
  }
  static func dragItems(_ shots: [Shot], bounds: CGRect, anchor: CGPoint? = nil) -> [NSDraggingItem]
  {
    // Even a tiny grip lifts the same legible preview, centered under the pointer.
    let center = anchor ?? CGPoint(x: bounds.midX, y: bounds.midY)
    return shots.enumerated().map { n, shot in
      let image = shot.preview
      let item = NSDraggingItem(pasteboardWriter: shot.file.url as NSURL)
      let h = min(144, 144 * image.size.height / image.size.width)
      let w = h * image.size.width / image.size.height
      item.setDraggingFrame(
        CGRect(
          x: center.x - w / 2 + CGFloat(min(n, 3)) * 6,
          y: center.y - h / 2 + CGFloat(min(n, 3)) * 4, width: w, height: h), contents: image
      )
      return item
    }
  }
  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation { .copy }
}
struct Grab: NSViewRepresentable {
  let shots: [Shot]
  var showHand = false
  var press: ((Bool) -> Void)? = nil
  var drop: ((NSDragOperation) -> Void)? = nil
  var modifiedClick: ((Bool) -> Void)? = nil
  var action: () -> Void
  func makeNSView(context: Context) -> GrabView {
    let view = GrabView()
    view.setAccessibilityElement(true)
    view.setAccessibilityRole(.button)
    return view
  }
  func updateNSView(_ view: GrabView, context: Context) {
    view.showHand = showHand
    view.click = action
    view.modifiedClick = modifiedClick
    view.shots = shots
    view.press = press
    view.didDrop = drop
  }
}
