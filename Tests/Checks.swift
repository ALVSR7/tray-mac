import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main struct Checks {
  static func fixture(_ url: URL, _ w: Int, _ h: Int, _ n: Int) throws -> Incoming {
    let context = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.displayP3)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(red: 0.1, green: CGFloat(n) / 12, blue: 0.83, alpha: 0.8)
    context.fill(CGRect(x: 0, y: 0, width: w, height: h))
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fillEllipse(in: CGRect(x: w / 4, y: h / 3, width: w / 2, height: w / 2))
    let type = UTType(filenameExtension: url.pathExtension)!
    let writer = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(
      writer, context.makeImage()!,
      [kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 144] as CFDictionary)
    precondition(CGImageDestinationFinalize(writer))
    let file = Original(url)!
    return Incoming(file: file, image: file.thumbnail()!)
  }
  @MainActor static func readBoard(_ name: String, _ paths: [String]) throws {
    precondition(name.hasPrefix("local.TrayChecks."))
    let board = NSPasteboard(name: .init(name))
    let entries = board.pasteboardItems ?? []
    precondition(entries.count == paths.count)
    let decoded = board.readObjects(forClasses: [NSImage.self]) as? [NSImage]
    precondition(decoded?.count == entries.count)
    for (i, entry) in entries.enumerated() {
      let expected = URL(fileURLWithPath: paths[i])
      let original = try Data(contentsOf: expected)
      let source = CGImageSourceCreateWithData(original as CFData, nil)!
      let type = CGImageSourceGetType(source)! as String
      precondition(entry.data(forType: .init(type)) == original)
      precondition(entry.string(forType: .fileURL) == expected.absoluteString)
      let png = entry.data(forType: .png)!
      let a = CGImageSourceCreateImageAtIndex(source, 0, nil)!
      let b = CGImageSourceCreateImageAtIndex(
        CGImageSourceCreateWithData(png as CFData, nil)!, 0, nil)!
      precondition(a.width == b.width && a.height == b.height)
      if expected.pathExtension == "png" {
        precondition(b.alphaInfo != .none && b.colorSpace?.name == CGColorSpace.displayP3)
      }
      print("PASS", type, a.width, a.height, "original bytes, image, file URL")
    }
  }
  @MainActor static func verify(_ board: NSPasteboard, _ shots: [Shot], filesOnly: Bool = false)
    throws
  {
    precondition(!shots.isEmpty)
    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    child.arguments =
      (filesOnly ? ["--files"] : []) + [board.name.rawValue] + shots.map { $0.file.url.path }
    try child.run()
    child.waitUntilExit()
    precondition(child.terminationStatus == 0)
  }
  @MainActor static func main() throws {
    if CommandLine.arguments.dropFirst().first == "--files" {
      let name = CommandLine.arguments[2]
      precondition(name.hasPrefix("local.TrayChecks."))
      let board = NSPasteboard(name: .init(name))
      let urls =
        board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        as! [URL]
      precondition(urls.map(\.path) == Array(CommandLine.arguments.dropFirst(3)))
      for url in urls {
        let data = try Data(contentsOf: url)
        precondition(CGImageSourceCreateWithData(data as CFData, nil) != nil)
      }
      print("PASS separate receiver opened", urls.count, "originals via drag writers")
      return
    }
    if CommandLine.arguments.count > 2 {
      try readBoard(CommandLine.arguments[1], Array(CommandLine.arguments.dropFirst(2)))
      return
    }
    precondition(CommandLine.arguments.count == 1)
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
      do { try await test() } catch { fatalError("\(error)") }
      exit(0)
    }
    app.run()
  }
  @MainActor static func test() async throws {
    let windowCheck = DropWindow(started: 10, existing: [42, 65], files: [])
    precondition(windowCheck.candidates([42, 65, 77], at: 10.1) == [77])
    precondition(windowCheck.candidates([42, 65], at: 10.1).isEmpty)
    precondition(windowCheck.candidates([77], at: 14.5) == [77], "Finder can be slow")
    precondition(windowCheck.candidates([77], at: 15.1).isEmpty)
    let photo = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".heic")
    try Data("photo".utf8).write(to: photo)
    let dated = DropWindow(started: 10, existing: [], files: [Original(photo)!])
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1e9)], ofItemAtPath: photo.path)
    precondition(dated.landed == [photo] && !dated.files.first!.current, "Lost a photo whose date was set late")
    try FileManager.default.removeItem(at: photo)
    precondition(dated.landed.isEmpty)
    var scriptError: NSDictionary?
    precondition(QuietAirDrop.script?.compileAndReturnError(&scriptError) == true, "Finder script did not compile")
    print("PASS Finder safeguards for existing windows, user interaction, expired drops and script compilation")
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let suite = "local.TrayChecks." + UUID().uuidString
    let board = NSPasteboard(name: .init(suite))
    let pref = UserDefaults(suiteName: suite)!
    defer {
      board.releaseGlobally()
      pref.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: root)
    }
    try await checkInbox(root: root, board: board, pref: pref)
    if ProcessInfo.processInfo.environment["TRAY_INBOX_ONLY"] == "1" { return }
    let mac = try fixture(root.appendingPathComponent("Screenshot – A.png"), 3456, 2234, 1)
    let phones = try (0..<8).map { i in
      try fixture(root.appendingPathComponent("IMG_\(1000+i).png"), 1206, 2622, i + 2)
    }
    let jpg = try fixture(root.appendingPathComponent("photo.jpg"), 2016, 1160, 6)
    let heic = try fixture(root.appendingPathComponent("IMG_1009.heic"), 1170, 2532, 8)
    let c = Controller()
    c.preferences = pref
    let m = c.model
    m.host = c
    c.screen = NSScreen.main!
    let win = c.panel(size, Tray(m: m))
    c.tray = win
    win.setFrameOrigin(CGPoint(x: -9000, y: -9000))
    win.orderFrontRegardless()
    func snap(_ name: String) async {
      try? await Task.sleep(for: .milliseconds(480))
      let v = win.contentView!
      v.layoutSubtreeIfNeeded()
      v.displayIfNeeded()
      let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
      v.cacheDisplay(in: v.bounds, to: rep)
      let out = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        .appendingPathComponent(name + ".png")
      try! rep.representation(using: .png, properties: [:])!.write(to: out)
    }
    let history = History(defaults: pref)
    m.history = history
    m.receive([mac], phone: false)
    try await Task.sleep(for: .milliseconds(350))
    m.hot = m.all.first!.id
    await snap("mac")
    let single = m.all
    m.copy(single, board: board)
    try await Task.sleep(for: .milliseconds(230))
    precondition(m.confirmed(single))
    try verify(board, single)
    m.receive(phones, phone: true)
    let group = m.groups[0].shots
    m.hot = group[0].id
    await snap("stack")
    precondition(m.pending?.shots.count == 8 && m.lines.map { $0.shots.count } == [8, 1])
    m.host = nil
    m.toggleSpread()
    m.hot = group[1].id
    await snap("open")

    m.show()
    m.choosing = true
    m.pick(group[0])
    m.pick(group[1])
    let menu = c.trayMenu()
    let themes = menu.item(withTitle: "Theme")!.submenu!
    let standard = themes.item(withTitle: "Default")!
    let glacier = themes.item(withTitle: "Glacier")!
    precondition(TrayTheme.read(pref) == .standard && standard.state == .on && glacier.state == .off)
    let selection = m.selected
    let expanded = m.expandedBatchID
    themes.performActionForItem(at: themes.index(of: glacier))
    precondition(m.theme == .glacier && TrayTheme.read(pref) == .glacier)
    precondition(standard.state == .off && glacier.state == .on)
    precondition(c.trayMenu().item(withTitle: "Theme")?.submenu?.item(withTitle: "Glacier")?.state == .on)
    precondition(m.mode == 2 && m.selected == selection && m.expandedBatchID == expanded)
    print("PASS Glacier menu selection, persistence, menu rebuild and intact Inbox selection")
    m.copy(m.chosen, board: board)
    try await Task.sleep(for: .milliseconds(200))
    precondition(m.confirmed(m.chosen))
    m.pick(group[1])
    m.pick(group[2])
    precondition(!m.confirmed(m.chosen))
    m.filter = 1
    m.pick(single[0])
    precondition(m.hidden == 2)
    await snap("mixed")
    m.copy(m.chosen, board: board)
    try await Task.sleep(for: .milliseconds(300))
    try verify(board, m.chosen)
    m.fold()
    themes.performActionForItem(at: themes.index(of: standard))
    precondition(m.theme == .standard && TrayTheme.read(pref) == .standard)
    precondition(standard.state == .on && glacier.state == .off)
    pref.set("unknown", forKey: TrayTheme.key)
    precondition(TrayTheme.read(pref) == .standard)
    pref.removeObject(forKey: TrayTheme.key)
    print("PASS return to Default, fallback for unknown theme")
    m.toggleSpread()
    let drag = GrabView.dragItems(group, bounds: CGRect(x: 0, y: 0, width: 79, height: 172))
    precondition(drag.count == 8)
    for (i, item) in drag.enumerated() {
      let url = item.item as! NSURL
      let actual = try Data(contentsOf: url as URL)
      let expected = try Data(contentsOf: group[i].file.url)
      precondition(actual == expected && url as URL == group[i].file.url)
    }
    board.clearContents()
    precondition(board.writeObjects(drag.map { $0.item as! NSURL }))
    try verify(board, group, filesOnly: true)
    m.dropped(group, [])
    precondition(m.pending != nil)
    m.dropped(group, .copy)
    precondition(m.pending == nil)
    print("PASS drag URLs, original bytes, cancel and completion, selection, hidden count")
    m.receive([jpg], phone: true)
    let copy = m.groups[0].shots + group + [Shot(heic, id: 999, phone: true)]
    precondition(Transfer.write(Transfer.prepare(copy.map(\.file))!, to: board))
    try verify(board, copy)
    // What a terminal pastes: every file, once, in order. One image alone carries no text.
    precondition(board.string(forType: .string) == Transfer.paths(copy.map(\.file.url)))
    precondition(Transfer.paths([URL(fileURLWithPath: "/a b/it's (1) & $x;é.png")]) == "/a\\ b/it\\'s\\ \\(1\\)\\ \\&\\ \\$x\\;é.png ")
    precondition(Transfer.write(Transfer.prepare([copy[0].file])!, to: board) && board.string(forType: .string) == nil)
    print("PASS a batch pastes into a terminal as its file paths")
    // Copied never waits for a big photo's PNG, and other apps still get a full-size one.
    for (n, name) in ["big.jpg", "big.heic"].enumerated() {
      let photo = Shot(try fixture(root.appendingPathComponent(name), 3840, 2160, 5), id: 1000 + n, phone: true)
      let start = CACurrentMediaTime()
      m.copy([photo], board: board)
      while !m.confirmed([photo]), CACurrentMediaTime() - start < 3 {
        try await Task.sleep(for: .milliseconds(2))
      }
      let took = Int((CACurrentMediaTime() - start) * 1000)
      precondition(took < 200, "\(name) took \(took) ms")
      try verify(board, [photo])
      print("PASS \(name) copied in \(took) ms")
    }
    let next = Model()
    next.restore(history.restore())
    precondition(next.all.map(\.file) == m.all.map(\.file))
    precondition(c.delay == .sixty && PreviewDelay.read(pref) == .sixty)
    let timerMenu = c.trayMenu().item(withTitle: "Hide Preview After")!.submenu!
    precondition(timerMenu.items.map(\.title) == ["10 Seconds", "30 Seconds", "60 Seconds (Default)", "Never"])
    precondition(timerMenu.items.filter { $0.state == .on }.map(\.tag) == [60])
    for option in PreviewDelay.allCases {
      pref.set(option.rawValue, forKey: PreviewDelay.key)
      precondition(PreviewDelay.read(pref) == option)
    }
    pref.set(-1, forKey: PreviewDelay.key)
    precondition(PreviewDelay.read(pref) == .sixty)
    pref.removeObject(forKey: PreviewDelay.key)
    print("PASS fresh 60-second default, menu label, saved delays and invalid value fallback")
    c.checkIdle(hovering: false, now: 1)
    c.checkIdle(hovering: true, now: 32)
    c.checkIdle(hovering: false, now: 34)
    c.checkIdle(hovering: false, now: 93.99)
    precondition(m.floating != nil)
    c.checkIdle(hovering: false, now: 94)
    precondition(m.floating == nil && m.all.count == 10)
    let change = board.changeCount
    m.copy(group, board: board)
    try Data("replaced".utf8).write(to: group[0].file.url, options: .atomic)
    try await Task.sleep(for: .milliseconds(300))
    precondition(board.changeCount == change && m.notice != nil)
    m.dismiss(single)
    precondition(mac.file.current && history.restore().flatMap { $0.0 }.count == 8)
    print("PASS history, idle timer, original replacement guard, safe dismissal")
    // Exercise dismissal with a user-selected delay as well as the default above.
    timerMenu.performActionForItem(at: timerMenu.indexOfItem(withTag: 30))
    precondition(c.delay == .thirty && PreviewDelay.read(pref) == .thirty)
    m.host = c
    await checkDismissal(c, phones: Array(phones.dropFirst()), mac: mac)
    m.notice = nil
    await snap("refolded")
    let hiddenShots = try (0..<6).map { i in
      try fixture(root.appendingPathComponent("hide-\(i).png"), 360, 780, i)
    }
    let initialCount = m.all.count
    precondition(c.trayMenu().item(withTitle: "Hide Tray")?.action == #selector(Controller.toggleTrayVisibility))
    m.receive(Array(hiddenShots.prefix(3)), phone: true)
    m.toggleSpread()
    c.toggleTrayVisibility()
    precondition(!win.isVisible && !win.canBecomeKey && !m.unfolded && m.mode == 0)
    precondition(c.trayMenu().item(withTitle: "Show Tray") != nil)
    let relaunched = Controller()
    relaunched.preferences = pref
    precondition(relaunched.trayHidden)
    c.adjust()
    m.receive([hiddenShots[3]], phone: false)
    m.receive(Array(hiddenShots.suffix(2)), phone: true)
    c.track()
    precondition(!win.isVisible && m.pending == nil && m.all.count == initialCount + 6)
    win.setFrameOrigin(CGPoint(x: -9000, y: -9000))
    c.toggleTrayVisibility()
    precondition(win.isVisible && !c.trayHidden && m.floating == nil)
    c.inbox()
    m.choosing = true
    m.pick(m.all[0])
    c.toggleTrayVisibility()
    precondition(!win.isVisible && m.mode == 0 && m.selected.isEmpty)
    c.inbox()
    precondition(win.isVisible && m.mode == 2 && !pref.bool(forKey: "trayHidden"))
    m.fold()
    print("PASS hide stack and Inbox, collect while hidden, display change, relaunch, Show Tray and Open Inbox")
    m.host = nil
    let batch = try (0..<16).map { i in
      try fixture(root.appendingPathComponent("grid_\(i).png"), 360, 780, i % 10)
    }
    for (count, height) in [
      (2, 800), (3, 800), (4, 800), (5, 800), (6, 800), (7, 800), (8, 800), (9, 800), (12, 1080),
      (16, 800),
    ] {
      m.room = CGFloat(height)
      win.setContentSize(CGSize(width: size.width, height: m.canvasHeight))
      m.receive(Array(batch.prefix(count)), phone: true)
      try await Task.sleep(for: .milliseconds(120))
      m.toggleSpread()
      let g = m.grid(m.floating!)
      precondition(g.rowCount == (count + 2) / 3)
      precondition((0..<g.rowCount).flatMap { g.indices(in: $0) } == Array(0..<count))
      precondition(g.bounds.height <= m.room * 0.70 && g.scrolls == (count == 16))
      precondition(g.offset(count - 1) == .zero && g.contains(g.closeCenter))
      if count > 3 && count % 3 != 0 && !g.scrolls {
        precondition(!g.contains(CGPoint(x: 161, y: g.bounds.minY + 70)))
      }
      m.hot = m.floating!.shots[count - 2].id
      await snap("grid-\(count)")
      if count == 16 {
        func tree(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(tree) }
        let views = tree(win.contentView!)
        let scrolls = views.compactMap { $0 as? NSScrollView }

        func targets() -> [Int] {
          tree(win.contentView!).compactMap { v -> Int? in
            guard let g = v as? GrabView, g.shots.count == 1, let shot = g.shots.first,
              !v.visibleRect.isEmpty
            else { return nil }
            let rect = v.convert(v.bounds, to: nil)
            guard rect.midY > 89, rect.midY < 649 else { return nil }
            return m.floating!.shots.firstIndex(where: { $0.id == shot.id })
          }
        }
        precondition(targets().contains(15) && !targets().contains(0))
        guard let scroll = scrolls.last else { fatalError("Missing vertical scrolling") }
        do {
          m.hot = nil
          scroll.contentView.scroll(to: .zero)
          scroll.reflectScrolledClipView(scroll.contentView)
          await snap("grid-top")
          let top = m.grid(m.floating!)
          print("Top", targets(), top.hiddenAbove, top.closeCenter)
          fflush(stdout)
          precondition(targets().contains(0) && !targets().contains(15))
          precondition(
            top.hiddenAbove < 2 && !top.contains(CGPoint(x: 161, y: top.bounds.minY + 100)))
          let first = m.floating!.shots[0]
          m.copy([first], board: board)
          try await Task.sleep(for: .milliseconds(240))
          try verify(board, [first])
          precondition(m.unfolded && m.floating?.shots.count == 16)
          m.toggleSpread()
          await snap("grid-closed")
          m.toggleSpread()
          await snap("grid-reopened")
          precondition(targets().contains(15) && !targets().contains(0))
          print("PASS scroll to oldest, copy original, collapse, reopen at newest")
        }
      }
      print("PASS grid", count, "shots", height, "screen")
    }
  }
}
