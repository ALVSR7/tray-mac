import AppKit
import Carbon

// Finder may activate just before the directory change reaches Tray.
struct DropWindow {
  let started: Double
  let existing: Set<Int>
  var files: Set<Original>
  func candidates(_ visible: Set<Int>, at now: Double, idle: Double) -> Set<Int> {
    guard now >= started, now - started < 1.2, idle > now - started else { return [] }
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
  private(set) var allowed = false
  private var uptime: Double { ProcessInfo.processInfo.systemUptime }
  private var idle: Double {
    [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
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
    } else {
      if activated.isFinite {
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
  }

  func arrived(_ files: Set<Original>, at time: Double) {
    guard allowed, !files.isEmpty, uptime - time < 1.2 else { return }
    if let batch = pending, time - batch.started < 1.2 {
      pending?.files.formUnion(files)
      return
    }
    reset()
    // When the user is already working in Finder, protect all current windows.
    let inFinder = workspace.frontmostApplication?.bundleIdentifier == finderID
    let prior = inFinder && time - activated > 0.3 ? windows() : baseline
    guard let prior else { return }
    pending = DropWindow(started: time, existing: prior, files: files)
    check = Task { [weak self] in
      for delay in [0, 18, 24, 32, 42, 54, 70, 90, 125, 170, 210, 260] {
        if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
        guard !Task.isCancelled, let self, let batch = self.pending else { return }
        if self.attempt(batch) { break }
      }
      if !Task.isCancelled { self?.pending = nil }
    }
  }

  private func attempt(_ batch: DropWindow) -> Bool {
    guard workspace.frontmostApplication?.bundleIdentifier == finderID,
      let visible = windows(visibleOnly: true)
    else { return false }
    let fresh = batch.candidates(visible, at: uptime, idle: idle)
    // AirDrop sometimes brings an existing Downloads window forward. In that
    // case restore the previous app, but never close or hide the existing window.
    let switched = activated >= batch.started - 0.3 && activated < batch.started + 1.2
    guard !fresh.isEmpty || (switched && uptime - batch.started > 0.3 && !visible.isEmpty) else {
      return false
    }
    let files = batch.files.filter { $0.current }
    guard let first = files.first, let script = Self.script else { return true }
    let args = NSAppleEventDescriptor.list()
    args.insert(
      Self.list(fresh.map { NSAppleEventDescriptor(int32: Int32(truncatingIfNeeded: $0)) }), at: 1)
    args.insert(
      NSAppleEventDescriptor(string: first.url.deletingLastPathComponent().path + "/"), at: 2)
    args.insert(Self.list(files.map { NSAppleEventDescriptor(string: $0.url.path) }), at: 3)
    args.insert(
      Self.list(
        batch.existing.map { NSAppleEventDescriptor(int32: Int32(truncatingIfNeeded: $0)) }), at: 4)
    let call = NSAppleEventDescriptor(
      eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASSubroutineEvent),
      targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
      transactionID: AETransactionID(kAnyTransactionID))
    call.setParam(
      NSAppleEventDescriptor(string: "quietdrop"), forKeyword: AEKeyword(keyASSubroutineName))
    call.setParam(args, forKeyword: AEKeyword(keyDirectObject))
    guard idle > uptime - batch.started, uptime - batch.started < 1.2 else { return true }
    var error: NSDictionary?
    let outcome = script.executeAppleEvent(call, error: &error).int32Value
    if let error {
      NSLog("Tray Finder check failed (%@)", error[NSAppleScript.errorNumber] as? NSNumber ?? 0)
      return true
    }
    guard outcome == 1 || outcome == 2 else { return false }
    NSLog(
      outcome == 1
        ? "Tray closed a new AirDrop window" : "Tray preserved an existing AirDrop window")
    if switched,
      idle > uptime - batch.started, workspace.frontmostApplication?.bundleIdentifier == finderID
    {
      previous?.activate(options: [])
    }
    return true
  }

  private static func list(_ values: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
    let list = NSAppleEventDescriptor.list()
    for value in values { list.insert(value, at: 0) }
    return list
  }

  static let script = NSAppleScript(
    source: """
      on quietdrop(freshIDs, directoryPath, filenames, oldIDs)
        with timeout of 1 second
          tell application "Finder"
            if not frontmost then return 0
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
            if not frontmost or (id of front Finder window) is not wid then return 0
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
