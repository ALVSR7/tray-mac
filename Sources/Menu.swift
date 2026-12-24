import AppKit
import Carbon
import QuartzCore

enum PreviewDelay: Int, CaseIterable {
  case ten = 10
  case thirty = 30
  case sixty = 60
  case never = 0
  static let key = "stickyPreviewDelay"
  static let defaultDelay: PreviewDelay = .sixty
  static func read(_ preferences: UserDefaults) -> PreviewDelay {
    guard let seconds = preferences.object(forKey: key) as? Int else { return defaultDelay }
    return PreviewDelay(rawValue: seconds) ?? defaultDelay
  }
  var title: String {
    let label = self == .never ? "Never" : "\(rawValue) Seconds"
    return self == Self.defaultDelay ? label + " (Default)" : label
  }
}

final class ActionItem: NSMenuItem {
  private let run: () -> Void
  let danger: Bool
  init(_ title: String, danger: Bool = false, run: @escaping () -> Void) {
    self.run = run
    self.danger = danger
    super.init(title: title, action: #selector(fire), keyEquivalent: "")
    target = self
    tint(highlighted: false)
  }
  required init(coder: NSCoder) { fatalError("Not used") }
  @objc private func fire() { run() }
  // Red at rest, the system's highlighted text color on the blue row. Always recolor, never
  // clear: an open menu draws an empty row when a styled title is set back to nil.
  func tint(highlighted: Bool) {
    guard danger else { return }
    attributedTitle = NSAttributedString(
      string: title,
      attributes: [
        .foregroundColor: highlighted ? NSColor.selectedMenuItemTextColor : .systemRed,
        .font: NSFont.menuFont(ofSize: 0),
      ])
  }
}

extension Controller {
  func imageMenu(_ shots: [Shot]) -> NSMenu? {
    guard let first = shots.first else { return nil }
    let count = shots.count
    let images = count == 1 ? "" : " \(count) Images"
    let menu = NSMenu()
    menu.delegate = self
    menu.autoenablesItems = false
    if count == 1 { menu.addItem(ActionItem("Open") { [weak self] in self?.show(first) }) }
    menu.addItem(ActionItem("Copy" + images) { [weak self] in self?.model.copy(shots) })
    menu.addItem(
      ActionItem("Show in Finder") { [weak self] in
        let urls = shots.filter(\.file.current).map(\.file.url)
        if urls.isEmpty { self?.model.warn("Original unavailable") } else { self?.reveal(urls) }
      })
    menu.addItem(.separator())
    menu.addItem(
      ActionItem("Remove" + images + " from Tray") { [weak self] in self?.model.remove(shots) })
    menu.addItem(
      ActionItem("Move" + images + " to Trash", danger: true) { [weak self] in
        self?.model.trash(shots)
      })
    return menu
  }
  func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
    for case let row as ActionItem in menu.items { row.tint(highlighted: row === item) }
  }
  func trayMenu() -> NSMenu {
    let root = NSMenu()
    root.delegate = self
    defer {
      root.addItem(.separator())
      root.addItem(withTitle: "Check for Updates…", action: #selector(TrayUpdates.check),
                   keyEquivalent: "").target = updates
      root.addItem(withTitle: "Quit Tray", action: #selector(end), keyEquivalent: "").target = self
    }
    if needsSetup {
      let setup = root.addItem(withTitle: "Set Up Tray…", action: #selector(presentWelcome), keyEquivalent: "")
      setup.target = self
      return root
    }
    for folder in blocked.map(folders.label).sorted() {
      root.addItem(withTitle: "No access to " + folder, action: nil, keyEquivalent: "")
    }
    let visibility = root.addItem(
      withTitle: trayHidden ? "Show Tray" : "Hide Tray",
      action: #selector(toggleTrayVisibility), keyEquivalent: "")
    visibility.target = self
    visibility.toolTip = "Screenshots and AirDrops still collect in the Inbox while hidden."
    let themes = NSMenu(title: "Theme")
    for theme in TrayTheme.allCases {
      let choice = themes.addItem(
        withTitle: theme.rawValue, action: #selector(changeTheme(_:)), keyEquivalent: "")
      choice.target = self
      choice.representedObject = theme
      choice.state = theme == model.theme ? .on : .off
    }
    root.addItem(withTitle: themes.title, action: nil, keyEquivalent: "").submenu = themes
    let submenu = NSMenu(title: "Hide Preview After")
    for option in PreviewDelay.allCases {
      let choice = submenu.addItem(
        withTitle: option.title, action: #selector(changeDelay(_:)), keyEquivalent: "")
      choice.tag = option.rawValue
      choice.target = self
      choice.state = option == delay ? .on : .off
    }
    let parent = root.addItem(withTitle: submenu.title, action: nil, keyEquivalent: "")
    parent.submenu = submenu
    parent.toolTip = "Hidden previews stay in the Inbox."
    let copy = root.addItem(
      withTitle: "Auto-Copy", action: #selector(toggleAutoCopy(_:)), keyEquivalent: "")
    copy.target = self
    copy.state = model.autoCopy ? .on : .off
    copy.toolTip = "Copy only the latest Mac screenshot or the whole AirDrop batch, even when Tray is hidden."
    let finder = root.addItem(
      withTitle: Self.dismissTitle, action: #selector(toggleFinder), keyEquivalent: "")
    finder.target = self
    finder.state = quiet.allowed ? .on : .off
    finder.toolTip = "Close only a new Downloads window showing the AirDrop. Requires Finder access."
    root.addItem(.separator())
    for (name, act) in [
      ("Open Inbox", #selector(inbox)), ("Check Folders Again", #selector(restart)),
      ("Replay Tutorial", #selector(replayWelcome)),
      ("Move to next display", #selector(move)),
    ] {
      let i = root.addItem(withTitle: name, action: act, keyEquivalent: "")
      i.target = self
    }
    return root
  }
  static let dismissTitle = "Close Downloads After AirDrop"
  static let dismissKey = "closeDownloadsAfterAirDrop"

  func restoreFinderPreference() {
    // Earlier betas stored only the result of the Finder permission request.
    let previous = preferences.object(forKey: "finderAutomationStatus") as? Int
    let optedIn = preferences.object(forKey: Self.dismissKey) as? Bool
    if optedIn ?? (previous == 0) { checkFinderAccess(prompt: false) }
  }

  @objc func toggleFinder() {
    guard finderCheck == nil else { return }
    if quiet.allowed {
      quiet.stop()
      preferences.set(false, forKey: Self.dismissKey)
      item.menu?.item(withTitle: Self.dismissTitle)?.state = .off
    } else {
      checkFinderAccess(prompt: true)
    }
  }

  private func checkFinderAccess(prompt: Bool) {
    guard finderCheck == nil else { return }
    finderCheck = Task { [weak self] in
      #if TESTS
        let result = self?.mockFinderPermission(prompt) ?? -1
      #else
        let result = await Task.detached {
          let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
          return AEDeterminePermissionToAutomateTarget(
            finder.aeDesc, typeWildCard, typeWildCard, prompt)
        }.value
      #endif
      guard let self, !Task.isCancelled else { return }
      self.finderCheck = nil
      self.preferences.set(Int(result), forKey: "finderAutomationStatus")
      if result == noErr {
        self.quiet.start()
        self.preferences.set(true, forKey: Self.dismissKey)
        self.item.menu?.item(withTitle: Self.dismissTitle)?.state = .on
      } else if prompt {
        self.preferences.set(false, forKey: Self.dismissKey)
        #if !TESTS
        let alert = NSAlert()
        alert.messageText = "Finder access is off"
        alert.informativeText = "To close Downloads after an AirDrop, allow Tray to control Finder in System Settings → Privacy & Security → Automation, then turn this option on again. You can still collect, copy and drag images."
        alert.runModal()
        #endif
      }
    }
  }
  @objc func changeTheme(_ sender: NSMenuItem) {
    guard let theme = sender.representedObject as? TrayTheme else { return }
    model.theme = theme
    preferences.set(theme.rawValue, forKey: TrayTheme.key)
    sender.menu?.items.forEach { $0.state = $0 === sender ? .on : .off }
  }
  static let autoCopyKey = "autoCopy"
  @objc func toggleAutoCopy(_ sender: NSMenuItem) {
    model.autoCopy.toggle()
    preferences.set(model.autoCopy, forKey: Self.autoCopyKey)
    sender.state = model.autoCopy ? .on : .off
  }
  @objc func changeDelay(_ sender: NSMenuItem) {
    guard let choice = PreviewDelay(rawValue: sender.tag) else { return }
    delay = choice
    preferences.set(choice.rawValue, forKey: PreviewDelay.key)
    sender.menu?.items.forEach { $0.state = $0.tag == choice.rawValue ? .on : .off }
    idleDeadline = nil
  }
  func menuWillOpen(_ menu: NSMenu) {
    menuOpen = true
    #if TESTS
      menuOpened?(menu)
    #endif
    if welcome?.playing == true { finishWelcome() }
    idleDeadline = nil
  }
  func menuDidClose(_ menu: NSMenu) {
    menuOpen = false
    idleDeadline = nil
  }

  // One monotonic deadline, checked by the existing pointer tracker.
  // A completed interaction or replacement always gets a fresh interval.
  func checkIdle(hovering: Bool, now: CFTimeInterval = CACurrentMediaTime()) {
    guard delay != .never, let batch = model.floating, !model.unfolded,
      !hovering, !menuOpen, !GrabView.dragging, model.pressed == nil,
      preview == nil
    else {
      idleDeadline = nil
      return
    }
    guard let due = idleDeadline, due.id == batch.id else {
      idleDeadline = (batch.id, now + Double(delay.rawValue))
      return
    }
    if now >= due.time {
      idleDeadline = nil
      model.tuckAway(batch.id)
    }
  }
}
