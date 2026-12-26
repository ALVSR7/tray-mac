import AppKit
import SwiftUI

struct Peek: View {
  let image: NSImage
  var close: () -> Void
  var body: some View {
    Image(nsImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 14))
      .padding(6)
      .glassEffect(.regular, in: .rect(cornerRadius: 20))
      .overlay(alignment: .topLeading) {
        SymbolButton(icon: "xmark", label: "Close preview", act: close).padding(14)
      }
      .onTapGesture(perform: close)
  }
}
// An arrival must never take focus. Only an explicitly opened Inbox or stack can receive Escape.
final class TrayPanel: NSPanel {
  #if TESTS
    private(set) var hides = 0
    override func orderOut(_ sender: Any?) {
      hides += 1
      super.orderOut(sender)
    }
  #endif
  var acceptsKeys = false
  override var canBecomeKey: Bool { acceptsKeys }
  var lostFocus: (() -> Void)?
  // The canvas is taller than what shows of it. macOS would push the whole window, capsule included,
  // down from the menu bar.
  override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
  override func resignKey() {
    super.resignKey()
    // Window focus can change without a mouse event reaching the global monitor.
    lostFocus?()
  }
}

@MainActor final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let updates = TrayUpdates()
  var preferences = UserDefaults.standard
  var welcome: WelcomeTour?
  var welcomeWindow: TrayPanel?
  var folders = Folders.standard
  var started = false
  var finderCheck: Task<Void, Never>?
  #if TESTS
    var mockFinderPermission: (Bool) -> OSStatus = { _ in fatalError("Unexpected Finder check") }
  #endif
  private(set) lazy var trayHidden = preferences.bool(forKey: "trayHidden")
  lazy var delay = PreviewDelay.read(preferences)
  var idleDeadline: (id: Int, time: CFTimeInterval)?
  var menuOpen = false
  let model = Model()
  var tray: NSPanel!, preview: NSPanel?
  var screen: NSScreen!
  lazy var position = TrayPosition.read(preferences)
  var glide: CADisplayLink?
  var resumes = false
  private var releasedAt: Double?
  var grip: (pointer: CGPoint, window: CGPoint, slack: CGFloat, time: Double)?
  var glidePath = (from: CGPoint.zero, to: CGPoint.zero, start: 0.0)
  var timer: Timer?
  private var dismissalMonitors = [Any]()
  var item: NSStatusItem!
  let quiet = QuietAirDrop()
  var phoneWindow: TrayPanel?
  lazy var phoneSetup = PhoneSetup(owner: self)
  var intake: Intake?
  var blocked = Set<URL>()
  var generation = 0
  var peekTask: Task<Void, Never>?
  func panel<V: View>(_ s: CGSize, _ view: V) -> TrayPanel {
    let w = TrayPanel(
      contentRect: CGRect(origin: .zero, size: s), styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    w.backgroundColor = .clear
    w.isOpaque = false
    w.hasShadow = false
    w.hidesOnDeactivate = false
    w.isReleasedWhenClosed = false
    w.level = .floating
    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    let hosted = NSHostingView(rootView: view)
    hosted.sizingOptions = []
    w.contentView = hosted
    return w
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    model.theme = TrayTheme.read(preferences)
    model.movable = preferences.object(forKey: TrayPosition.dragKey) as? Bool ?? true
    model.autoCopy = preferences.bool(forKey: Self.autoCopyKey)
    model.host = self
    screen = NSScreen.main ?? NSScreen.screens[0]
    tray = panel(size, Tray(m: model))
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.image = NSImage(
      systemSymbolName: "rectangle.stack", accessibilityDescription: "Tray")
    item.menu = trayMenu()
    NotificationCenter.default.addObserver(
      self, selector: #selector(adjust), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    adjust()
    timer = Timer.scheduledTimer(withTimeInterval: 1 / 40.0, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.track() }
    }
    if needsSetup { presentWelcome() } else { beginWatching() }
  }
  func beginWatching() {
    if started {
      restart()
      return
    }
    started = true
    phoneSetup.restore()
    let history = History(defaults: preferences)
    model.history = history
    if welcome == nil { restoreFinderPreference() }
    restart()
    Task {
      let records = await Task.detached(priority: .utility) { history.restore() }.value
      model.restore(records)
      if blocked.isEmpty { history.save(model.groups) }
    }
  }
  @objc func restart() {
    #if !TESTS
      folders = .standard
    #endif
    quiet.reset()
    intake?.stop()
    blocked = []
    generation += 1
    let id = generation
    item.button?.title = ""
    item.menu = trayMenu()
    let listener = Intake(
      folders: folders,
      unavailable: { [weak self] url in
        DispatchQueue.main.async {
          guard let self, self.generation == id else { return }
          self.blocked.insert(url)
          self.item.button?.title = "!"
          self.item.menu = self.trayMenu()
          if self.welcome == nil {
            self.model.warn("Allow access to \(url.lastPathComponent) in Privacy & Security")
          } else if self.welcome?.playing == true {
            self.finishWelcome()
          }
        }
      },
      removed: { [weak self] gone in
        DispatchQueue.main.async {
          guard let self, self.generation == id else { return }
          let missing = Set(gone)
          let items = self.model.all.filter { missing.contains($0.file) }
          if !items.isEmpty { self.model.dismiss(items) }
        }
      },
      receivedDrop: { [weak self] files, time in
        DispatchQueue.main.async {
          guard let self, self.generation == id else { return }
          self.quiet.arrived(files, at: time)
        }
      },
      deliver: { [weak self] items, phone in
        DispatchQueue.main.async {
          guard let self, self.generation == id else { return }
          if self.welcome?.playing == true { self.finishWelcome() }
          self.model.receive(items, phone: phone)
          self.track()
        }
      })
    intake = listener
    listener.start { [weak self] in
      DispatchQueue.main.async {
        guard let self, self.generation == id else { return }
        self.item.button?.toolTip =
          self.blocked.isEmpty
          ? "Tray · Watching screenshots and AirDrops" : "Tray · Check folder access"
        self.preferences.set(self.blocked.map(self.folders.label).sorted(), forKey: "unavailableFolders")
        self.preferences.set(Int(ProcessInfo.processInfo.processIdentifier), forKey: "watcherPID")
        self.foldersChecked()
      }
    }
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    updates.installing ? .terminateCancel : .terminateNow
  }
  func applicationWillTerminate(_ notification: Notification) {
    welcome?.cancel()
    welcomeWindow?.orderOut(nil)
    finderCheck?.cancel()
    phoneSetup.stop()
    quiet.stop()
    intake?.stop()
    stopDismissalMonitoring()
  }

  func syncDismissalMonitoring() {
    idleDeadline = nil
    guard !trayHidden, model.mode == 2 || model.unfolded else {
      stopDismissalMonitoring()
      return
    }
    guard let panel = tray as? TrayPanel else { return }
    panel.lostFocus = { [weak self] in self?.collapseExpandedView() }
    panel.acceptsKeys = true
    panel.makeKeyAndOrderFront(nil)
    guard dismissalMonitors.isEmpty else { return }

    // A mouse-down elsewhere is observed after routing. Never replay or consume it.
    // Releasing a drag outside produces a mouse-up, which must not collapse either view.
    let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    #if !TESTS
      if let global = NSEvent.addGlobalMonitorForEvents(
        matching: clicks,
        handler: { [weak self] _ in
          self?.collapseExpandedView()
        })
      {
        dismissalMonitors.append(global)
      }
    #endif
    if let local = NSEvent.addLocalMonitorForEvents(
      matching: clicks.union(.keyDown),
      handler: { [weak self] event in
        guard let self else { return event }
        if event.type == .keyDown {
          guard event.window === self.tray, !GrabView.dragging, !self.menuOpen else { return event }
          let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
          if self.model.choosing {
            if flags == .command && event.charactersIgnoringModifiers == "c"
              && !self.model.selected.isEmpty {
              if !event.isARepeat { self.model.copy(self.model.chosen) }
              return nil
            }
            if event.keyCode == 53 && flags.isEmpty {
              withAnimation(self.model.small) { self.model.cancelSelection() }
              return nil
            }
          }
          guard event.keyCode == 53, flags.isEmpty else { return event }
          return self.collapseExpandedView() ? nil : event
        }
        if let preview = self.preview, event.window === preview { return event }
        if event.window === self.tray {
          let p = event.locationInWindow
          if self.model.hit(CGPoint(x: p.x, y: size.height - p.y)) { return event }
        }
        self.collapseExpandedView()
        return event
      })
    {
      dismissalMonitors.append(local)
    }
  }

  @discardableResult
  func collapseExpandedView() -> Bool {
    guard !GrabView.dragging, !menuOpen else { return false }
    if model.mode == 2 {
      model.fold(collapseStack: true)
    } else if model.unfolded, model.floating != nil {
      model.toggleSpread()
    } else {
      return false
    }
    return true
  }

  func stopDismissalMonitoring() {
    dismissalMonitors.forEach { NSEvent.removeMonitor($0) }
    dismissalMonitors.removeAll()
    guard let panel = tray as? TrayPanel else { return }
    panel.lostFocus = nil
    panel.acceptsKeys = false
    guard panel.isKeyWindow && panel.isVisible && !trayHidden else { return }
    // A direct resignKey() can leave NSApp.keyWindow pointing at the tray. Let AppKit
    // end nonactivating focus on a transparent, noninteractive panel instead of
    // ordering the visible glass surface out and back in.
    let release = focusReleasePanel
    release.setFrameOrigin(panel.frame.origin)
    release.makeKeyAndOrderFront(nil)
    release.orderOut(nil)
  }

  private lazy var focusReleasePanel: TrayPanel = {
    let panel = TrayPanel(
      contentRect: CGRect(x: 0, y: 0, width: 1, height: 1),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.acceptsKeys = true
    panel.ignoresMouseEvents = true
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.animationBehavior = .none
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    return panel
  }()
  @objc func end() { NSApp.terminate(nil) }
  @objc func toggleTrayVisibility() {
    trayHidden.toggle()
    preferences.set(trayHidden, forKey: "trayHidden")
    idleDeadline = nil
    if trayHidden {
      model.fold(collapseStack: true)
      model.latestID = nil
      model.departing = nil
      model.pressed = nil
      stopDismissalMonitoring()
      tray.orderOut(nil)
    } else {
      track()
      tray.orderFrontRegardless()
    }
    item?.menu = trayMenu()
  }
  @objc func inbox() {
    if trayHidden { toggleTrayVisibility() }
    model.show()
    tray.orderFrontRegardless()
  }
  @objc func move() {
    let a = NSScreen.screens
    guard a.count > 1 else { return }
    position.display = a[((a.firstIndex(of: screen) ?? 0) + 1) % a.count].trayID
    savePosition()
    adjust()
  }
  @objc func adjust() {
    // Displays can change while the capsule is in hand. It finds its place when it is put down.
    guard !model.moving else { return }
    closePreview()
    findScreen(among: NSScreen.screens)
    if welcome != nil { placeWelcome() }
    placePhoneSetup()
    placeTray()
    if !trayHidden && welcome == nil && !needsSetup {
      track()
      tray.orderFrontRegardless()
    }
  }
  func track() {
    // An alert can swallow the release. If none comes, put the capsule down where it is.
    if let held = CapsuleDrag.Handle.held, NSEvent.pressedMouseButtons & 1 == 0 {
      let since = releasedAt ?? CACurrentMediaTime()
      releasedAt = since
      if CACurrentMediaTime() - since > 0.25 { held.letGo() }
    } else {
      releasedAt = nil
    }
    guard !trayHidden, welcome == nil, started else { return }
    let mouse = NSEvent.mouseLocation
    let p = tray.convertPoint(fromScreen: mouse)
    let point = CGPoint(x: p.x, y: size.height - p.y)
    let hit = model.hit(point)
    checkIdle(hovering: hit || model.moving)
    let shift = model.choosing && NSEvent.modifierFlags.contains(.shift)
    if model.shiftHeld != shift { model.shiftHeld = shift }
    if NSEvent.pressedMouseButtons == 0 {
      if tray.ignoresMouseEvents != (!hit) { tray.ignoresMouseEvents = (!hit) }
      if let b = model.floating, !model.unfolded {
        // Track the stack as one surface so crossing the exposed edges keeps Copy visible.
        let inside =
          (b.shots.count > 1 ? model.overStack(b, point) : model.stickyRect(b).contains(point))
          && CACurrentMediaTime() >= model.hoverAfter
        let hovered = inside ? b.shots.first?.id : nil
        if hovered != model.hot { withAnimation(model.small) { model.hot = hovered } }
      } else if !hit && model.hot != nil {
        withAnimation(model.small) { model.hot = nil }
      }
    }
  }
  func closePreview() {
    peekTask?.cancel()
    preview?.orderOut(nil)
    preview = nil
  }
  func show(_ shot: Shot) {
    guard !trayHidden else { return }
    closePreview()
    let file = shot.file
    let f = screen.visibleFrame
    let limit = Int(max(f.height, f.width) * screen.backingScaleFactor)
    peekTask = Task { [self] in
      let large = await Task.detached(priority: .userInitiated) { file.thumbnail(limit: limit) }
        .value
      guard !Task.isCancelled else { return }
      guard let large else {
        model.warn("Original unavailable")
        return
      }
      let im = NSImage(cgImage: large, size: .zero)
      let k = min(0.8 * f.height / im.size.height, 0.58 * f.width / im.size.width, 1)
      let s = CGSize(width: im.size.width * k + 12, height: im.size.height * k + 12)
      let w = panel(s, Peek(image: im) { [weak self] in self?.closePreview() })
      w.setFrameOrigin(CGPoint(x: f.midX - s.width / 2, y: f.midY - s.height / 2))
      w.hasShadow = true
      w.orderFrontRegardless()
      preview = w
    }
  }
}
#if !TESTS
  @main struct Launch {
    @MainActor static func main() {
      let app = NSApplication.shared
      let delegate = Controller()
      app.setActivationPolicy(.accessory)
      app.delegate = delegate
      withExtendedLifetime(delegate) { app.run() }
    }
  }
#endif
