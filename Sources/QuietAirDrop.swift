import AppKit
import Carbon
import os

// Finder may activate just before the directory change reaches Tray.
struct DropWindow {
  // Finder can take a second or more to come forward after the file lands.
  static let life = 5.0
  // The latest file, since a large batch lands one image at a time.
  var started: Double
  let existing: Set<Int>
  var files: Set<Original>
  // macOS can still set an image's dates after it lands, so go by its place, never its details.
  var landed: [URL] { files.map(\.url).filter { Original($0) != nil } }
  func candidates(_ visible: Set<Int>, at now: Double) -> Set<Int> {
    guard now >= started, now - started < Self.life else { return [] }
    return visible.subtracting(existing)
  }
}

// Use Finder's own window ID to close only a newly revealed selection. All paths
// travel as data, never as script source. A missing permission or mismatch is a no-op.
@MainActor final class QuietAirDrop: NSObject {
  private let workspace = NSWorkspace.shared
  private let finderID = "com.apple.finder"
  private var previous: NSRunningApplication?
  private var activated = -Double.infinity
  private var baseline: Set<Int>?
  private var pending: DropWindow?
  private var check: Task<Void, Never>?
  // Already back in the previous app, with this drop's window still to close.
  private var returned = false
  private(set) var allowed = false
  private var uptime: Double { ProcessInfo.processInfo.systemUptime }
  // Typing goes on while an image lands. Only a click means the window was wanted.
  private var sinceClick: Double {
    [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown]
      .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
      .min() ?? 0
  }

  func start() {
    guard !allowed else { return }
    allowed = true
    workspace.notificationCenter.addObserver(
      self, selector: #selector(changed), name: NSWorkspace.didActivateApplicationNotification,
      object: nil)
    remember()
    var error: NSDictionary?
    _ = Self.script?.compileAndReturnError(&error)
  }

  func stop() {
    allowed = false
    reset()
    workspace.notificationCenter.removeObserver(
      self, name: NSWorkspace.didActivateApplicationNotification, object: nil)
    previous = nil
    baseline = nil
    activated = -Double.infinity
  }

  private func windows(visibleOnly: Bool = false) -> Set<Int>? {
    guard
      let pid = NSRunningApplication.runningApplications(withBundleIdentifier: finderID)
        .first?.processIdentifier,
      let list = CGWindowListCopyWindowInfo(
        visibleOnly
          ? [.optionOnScreenOnly, .excludeDesktopElements] : [.optionAll, .excludeDesktopElements],
        kCGNullWindowID) as? [[String: Any]]
    else { return nil }
    return Set(
      list.compactMap { window in
        guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
          window[kCGWindowLayer as String] as? Int == 0
        else { return nil }
        return window[kCGWindowNumber as String] as? Int
      })
  }

  private func remember() {
    let app = workspace.frontmostApplication
    if app?.bundleIdentifier != finderID { previous = app }
    baseline = windows()
  }

  @objc private func changed(_ notification: Notification) {
    guard
      let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    else { return }
    if app.bundleIdentifier == finderID {
      activated = uptime
      if pending != nil { log("Finder came forward") }
      if returned { reset() }  // Opened by hand this time.
    } else {
      if activated.isFinite && !returned {
        baseline = windows()
        activated = -Double.infinity
        reset()
      }
      previous = app
    }
  }

  func reset() {
    check?.cancel()
    check = nil
    pending = nil
    returned = false
  }

  func arrived(_ files: Set<Original>, at time: Double) {
    guard allowed, !files.isEmpty, uptime - time < 1.2 else { return }
    if let batch = pending, time - batch.started < 1.2 {
      pending?.files.formUnion(files)
      pending?.started = time
      return
    }
    reset()
    // When the user is already working in Finder, protect all current windows.
    let inFinder = workspace.frontmostApplication?.bundleIdentifier == finderID
    let prior = inFinder && time - activated > 0.3 ? windows() : baseline
    guard let prior else { return }
    pending = DropWindow(started: time, existing: prior, files: files)
    log("landed")
    check = Task { [weak self] in
      while let self, !Task.isCancelled, let batch = self.pending,
        self.uptime - batch.started < DropWindow.life
      {
        if self.attempt(batch) { break }
        // Look often at first, then ease off.
        try? await Task.sleep(for: .milliseconds(self.uptime - batch.started < 0.4 ? 30 : 60))
      }
      guard !Task.isCancelled, let self else { return }
      if self.returned {
        self.baseline = self.windows()
        self.activated = -Double.infinity
      }
      self.reset()
    }
  }

  // A click from just before Finder came forward, or later, means the window was wanted. Earlier
  // clicks belong to whatever else was going on.
  private func clicked(_ batch: DropWindow) -> Bool {
    guard activated.isFinite else { return false }
    let from = activated >= batch.started - 0.3 ? activated - 0.25 : batch.started
    return uptime - sinceClick >= from
  }

