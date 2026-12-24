import AppKit
import SwiftUI

let size = CGSize(width: 432, height: 640)
// Which bottom corner holds the tray. Layout is worked out for the right side, then mirrored.
enum TraySide: String, CaseIterable {
  case left = "Left"
  case right = "Right"
  static let key = "traySide"
  static func read(_ preferences: UserDefaults) -> Self {
    preferences.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .right
  }
  func place(_ r: CGRect) -> CGRect {
    self == .right ? r : CGRect(x: size.width - r.maxX, y: r.minY, width: r.width, height: r.height)
  }
  // Points away from the middle of the screen on either side.
  var outward: CGFloat { self == .right ? 1 : -1 }
  var edge: Edge.Set { self == .right ? .trailing : .leading }
  var corner: Alignment { self == .right ? .bottomTrailing : .bottomLeading }
  var anchor: UnitPoint { self == .right ? .bottomTrailing : .bottomLeading }
  var row: Alignment { self == .right ? .trailing : .leading }
}
// Drawing and pointer tracking share this bottom-corner anchor, even on tall displays.
enum DockLayout {
  static let trailing: CGFloat = 6
  static let bottom: CGFloat = 6
  static let width: CGFloat = 88
  static let height: CGFloat = 39
  static let frame = CGRect(
    x: size.width - trailing - width, y: size.height - bottom - height, width: width, height: height)
  static let collapseFrame = CGRect(x: frame.maxX - 104, y: frame.minY, width: 104, height: height)
  static let panelInset = bottom + height + 11
  // With no images to show, only the arrow remains, in a circle at the same outer edge.
  static let restFrame = CGRect(x: frame.maxX - height, y: frame.minY, width: height, height: height)
}
enum InboxLayout {
  // One bar for Settings and for the selection, so choosing images never moves the list. At 52,
  // the round Settings button shares its center with the panel's 26-point corner.
  static let footer: CGFloat = 52
  static let macWidth: CGFloat = 162
  static let macGap: CGFloat = 10
  static let rowWidth = macWidth * 2 + macGap
}
let timeScale: Double = 1
let actionBlue = Color(red: 0.015, green: 0.38, blue: 0.88)
@MainActor final class Model: ObservableObject {

