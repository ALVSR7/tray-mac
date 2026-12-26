import AppKit
import ImageIO

final class LabelProbe: NSObject, NSPasteboardItemDataProvider {
  var calls = 0
  func pasteboard(
    _ board: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType
  ) {
    calls += 1
    item.setData(Data("synthetic".utf8), forType: type)
  }
}

@main struct PhoneClipChecks {
  @MainActor static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    Task { @MainActor in
      do {
        try await check()
        exit(0)
      } catch { fatalError("\(error)") }
    }
    app.run()
  }

  static func sample(_ w: Int, _ h: Int, tag: String = "Screenshot", n: Int = 1) -> Data {
    let ctx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.displayP3)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(red: 0.1, green: CGFloat(n) / 45, blue: 0.83, alpha: 0.8)
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let bytes = NSMutableData()
    let dest = CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil)!
    let meta = [
      kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifUserComment as String: tag]
    ]
    CGImageDestinationAddImage(dest, ctx.makeImage()!, meta as CFDictionary)
    precondition(CGImageDestinationFinalize(dest))
    return bytes as Data
  }

  @MainActor static func check() async throws {
    let fm = FileManager.default
    let suite = "local.TrayClipChecks." + UUID().uuidString
    let root = fm.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    let prefs = UserDefaults(suiteName: suite)!
    let board = NSPasteboard.withUniqueName()
    let c = Controller()
    c.preferences = prefs
    prefs.set(true, forKey: Controller.didSetUp)
    c.model.clipboard = board
    c.model.autoCopy = true
    c.model.history = History(defaults: prefs)
    c.screen = NSScreen.main!
    c.tray = c.panel(size, Tray(m: c.model))
    c.tray.setFrameOrigin(CGPoint(x: -9000, y: -9000))
    c.started = true
    let cache = PhoneCache(directory: root.appendingPathComponent("private", isDirectory: true))
    let setup = c.phoneSetup
    setup.cache = cache
    defer {
      setup.stop()
      board.releaseGlobally()
      prefs.removePersistentDomain(forName: suite)
      try? fm.removeItem(at: root)
    }
    func put(
      _ data: Data, markers: [NSPasteboard.PasteboardType] = [PhoneClipboard.remote],
      separate: Bool = false
    ) {
      let first = NSPasteboardItem()
      for name in markers { first.setData(Data(), forType: name) }
      let image = separate ? NSPasteboardItem() : first
      if separate { first.setData(Data(), forType: PhoneClipboard.label) }
      image.setData(data, forType: .png)
      board.clearContents()
      precondition(board.writeObjects(separate ? [first, image] : [first]))
    }
    let shot = sample(1206, 2622)
    let photo = sample(1206, 2622, tag: "Photo")
    let second = sample(2532, 1170)
    precondition(!PhoneClipboard.screenshot(photo))
    precondition(!PhoneClipboard.screenshot(sample(1080, 1080)))
    precondition(!PhoneClipboard.screenshot(Data()))
    precondition(PhoneClipboard.screenshot(second))
    precondition(PhoneClipboard.screenshot(sample(750, 1334)))
    put(shot)
    let reader = PhoneClipboard(cache: cache, starting: board.changeCount)
    precondition(reader.poll(board) == nil)
    for markers in [
      [], [PhoneClipboard.remote, .fileURL],
      [PhoneClipboard.remote, .init("org.nspasteboard.ConcealedType")],
      [PhoneClipboard.remote, .init("org.nspasteboard.TransientType")],
    ] as [[NSPasteboard.PasteboardType]] {
      put(shot, markers: markers)
      precondition(reader.poll(board) == nil)
    }
    for markers in [
      [PhoneClipboard.remote], [PhoneClipboard.remote, .init("org.nspasteboard.ConcealedType")],
      [PhoneClipboard.remote, .fileURL], [],
    ] {
      let probe = LabelProbe()
      let item = NSPasteboardItem()
      for marker in markers { item.setData(Data(), forType: marker) }
      item.setDataProvider(probe, forTypes: [PhoneClipboard.label])
      board.clearContents()
      precondition(board.writeObjects([item]))
      let before = board.changeCount
      for _ in 0..<15 { precondition(reader.poll(board) == nil) }
      precondition(board.changeCount == before)
      precondition(probe.calls == (markers == [PhoneClipboard.remote] ? 1 : 0))
    }
    print("PASS label-only trigger once, no invented screenshot, local, file and concealed content skipped")
    put(photo)
    precondition(reader.poll(board) == nil)
    var files = [Original]()
    for n in 1...30 {
      let bytes = sample(750, 1334, n: n)
      put(bytes, separate: n % 2 == 0)
      let count = board.changeCount
      guard case .images(let batch, let gen) = reader.poll(board), batch.count == 1,
        let i = batch.first else {
        fatalError("missed sample \(n)")
      }
      precondition(count == gen && board.changeCount == gen && reader.poll(board) == nil)
      precondition(Transfer.object(i.file)?.bytes == bytes)
      files.append(i.file)
      put(bytes)
      precondition(reader.poll(board) == nil)
    }
    print(
      "PASS 30 simulated remote screenshots, split items, duplicates, sensitive/local items, photo rejection, exact original bytes"
    )
    func putBatch(_ pngs: [Data], blocked: Bool = false) {
      let items = pngs.enumerated().map { index, bytes in
        let item = NSPasteboardItem()
        item.setData(Data(), forType: PhoneClipboard.remote)
        item.setData(Data(), forType: PhoneClipboard.label)
        item.setData(bytes, forType: .png)
        if blocked && index == 1 { item.setData(Data(), forType: .fileURL) }
        return item
      }
      board.clearContents()
      precondition(board.writeObjects(items))
    }
    putBatch([shot, second], blocked: true)
    precondition(reader.poll(board) == nil)
    putBatch([shot, photo, second])
    let arrival = board.changeCount
    guard case .images(let pair, let gen) = reader.poll(board) else {
      fatalError("missing batch")
    }
    precondition(gen == arrival && arrival == board.changeCount && reader.poll(board) == nil)
    precondition(Transfer.prepare(pair.map(\.file))?.map(\.bytes) == [second, shot])
    putBatch([shot, photo, second])
    precondition(reader.poll(board) == nil)
    print("PASS one clipboard update, multiple PNGs, newest first, photos skipped, blocked items and repeat deliveries ignored")
    let symlink = root.appendingPathComponent("link")
    try fm.createSymbolicLink(at: symlink, withDestinationURL: cache.directory)
    let alias = PhoneCache(directory: symlink)
    precondition((try? alias.save(shot)) == nil)
    alias.clean(now: .now.addingTimeInterval(90000))
    precondition(files.allSatisfy(\.current))
    let unrelated = cache.directory.appendingPathComponent("iPhone-favorite.png")
    try shot.write(to: unrelated)
    let original = Original(unrelated)!
    setup.restore()
    precondition(!setup.enabled)
    if let path = ProcessInfo.processInfo.environment["TRAY_TEST_RENDER"] {
      let panel = c.panel(CGSize(width: 460, height: 560), PhoneSetupView(setup: setup))
      panel.setFrameOrigin(CGPoint(x: -8000, y: -8000))
      panel.orderFrontRegardless()
      try await Task.sleep(for: .milliseconds(400))
      let view = panel.contentView!
      view.layoutSubtreeIfNeeded()
      view.displayIfNeeded()
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: path).appendingPathComponent("setup.png"))
      panel.orderOut(nil)
    }
    setup.toggle(true)
    precondition(c.trayMenu().item(withTitle: "iPhone Screenshots…")?.state == .on)
    put(shot)
    let generation = board.changeCount
    try await Task.sleep(for: .milliseconds(600))
    precondition(c.model.all.count == 1 && c.model.autoCopiedIDs == c.model.all.map(\.id))
    precondition(board.changeCount == generation && board.data(forType: .png) == shot)
    precondition(c.model.floating != nil && setup.received)
    setup.toggle(false)
    put(second)
    try await Task.sleep(for: .milliseconds(260))
    precondition(c.model.all.count == 1)
    setup.toggle(true)
    try await Task.sleep(for: .milliseconds(240))
    precondition(c.model.all.count == 1)
    c.model.autoCopy = false
    put(second)
    try await Task.sleep(for: .milliseconds(500))
    precondition(c.model.all.count == 2 && c.model.history!.restore().count == 2)
    precondition(GrabView.dragItems(c.model.all, bounds: .zero).count == 2)
    precondition(Transfer.prepare(c.model.all.map(\.file))?.map(\.bytes) == [second, shot])
    let paced = ProcessInfo.processInfo.environment["TRAY_TEST_PACED"] == "1"
    let previewID = c.model.floating!.id
    for (index, gap) in [11660, 10790].enumerated() {
      if paced { try await Task.sleep(for: .milliseconds(gap - 500)) }
      let next = sample(1206, 2622, n: index + 7)
      put(next)
      let current = board.changeCount
      try await Task.sleep(for: .milliseconds(500))
      precondition(c.model.floating?.id == previewID && c.model.floating?.shots.count == index + 2)
      precondition(board.changeCount == current && board.data(forType: .png) == next)
    }
    let burst = (10...12).map { sample(1206, 2622, n: $0) }
    putBatch(burst)
    let batchGeneration = board.changeCount
    try await Task.sleep(for: .milliseconds(700))
    precondition(c.model.floating?.id == previewID && c.model.floating?.shots.count == 6)
    precondition(board.changeCount == batchGeneration && board.pasteboardItems?.count == 3)
    let latest = c.model.floating!.shots.prefix(3)
    precondition(Transfer.prepare(latest.map(\.file))?.map(\.bytes) == Array(burst.reversed()))
    setup.stop()
    print(
      "PASS real timer, toggle, no clipboard echo with Auto-Copy on or off, preview, drag and history"
    )
    cache.clean(now: .now.addingTimeInterval(86000))
    precondition(files.allSatisfy(\.current))
    cache.clean(now: .now.addingTimeInterval(87000))
    setup.removeExpired()
    precondition(c.model.all.isEmpty && files.allSatisfy { !$0.current } && original.current)
    try await checkVisibleStack(c, cache: cache)
    let recipe = try ClipShortcut.workflow()
    let flow =
      try PropertyListSerialization.propertyList(from: recipe, format: nil) as! [String: Any]
    let actions = flow["WFWorkflowActions"] as! [[String: Any]]
    precondition(
      actions.count == 1
        && actions[0]["WFWorkflowActionIdentifier"] as? String == "is.workflow.actions.setclipboard"
    )
    let parameters = actions[0]["WFWorkflowActionParameters"] as! [String: Any]
    precondition(parameters["WFLocalOnly"] as? Bool == false)
    let input = parameters["WFInput"] as! [String: Any]
    precondition((input["Value"] as? [String: String])?["Type"] == "ExtensionInput")
    if ProcessInfo.processInfo.environment["TRAY_CHECK_SIGNING"] == "1" {
      let signDir = root.appendingPathComponent("signed")
      try fm.createDirectory(at: signDir, withIntermediateDirectories: false)
      let signed = try ClipShortcut.signAndSave(in: signDir)
      let bytes = try Data(contentsOf: signDir.appendingPathComponent(signed))
      precondition(bytes.starts(with: Data("AEA1".utf8)))
      print("PASS signed test shortcut, temporary destination")
    }
    let name = try ClipShortcut.save(recipe, in: root)
    let other = try ClipShortcut.save(shot, in: root)
    precondition(
      name != other && (try? Data(contentsOf: root.appendingPathComponent(name))) == recipe)
    print(
      "PASS 24h expiration, symlink rejection, unrelated files preserved, one-action shortcut and no overwrite"
    )
  }

  @MainActor static func checkVisibleStack(_ c: Controller, cache: PhoneCache) async throws {
    let m = c.model
    m.host = c
    let shots = (1...11).map { sample(750, 1334, n: $0) }
    let input = try shots.map { try cache.save($0) }
    let start = Date()
    func arrive(_ index: Int, _ seconds: Double) {
      m.receiveClip([input[index]], stillCurrent: true, at: start.addingTimeInterval(seconds))
    }
    c.delay = .sixty
    arrive(0, 0)
    c.checkIdle(hovering: false, now: 100)
    precondition(c.idleDeadline?.time == 160)
    arrive(1, 11.66)
    precondition(c.idleDeadline == nil)
    c.checkIdle(hovering: false, now: 111.66)
    c.checkIdle(hovering: false, now: 160)
    precondition(m.floating?.shots.count == 2)
    m.toggleSpread()
    arrive(2, 61)
    precondition(m.unfolded && m.groups.count == 1 && m.floating?.shots.count == 3)
    precondition(m.history?.restore().first?.0.count == 3)
    let batch = m.groups[0]
    precondition(m.autoCopiedIDs == [batch.shots[0].id])
    precondition(GrabView.dragItems(batch.shots, bounds: .zero).count == 3)
    let copyBoard = NSPasteboard.withUniqueName()
    defer { copyBoard.releaseGlobally() }
    m.copy(batch.shots, board: copyBoard)
    try await Task.sleep(for: .milliseconds(500))
    precondition(copyBoard.pasteboardItems?.compactMap { $0.data(forType: .png) }
      == Array(shots.prefix(3).reversed()))
    precondition(m.floating == nil)
    arrive(3, 62)
    m.tuckAway(m.floating!.id)
    arrive(4, 63)
    c.checkIdle(hovering: false, now: 200)
    c.checkIdle(hovering: false, now: 261)
    precondition(m.floating == nil)
    arrive(5, 130)
    c.delay = .never
    c.checkIdle(hovering: false, now: 300)
    c.checkIdle(hovering: false, now: 670)
    arrive(6, 500)
    precondition(m.groups.map { $0.shots.count } == [2, 1, 1, 3])
    m.receive([input[7]], phone: true)
    arrive(8, 501)
    m.receive([input[9]], phone: false)
    arrive(10, 502)
    precondition(m.groups.map { $0.shots.count } == [1, 1, 1, 1, 2, 1, 1, 3])
    m.dropped(m.floating!.shots, .copy)
    precondition(m.floating == nil)
    m.dismiss(m.all)
    print("PASS visible stack, expansion, full-quality Copy All, drag, expiry, dismissal, Never, Mac and AirDrop boundaries")
  }
}