  // True once there is nothing more to do for this drop.
  private func attempt(_ batch: DropWindow) -> Bool {
    let inFront = workspace.frontmostApplication?.bundleIdentifier == finderID
    guard inFront || returned, let visible = windows(visibleOnly: true) else { return false }
    if !returned && clicked(batch) {
      log("a click kept the window")
      return true
    }
    let fresh = batch.candidates(visible, at: uptime)
    // AirDrop sometimes brings an existing Downloads window forward. In that
    // case restore the previous app, but never close or hide the existing window.
    let switched = activated >= batch.started - 0.3 && activated < batch.started + DropWindow.life
    guard !fresh.isEmpty
      || (inFront && switched && uptime - batch.started > 0.3 && !visible.isEmpty)
    else { return false }
    let files = batch.landed
    guard let script = Self.script, let first = files.first else { return false }
    let args = NSAppleEventDescriptor.list()
    args.insert(
      Self.list(fresh.map { NSAppleEventDescriptor(int32: Int32(truncatingIfNeeded: $0)) }), at: 1)
    args.insert(
      NSAppleEventDescriptor(string: first.deletingLastPathComponent().path + "/"), at: 2)
    args.insert(Self.list(files.map { NSAppleEventDescriptor(string: $0.path) }), at: 3)
    args.insert(
      Self.list(
        batch.existing.map { NSAppleEventDescriptor(int32: Int32(truncatingIfNeeded: $0)) }), at: 4)
    args.insert(NSAppleEventDescriptor(boolean: !returned), at: 5)
    let call = NSAppleEventDescriptor(
      eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASSubroutineEvent),
      targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
      transactionID: AETransactionID(kAnyTransactionID))
    call.setParam(
      NSAppleEventDescriptor(string: "quietdrop"), forKeyword: AEKeyword(keyASSubroutineName))
    call.setParam(args, forKeyword: AEKeyword(keyDirectObject))
    var error: NSDictionary?
    let outcome = script.executeAppleEvent(call, error: &error).int32Value
    let code = (error?[NSAppleScript.errorNumber] as? Int) ?? 0
    if code != 0 { log("Finder answered with error \(code)") }
    if code == -1743 { return true }  // No permission. Anything else is worth another try.
    if code == 0 && (outcome == 1 || outcome == 2) {
      log(outcome == 1 ? "closed the new window" : "left the older window alone")
      if inFront && switched { goBack() }
      return true
    }
    // Finder can be busy, most of all while it draws previews of videos. Go back without waiting
    // for it, then keep trying to close the window from there. A modifier that was just used
    // means the switch was made by hand.
    let modifier = CGEventSource.secondsSinceLastEventType(
      .combinedSessionState, eventType: .flagsChanged)
    if inFront, switched, uptime - activated > 0.45, modifier > uptime - activated + 0.5 {
      log("went back before the window was closed")
      returned = true
      goBack()
    }
    return false
  }

  private func goBack() {
    guard let app = previous, !app.isTerminated else { return }
    let left = uptime
    app.activate(options: [])
    // macOS can ignore that request from an app in the background. Opening the app is honored.
    Task {
      try? await Task.sleep(for: .milliseconds(180))
      guard uptime - sinceClick < left, let url = app.bundleURL,
        workspace.frontmostApplication?.bundleIdentifier == finderID
      else { return }
      log("asked again to go back")
      let how = NSWorkspace.OpenConfiguration()
      how.addsToRecentItems = false
      _ = try? await workspace.openApplication(at: url, configuration: how)
    }
  }

  // Kept by macOS for a few days. Never names a file.
  private func log(_ message: String) {
    let since = pending.map { String(format: "%.2f", uptime - $0.started) } ?? "-"
    Self.logger.notice("AirDrop +\(since, privacy: .public)s: \(message, privacy: .public)")
  }
  private static let logger = Logger(subsystem: "local.zach.ScreenshotTray", category: "airdrop")

  private static func list(_ values: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
    let list = NSAppleEventDescriptor.list()
    for value in values { list.insert(value, at: 0) }
    return list
  }

  static let script = NSAppleScript(
    source: """
      on quietdrop(freshIDs, directoryPath, filenames, oldIDs, needsFront)
        with timeout of 1 second
          tell application "Finder"
            if needsFront and not frontmost then return 0
            if (count of Finder windows) is 0 then return 0
            set wid to id of front Finder window
            -- Finder may know the front window before WindowServer lists it. Retry unknown IDs.
            if freshIDs does not contain wid and oldIDs does not contain wid then return 0
            if (POSIX path of ((target of front Finder window) as alias)) is not directoryPath then return 0
            set picked to selection as alias list
            if (count of picked) is 0 then return 0
            considering case
              repeat with pickedFile in picked
                if filenames does not contain (POSIX path of pickedFile) then return 0
              end repeat
            end considering
            if (needsFront and not frontmost) or (id of front Finder window) is not wid then return 0
            if (selection as alias list) is not picked then return 0
            if oldIDs contains wid then return 2
            if freshIDs does not contain wid then return 0
            close Finder window id wid
            return 1
          end tell
        end timeout
      end quietdrop
      """)
}