  @Published var demonstratingDrag = false
  @Published var theme: TrayTheme = .standard
  var history: History?
  private var serial = 0
  @Published var copiedIDs = [Int]()
  @Published var notice: String?
  private var copyTask: Task<Void, Never>?
  private var clearNotice: Task<Void, Never>?
  func warn(_ message: String) {
    notice = message
    clearNotice?.cancel()
    clearNotice = Task {
      try? await Task.sleep(for: .seconds(4))
      if !Task.isCancelled { notice = nil }
    }
  }
  var hidden: Int { chosen.filter { filter != 0 && (filter == 2) != $0.phone }.count }
  func confirmed(_ items: [Shot]) -> Bool { !items.isEmpty && copiedIDs == items.map(\.id) }
  private func makeGroups(_ items: [Incoming], phone: Bool, receivedAt: Date?) -> [Batch] {
    let shots = items.map { item -> Shot in
      serial += 1
      return Shot(item, id: serial, phone: phone)
    }
    if phone, let first = shots.first {
      return [Batch(id: first.id, phone: true, shots: shots, receivedAt: receivedAt)]
    }
    // Older versions saved Mac retakes together, newest first. Keep that order.
    return shots.map { Batch(id: $0.id, phone: false, shots: [$0], receivedAt: receivedAt) }
  }
  func restore(_ records: [([Incoming], Bool, Date?)]) {
    let active = Set(all.map { $0.file.url })
    for (items, phone, receivedAt) in records {
      let valid = items.filter { !active.contains($0.file.url) && $0.file.current }
      groups.append(contentsOf: makeGroups(valid, phone: phone, receivedAt: receivedAt))
    }
    trim()
  }
  private func trim() {
    var kept = 0
    groups = groups.prefix { batch in
      let keep = kept == 0 || kept + batch.shots.count <= History.limit
      kept += batch.shots.count
      return keep
    }.map { $0 }
    validateExpansion()
    selected.formIntersection(all.map(\.id))
    updateRangePreview()
  }
  func receive(_ items: [Incoming], phone: Bool, at now: Date = Date()) {
    // Intake delivers Mac captures individually. If several arrive together, the last wins.
    let arrivals = makeGroups(phone ? items : Array(items.reversed()), phone: phone, receivedAt: now)
    guard let newest = arrivals.first else { return }
    let replaced = Set(items.map { $0.file.url })
    let old = all.filter { replaced.contains($0.file.url) }
    if !old.isEmpty { dismiss(old) }
    if let previous = floating { sendToPill(previous, replacing: true) }
    withAnimation(flow) {
      hot = nil
      thumbsHidden = false
      groups.insert(contentsOf: arrivals, at: 0)
      trim()
      if host?.trayHidden != true { announce(newest) }
    }
    history?.save(groups)
    // Only live arrivals copy. Restored history and tutorial samples stay off the clipboard.
    if autoCopy { write(newest.shots, to: clipboard, automatic: true) }
  }
  @Published var groups: [Batch] = []
  @Published var mode = 0 {  // 0 compact, 2 Inbox
    didSet { if oldValue != mode { host?.syncDismissalMonitoring() } }
  }
  @Published var pressed: Int? = nil
  @Published var filter = 0 {
    didSet { if oldValue != filter { expandedBatchID = nil } }
  }
  @Published private(set) var expandedBatchID: Int?
  private func validateExpansion() {
    if let id = expandedBatchID, !groups.contains(where: { $0.id == id && $0.shots.count > 1 }) {
      expandedBatchID = nil
    }
  }
  func toggleBatch(_ id: Int) {
    guard mode == 2, lines.contains(where: { $0.id == id && $0.isBatch })
    else { return }
    hot = nil
    pressed = nil
    expandedBatchID = expandedBatchID == id ? nil : id
    // Folding a batch explicitly in the Inbox should also fold its sticky preview.
    if unfolded && expandedBatchID != latestID { unfolded = false }
  }
  @Published var choosing = false
  @Published var selected = Set<Int>()
  @Published var hot: Int? = nil {
    didSet { updateRangePreview() }
  }
  @Published var room: CGFloat = size.height
  @Published var side = TraySide.right
  // After the chosen delay the capsule closes down to its arrow. The Inbox keeps the images.
  @Published var thumbsHidden = false
  var resting: Bool { mode == 0 && (groups.isEmpty || thumbsHidden) }
  func hideThumbs() {
    withAnimation(reduced ? .easeOut(duration: 0.1) : .easeInOut(duration: 0.24)) {
      thumbsHidden = true
    }
  }
  var canvasHeight: CGFloat { max(size.height, StackGrid.heightLimit(room) + 116) }
  // Keep pointer hit testing in sync without redrawing every card on each scroll event.
  private var gridScrollY: CGFloat?
  func didScroll(_ y: CGFloat, batch: Batch) {
    guard unfolded, floating?.id == batch.id else { return }
    let oldCorner = grid(batch).closeCenter
    gridScrollY = y
    if oldCorner != grid(batch).closeCenter { objectWillChange.send() }
  }
  func grid(_ batch: Batch) -> StackGrid {
    StackGrid(count: batch.shots.count, card: stickyRect(batch), room: room, scrollY: gridScrollY, side: side)
  }
  var ack: Task<Void, Never>?

