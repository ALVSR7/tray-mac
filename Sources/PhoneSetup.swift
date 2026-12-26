import SwiftUI

extension Controller {
  @objc func showPhoneSetup() {
    guard welcome == nil, started else { return }
    if phoneWindow == nil {
      closePreview()
      let w = panel(
        CGSize(width: 460, height: 560), PhoneSetupView(setup: phoneSetup))
      phoneWindow = w
      w.acceptsKeys = true
      w.animationBehavior = .none
      w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
      placePhoneSetup()
    }
    phoneSetup.open()
    phoneWindow?.makeKeyAndOrderFront(nil)
  }
  func placePhoneSetup() {
    guard let window = phoneWindow, let screen else { return }
    let frame = screen.visibleFrame
    window.setFrameOrigin(
      NSPoint(x: frame.midX - window.frame.width / 2, y: frame.midY - window.frame.height / 2))
  }
}

@MainActor final class PhoneSetup: ObservableObject {
  static let key = "showUniversalScreenshots"
  weak var owner: Controller?
  @Published private(set) var enabled = false
  @Published var issue: String?
  @Published var preparing = false
  @Published var shortcutPath: String?
  @Published var received = false
  private let queue = DispatchQueue(label: "Tray.clipboard", qos: .userInitiated)
  private var watcher: DispatchSourceTimer?
  private var maintenance: DispatchSourceTimer?
  private var revision = 0
  var cache = PhoneCache.standard
  init(owner: Controller) { self.owner = owner }

  func restore() {
    guard let owner else { return }
    #if TESTS
      guard cache.directory != PhoneCache.standard.directory else { return }
    #endif
    let cleanup = DispatchSource.makeTimerSource(queue: queue)
    let target = cache
    cleanup.schedule(deadline: .now(), repeating: .seconds(300), leeway: .seconds(10))
    cleanup.setEventHandler { [weak self] in
      target.clean()
      DispatchQueue.main.async { [weak self] in self?.removeExpired() }
    }
    maintenance = cleanup
    cleanup.resume()
    configure(owner.preferences.bool(forKey: Self.key))
  }

  func removeExpired() {
    guard let model = owner?.model else { return }
    let expired = model.all.filter {
      $0.file.url.deletingLastPathComponent().path == cache.directory.path && !$0.file.current
    }
    if !expired.isEmpty { model.dismiss(expired) }
  }
  func stop() {
    maintenance?.cancel()
    maintenance = nil
    revision += 1
    watcher?.cancel()
    watcher = nil
  }
  func toggle(_ on: Bool) {
    owner?.preferences.set(on, forKey: Self.key)
    configure(on)
  }
  private func configure(_ on: Bool) {
    revision += 1
    watcher?.cancel()
    watcher = nil
    owner?.model.endClipStack()
    enabled = on
    issue = nil
    owner?.item?.menu?.item(withTitle: "iPhone Screenshots…")?.state = on ? .on : .off
    guard on, let board = owner?.model.clipboard else { return }
    open()
    let token = revision
    let reader = PhoneClipboard(cache: cache, starting: board.changeCount)
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: .milliseconds(100), leeway: .milliseconds(12))
    timer.setEventHandler { [weak self] in
      autoreleasepool {
        guard let event = reader.poll(board) else { return }
        DispatchQueue.main.async { [weak self] in
          guard let self, let c = self.owner, token == self.revision, self.enabled else {
            if case .images(let items, _) = event {
              for item in items where item.file.current { unlink(item.file.url.path) }
            }
            return
          }
          switch event {
          case .denied:
            self.issue =
              "Allow paste access for Tray in System Settings, then take a new screenshot."
          case .storage:
            self.issue = "Tray couldn’t cache this screenshot. Check available storage."
          case .images(let items, let n):
            let stillCurrent = c.model.clipboard.changeCount == n
            if c.welcome?.playing == true { c.finishWelcome() }
            self.received = true
            self.issue = nil
            c.model.receiveClip(items, stillCurrent: stillCurrent)
            c.track()
            self.queue.async { [cache = self.cache] in cache.clean() }
          }
        }
      }
    }
    watcher = timer
    timer.resume()
  }
  func open() {
    if owner?.model.clipboard.accessBehavior == .alwaysDeny && enabled {
      issue = "Allow paste access for Tray in System Settings, then take a new screenshot."
    }
  }
  func close() {
    owner?.phoneWindow?.orderOut(nil)
    owner?.phoneWindow = nil
  }

  func prepare() {
    guard !preparing else { return }
    preparing = true
    shortcutPath = nil
    issue = nil
    Task {
      defer { preparing = false }
      do {
        let path = try await Task.detached { try ClipShortcut.export() }.value
        shortcutPath = path
      } catch {
        issue =
          "Couldn’t add Tray Clip to iCloud Drive. Check your connection and iCloud Drive for Shortcuts."
      }
    }
  }
}