  weak var host: Controller?
  let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  var flow: Animation {
    reduced ? .easeOut(duration: 0.12) : .spring(duration: 0.37 * timeScale, bounce: 0.055)
  }
  var small: Animation {
    reduced ? .linear(duration: 0.10) : .spring(duration: 0.20 * timeScale, bounce: 0.025)
  }
  var all: [Shot] { groups.flatMap { $0.shots } }
  var chosen: [Shot] { all.filter { selected.contains($0.id) } }
  func ratio(_ shot: Shot) -> CGFloat {
    let s = shot.preview.size
    return s.width / s.height
  }
  func tileSize(_ shot: Shot, count: Int) -> CGSize {
    let r = ratio(shot)
    let limitW: CGFloat = shot.phone ? 92 : count > 1 ? InboxLayout.macWidth : (r > 2.2 ? 321 : 277)
    let limitH: CGFloat = shot.phone ? 181 : (r < 0.85 ? 209 : 177)
    let height = min(limitH, limitW / r)
    return CGSize(width: max(72, height * r), height: max(78, height))
  }
  // Keep the intake boundary for AirDrops even if two transfers arrive back to back.
  var lines: [Batch] {
    var result = [Batch]()
    for group in groups where filter == 0 || (filter == 2) == group.phone {
      if !group.phone, let last = result.last, !last.phone, last.shots.count == 1,
        ratio(group.shots[0]) <= 2.2, ratio(last.shots[0]) <= 2.2
      {
        result[result.count - 1].shots += group.shots
      } else {
        result.append(group)
      }
    }
    return result
  }
  struct Exit {
    let batch: Batch
    let start: CFTimeInterval
    let spread: Bool
    let duration: Double
  }
  @Published var departing: Exit?
  var arrivalTime: CFTimeInterval = 0
  private var cleanup: Task<Void, Never>?
  func sendToPill(_ b: Batch, replacing: Bool) {
    guard !alternative, !reduced, CACurrentMediaTime() - arrivalTime > 0.17 else { return }
    let duration = (replacing ? 0.165 : 0.21) * timeScale
    let transfer = Exit(
      batch: b, start: CACurrentMediaTime(), spread: b.id == spreadID, duration: duration)
    var transaction = Transaction(animation: nil)
    transaction.disablesAnimations = true
    withTransaction(transaction) { departing = transfer }
    cleanup?.cancel()
    cleanup = Task { @MainActor in
      try? await Task.sleep(for: .seconds(duration + 0.025))
      if !Task.isCancelled && departing?.batch.id == b.id { departing = nil }
    }
  }

  let fanStyle = 2
  // Arrivals, timeout and file removal can also close the stack.
  @Published var unfolded = false {
    didSet {
      if oldValue != unfolded && mode == 0 {
        if !unfolded && choosing { cancelSelection() }
        host?.syncDismissalMonitoring()
      }
    }
  }
  var hoverAfter: Double = 0
  var alternative: Bool { unfolded && (pending?.shots.count ?? 0) > 1 }
  func toggleSpread() {
    guard let b = floating, b.shots.count > 1 else { return }
    host?.closePreview()
    if !unfolded { gridScrollY = nil }
    let duration: Double = unfolded ? 0.255 : 0.31
    hoverAfter = CACurrentMediaTime() + (reduced ? 0 : duration * 0.63)
    withAnimation(reduced ? nil : .spring(duration: duration * timeScale, bounce: 0.032)) {
      hot = nil
      pressed = nil
      unfolded.toggle()
    }
  }
  @Published var latestID: Int?
  @Published var spreadID: Int?
  private var settle: Task<Void, Never>?
  private var tuck: Task<Void, Never>?
  var pending: Batch? {
    guard let first = groups.first, first.id == latestID else { return nil }
    return first
  }
  var floating: Batch? { mode == 0 ? pending : nil }
  func stickyRect(_ b: Batch) -> CGRect { cardRect(b, open: unfolded && b.id == latestID) }
  private func cardRect(_ b: Batch, open: Bool) -> CGRect {
    let dock = DockLayout.frame
    if b.shots.count > 1 {
      // Closed, the whole offset fan (15 points wide) centers on the capsule. Opened, it moves in
      // just enough to keep Collapse (32 points) on screen.
      let centered = dock.midX - 7.5 - 39.5
      let x = open ? min(centered, size.width - 2 - 32 - 79) : centered
      return side.place(CGRect(x: x, y: dock.minY - 22 - 172, width: 79, height: 172))
    }
    let r = ratio(b.shots[0])
    let h = min(149, 172 / r)
    let w = max(76, h * r)
    let height = max(76, h)
    let x = min(dock.midX - w / 2, dock.maxX - w)
    return side.place(CGRect(x: x, y: dock.minY - 14 - height, width: w, height: height))
  }
  func announce(_ b: Batch) {
    settle?.cancel()
    tuck?.cancel()
    hoverAfter = 0
    gridScrollY = nil
    unfolded = false
    arrivalTime = CACurrentMediaTime()
    latestID = b.id
    if b.shots.count > 1 {
      if reduced {
        spreadID = b.id
        return
      }
      settle = Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(Int(52 * timeScale)))
        guard !Task.isCancelled, latestID == b.id else { return }
        withAnimation(.spring(duration: 0.29 * timeScale, bounce: 0.09)) { spreadID = b.id }
      }
    }
  }
  func tuckAway(_ id: Int) {
    guard id == latestID else { return }
    if let current = floating { sendToPill(current, replacing: false) }
    withAnimation(reduced ? .easeOut(duration: 0.1) : .easeInOut(duration: 0.19)) {
      latestID = nil
      hot = nil
      pressed = nil
      unfolded = false
    }
  }
  func finishUse(_ shots: [Shot], confirm: Bool = false) {
    guard let b = pending, b.shots.allSatisfy({ s in shots.contains { $0.id == s.id } }) else {
      return
    }
    if !confirm || floating == nil {
      tuckAway(b.id)
      return
    }
    tuck?.cancel()
    tuck = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(290))
      if !Task.isCancelled { tuckAway(b.id) }
    }
  }
  func dropped(_ shots: [Shot], _ operation: NSDragOperation) {
    guard !operation.isEmpty else { return }
    finishUse(shots)
    if choosing && !selected.isEmpty && Set(shots.map(\.id)) == selected {
      withAnimation(small) { cancelSelection(); hot = nil }
    }
  }

  // Render and hit-test the same offset, including the gentle lift on hover.
  func stackPose(_ batch: Batch, _ index: Int) -> Pose {
    var pose = Pose(fanStyle, index, batch.shots.count)
    pose.x *= side.outward
    if !reduced && !unfolded && hot == batch.shots.first?.id {
      pose.x += CGFloat(index) * (fanStyle == 3 ? -3.25 : 3.25) * side.outward
    }
    return pose
  }
  func collapseRect(_ batch: Batch) -> CGRect {
    let r = cardRect(batch, open: true)
    // Keep the whole hit target outside the last screenshot's Copy control.
    return CGRect(x: side == .right ? r.maxX : r.minX - 32, y: r.midY - 16, width: 32, height: 32)
  }
  func overStack(_ batch: Batch, _ p: CGPoint) -> Bool {
    let r = stickyRect(batch)
    return batch.shots.indices.prefix(3).contains { i in
      let pose = stackPose(batch, i)
      let x = p.x - r.midX - pose.x
      let y = p.y - r.midY - pose.y
      return abs(x) < r.width * pose.scale / 2 + 2 && abs(y) < r.height * pose.scale / 2 + 2
    }
  }
  var stackBar: CGRect? {
    guard mode == 0, unfolded, choosing else { return nil }
    let dock = DockLayout.frame
    return side.place(CGRect(x: dock.minX - 296, y: dock.minY, width: 286, height: dock.height))
  }
  var dockFrame: CGRect {
    side.place(
      mode == 2
        ? DockLayout.collapseFrame : resting ? DockLayout.restFrame : DockLayout.frame)
  }
  func hit(_ p: CGPoint) -> Bool {
    if let bar = stackBar, Capsule().path(in: bar).contains(p) { return true }
    if Capsule().path(in: dockFrame).contains(p) { return true }
    if let b = floating {
      if alternative {
        return grid(b).contains(p) || collapseRect(b).contains(p)
      }
      let rect = stickyRect(b)
      if b.shots.count > 1 {
        if overStack(b, p) { return true }
      } else if rect.insetBy(dx: -2, dy: -2).contains(p) {
        return true
      }
    }
    if mode == 2 {
      return RoundedRectangle(cornerRadius: 26, style: .continuous).path(in: inboxFrame).contains(p)
    }
    return false
  }
  var panelHeight: CGFloat { min(470 + InboxLayout.footer, room - 110) }
  var inboxFrame: CGRect {
    side.place(CGRect(
      x: DockLayout.frame.maxX - 360, y: size.height - DockLayout.panelInset - panelHeight,
      width: 360, height: panelHeight))
  }
  func show(_ source: Int = 0) {
    host?.closePreview()
    withAnimation(flow) {
      filter = source
      if unfolded, let b = pending, source == 0 || (source == 2) == b.phone {
        expandedBatchID = b.id
      }
      mode = 2
      hot = nil
      cancelSelection()
    }
  }
  func fold(collapseStack: Bool = false) {
    host?.closePreview()
    withAnimation(flow) {
      if collapseStack {
        unfolded = false
      }
      mode = 0
      expandedBatchID = nil
      filter = 0
      hot = nil
      cancelSelection()
    }
  }
  func dismiss(_ items: [Shot]) {
    host?.closePreview()
    let gone = Set(items.map { $0.id })
    withAnimation(flow) {
      hot = nil
      groups = groups.compactMap { b in
        var g = b
        g.shots.removeAll { gone.contains($0.id) }
        return g.shots.isEmpty ? nil : g
      }
      validateExpansion()
      selected.subtract(gone)
      updateRangePreview()
      history?.save(groups)
      if pending == nil { latestID = nil }
      if (pending?.shots.count ?? 0) < 2 { unfolded = false }
      if lines.isEmpty { filter = 0 }
      if groups.isEmpty { fold() }
    }
  }
  private var anchor: Int?
  @Published var shiftHeld = false {
    didSet { updateRangePreview() }
  }
  private var rangePreview: Set<Int>?
  private func updateRangePreview() {
    // Resolve the range once per hover change, even in a long, expanded batch.
    rangePreview = shiftHeld && choosing ? hot.flatMap { range(to: $0) } : nil
  }
  private func range(to id: Int) -> Set<Int>? {
    guard let anchor, selected.contains(anchor) else { return nil }
    let order: [Shot]
    if mode == 0 {
      guard unfolded, let stack = floating else { return nil }
      order = stack.shots
    } else {
      order = lines.flatMap { row in
        let limit = row.id == expandedBatchID ? row.shots.count : (row.phone ? 6 : 2)
        return row.shots.prefix(limit)
      }
    }
    guard let a = order.firstIndex(where: { $0.id == anchor }),
      let b = order.firstIndex(where: { $0.id == id }) else { return nil }
    return Set(order[min(a, b)...max(a, b)].map(\.id))
  }
  func highlighted(_ shot: Shot) -> Bool {
    (rangePreview ?? selected).contains(shot.id)
  }
  func clearSelection() {
    selected = []
    anchor = nil
    rangePreview = nil
  }
  func cancelSelection() {
    choosing = false
    clearSelection()
  }
  func select(_ s: Shot, extending: Bool = false) {
    withAnimation(small) {
      choosing = true
      hot = nil
      if extending, let range = range(to: s.id) {
        selected = range
      } else if selected.insert(s.id).inserted {
        anchor = s.id
      } else {
        selected.remove(s.id)
        if anchor == s.id { anchor = chosen.last?.id }
      }
    }
  }
  func pick(_ s: Shot) {
    if choosing {
      select(s)
    } else {
      host?.show(s)
    }
  }

  var clipboard: NSPasteboard = .general
  @Published private(set) var autoCopiedIDs = [Int]()
  private var copyingAutomatically = false
  var autoCopy = false {
    didSet {
      if !autoCopy {
        if copyingAutomatically { copyTask?.cancel() }
        autoCopiedIDs = []
      }
    }
  }

  func copy(_ shots: [Shot], board: NSPasteboard? = nil) {
    guard !shots.isEmpty else { return }
    write(shots, to: board ?? clipboard, automatic: false)
  }

  private func write(_ shots: [Shot], to board: NSPasteboard, automatic: Bool) {
    let files = shots.map(\.file)
    let change = board.changeCount
    copyTask?.cancel()
    copyingAutomatically = automatic
    copyTask = Task {
      guard !Task.isCancelled else { return }
      let worker = Task.detached(priority: .userInitiated) { Transfer.prepare(files) }
      let result = await withTaskCancellationHandler {
        await worker.value
      } onCancel: {
        worker.cancel()
      }
      guard !Task.isCancelled else { return }
      guard let result, files.allSatisfy(\.current) else {
        warn("Original unavailable. Nothing copied.")
        return
      }
      guard board.changeCount == change else {
        // A newer copy from another app wins, even during a large AirDrop.
        if !automatic { warn("Clipboard changed. Copy again.") }
        return
      }
      guard Transfer.write(result, to: board, ifUnchanged: change) else {
        if !automatic || board.changeCount == change { warn("Couldn’t copy. Try again.") }
        return
      }
      // Automatic copies acknowledge the write without hiding the preview.
      if !automatic { finishUse(shots, confirm: true) }
      ack?.cancel()
      let ids = shots.map(\.id)
      withAnimation(small) {
        autoCopiedIDs = automatic ? ids : []
        copiedIDs = automatic ? [] : ids
      }
      ack = Task {
        try? await Task.sleep(for: .milliseconds(1050))
        guard !Task.isCancelled else { return }
        withAnimation(small) {
          copiedIDs = []
          autoCopiedIDs = []
        }
      }
    }
  }
}
