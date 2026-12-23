import AppKit
import ScreenCaptureKit

// Launched only by the separate welcome test bundle. Never use live folders,
// send Finder events or put synthetic events in the system event stream.
@main struct WelcomeChecks {
  @MainActor static func main() throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let c = Controller()
    let mode = CommandLine.arguments[1]
    let fm = FileManager.default
    let suite = "local.TrayWelcomeTests." + UUID().uuidString
    let preferences = UserDefaults(suiteName: suite)!
    c.preferences = preferences
    let home = fm.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
    try fm.createDirectory(at: home, withIntermediateDirectories: true)
    let downloads = home.appendingPathComponent("Downloads", isDirectory: true)
    let shared = mode == "shared" || mode == "sharedDenied"
    let desktop = shared ? downloads : home.appendingPathComponent(
      mode == "sameName" ? "Other/Downloads" : "Desktop", isDirectory: true)
    c.folders = Folders(mac: desktop, downloads: downloads)
    if mode != "both" && !shared { try fm.createDirectory(at: desktop, withIntermediateDirectories: true) }
    if !["both", "retry", "partial", "sharedDenied", "sameName"].contains(mode) {
      try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
    }
    var checks: [Bool] = []
    c.mockFinderPermission = { prompt in
      checks.append(prompt)
      return mode == "denied" ? -1743 : 0
    }
    if mode == "upgrade" {
      preferences.set(0, forKey: "finderAutomationStatus")
      preferences.set(123, forKey: "watcherPID")
      preferences.set(0, forKey: PreviewDelay.key)
      preferences.set("Glacier", forKey: TrayTheme.key)
      preferences.set(true, forKey: "trayHidden")
    }
    app.delegate = c
    Task { @MainActor in
      @MainActor func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
      @MainActor func until(_ name: String, _ condition: () -> Bool) async {
        for _ in 0..<300 {
          if condition() { return }
          await pause(20)
        }
        fatalError("Timeout: \(name) \(String(describing:c.welcome?.phase))")
      }
      @MainActor func capture(_ name: String) async throws {
        guard let folder = ProcessInfo.processInfo.environment["TRAY_TEST_RENDER"],
          let w = c.welcomeWindow
        else { return }
        let content = try await SCShareableContent.currentProcess
        guard let own = content.windows.first(where: { $0.windowID == w.windowNumber }) else {
          fatalError("Missing test window")
        }
        let config = SCStreamConfiguration()
        config.width = Int(w.frame.width)
        config.height = Int(w.frame.height)
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(
          contentFilter: SCContentFilter(desktopIndependentWindow: own), configuration: config)
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
      }
      @MainActor func click(_ x: CGFloat, _ y: CGFloat) {
        let w = c.welcomeWindow!
        for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let event = NSEvent.mouseEvent(
            with: t, location: NSPoint(x: x, y: y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
          w.sendEvent(event)
        }
      }
      @MainActor func run() async throws {
        await pause(320)
        if mode == "upgrade" {
          await until("restore without prompting") { c.quiet.allowed }
          precondition(checks == [false])
          precondition(c.welcome == nil && c.started && c.trayHidden && !c.tray.isVisible)
          precondition(c.model.theme == .glacier && c.delay == .never)
          c.replayWelcome()
          await until("hidden replay") { c.welcome?.phase == .batch }
          c.finishWelcome()
          precondition(checks == [false])
          precondition(
            !c.tray.isVisible && c.trayHidden && c.delay == .never && c.model.theme == .glacier)
          return
        }
        precondition(c.welcome?.phase == .intro && !c.started && c.intake == nil)
        precondition(c.welcome?.folders.locations.count == (shared ? 1 : 2))
        precondition(c.welcome?.cardHeight == (shared ? 354 : 398))
        precondition(checks.isEmpty && !c.quiet.allowed)
        precondition(c.welcomeWindow?.isVisible == true && !c.tray.isVisible)
        precondition(c.welcome?.phones.count == 3 && c.welcome?.mac != nil)
        precondition(c.item.menu?.item(withTitle: "Set Up Tray…") != nil)
        if mode == "later" {
          c.finishWelcome()
          precondition(c.needsSetup && !c.started && c.intake == nil && !c.tray.isVisible)
          c.presentWelcome()
          precondition(c.welcome?.phase == .intro)
        }
        if mode == "full" || mode == "shared" {
          try await capture(shared ? "shared" : "welcome")
          click(204, shared ? 119 : 97)
        } else {
          c.setUpFolders()
        }
        if ["retry", "both", "partial", "sharedDenied", "sameName"].contains(mode) {
          await until("denied") { c.welcome?.phase == .blocked }
          precondition(c.blocked.count == (mode == "both" ? 2 : 1))
          try await capture(mode)
          if mode == "sameName" {
            precondition(c.blocked == [downloads] && !c.blocked.contains(desktop))
            precondition(c.folders.label(for: desktop) != c.folders.label(for: downloads))
          }
          if mode == "both" || mode == "sharedDenied" {
            c.finishWelcome()
            precondition(c.intake == nil && !c.started && c.needsSetup)
            c.presentWelcome()
          }
          if mode == "partial" {
            c.playWelcome(replay: false)
          } else {
            for d in [desktop, downloads] {
              try fm.createDirectory(at: d, withIntermediateDirectories: true)
            }
            c.setUpFolders()
          }
        }
        await until("ready") { c.welcome?.playing == true }
        let t = ProcessInfo.processInfo.systemUptime
        let tour = c.welcome!
        precondition(c.delay == .sixty && c.model.all.isEmpty)
        if mode == "full" {
          let phases: [(WelcomeTour.Phase, Int)] = [
            (.flight, 265), (.batch, 510), (.copy, 365), (.copied, 225), (.capsule, 350),
            (.open, 660), (.grab, 310), (.drag, 315), (.drop, 470), (.settings, 425),
            (.glacier, 660), (.timing, 880),
          ]
          for (phase, delay) in phases {
            await until("phase \(phase)") { tour.phase == phase }
            print(phase, ProcessInfo.processInfo.systemUptime - t)
            await pause(delay)
            try await capture(String(describing: phase))
            precondition(
              c.model.all.isEmpty && c.model.copiedIDs.isEmpty && c.model.theme == .standard)
            if phase == .copied { precondition(tour.samples.copiedIDs.count == 3) }
            if phase == .open {
              precondition(tour.samples.mode == 2 && tour.samples.all.count == 4)
            }
            if phase == .glacier { precondition(tour.samples.theme == .glacier) }
          }
          await until("complete") { c.welcome == nil }
          let elapsed = ProcessInfo.processInfo.systemUptime - t
          print("Duration", elapsed)
          precondition(elapsed > 14.5 && elapsed < 19)
          precondition(c.tray.isVisible && c.welcomeWindow == nil && c.model.all.isEmpty)
          precondition(c.item.menu?.item(withTitle: "Replay Tutorial") != nil && !c.needsSetup)
          precondition(History(defaults: preferences).restore().isEmpty)
          c.replayWelcome()
          await until("replay") { c.welcome?.phase == .batch }
          click(54, 41)
          await until("skip button") { c.welcome == nil }
        } else if mode == "escape" || mode == "interrupt" {
          await until("skip sample") { tour.phase == .batch }
          let w = c.welcomeWindow!
          let key = mode == "escape"
          let event =
            key
            ? NSEvent.keyEvent(
              with: .keyDown, location: .zero, modifierFlags: [],
              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
              context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
              isARepeat: false, keyCode: 53)
            : NSEvent.mouseEvent(
              with: .leftMouseDown, location: CGPoint(x: w.frame.width - 73, y: 181),
              modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
              windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            )
          app.sendEvent(event!)
          await until("skip event") { c.welcome == nil }
          precondition(c.tray.isVisible && c.model.all.isEmpty && !c.needsSetup)
        } else if mode == "capture" || mode == "drop" {
          await until("showing samples") { tour.phase == .batch }
          let count = mode == "drop" ? 3 : 1
          for i in 0..<count {
            let url =
              count == 1
              ? desktop.appendingPathComponent("Screenshot test.jpg")
              : downloads.appendingPathComponent("IMG_100\(i).jpg")
            try fm.copyItem(at: tour.phones[i].file.url, to: url)
          }
          await until("live capture") { c.welcome == nil && c.model.all.count == count }
          precondition(c.model.groups.count == 1 && c.model.floating?.shots.count == count)
          precondition(c.model.groups.first?.phone == (count == 3))
          precondition(History(defaults: preferences).restore().first?.0.count == count)
          precondition(c.tray.isVisible, "Live tray hidden after interruption")
          let expected = (count == 1 ? desktop : downloads).resolvingSymlinksInPath().path
          for shot in c.model.all {
            let folder = shot.file.url.deletingLastPathComponent().resolvingSymlinksInPath().path
            precondition(folder == expected, "Wrong folder: \(folder) vs \(expected)")
            print("Source verified", shot.file.url.lastPathComponent)
          }
        } else {
          await until("batch") { tour.phase == .batch }
          c.finishWelcome()
          precondition(c.welcome == nil && c.tray.isVisible && !c.needsSetup)
        }
        let new = Controller()
        new.preferences = preferences
        precondition(!new.needsSetup)
        precondition(checks.isEmpty && !c.quiet.allowed)
        precondition(c.trayMenu().item(withTitle: Controller.dismissTitle)?.state == .off)
        new.mockFinderPermission = c.mockFinderPermission
        new.restoreFinderPreference()
        precondition(new.finderCheck == nil && checks.isEmpty)
        if mode == "finder" || mode == "denied" {
          c.toggleFinder()
          c.toggleFinder() // Don't prompt twice while a request is pending.
          await until("permission response") { c.finderCheck == nil }
          let granted = mode == "finder"
          precondition(checks == [true] && c.quiet.allowed == granted)
          precondition(c.trayMenu().item(withTitle: Controller.dismissTitle)?.state == (granted ? .on : .off))
          precondition(c.started && c.intake != nil)
          new.item = c.item
          new.restoreFinderPreference()
          await until("second launch") { new.finderCheck == nil }
          precondition(new.quiet.allowed == granted)
          if granted {
            precondition(checks == [true, false])
            new.toggleFinder()
            precondition(!new.quiet.allowed)
            new.restoreFinderPreference()
            precondition(new.finderCheck == nil && checks == [true, false])
          } else { precondition(checks == [true]) }
        }
      }
      var result: Int32 = 0
      do {
        try await run()
        print("PASS welcome", mode)
      } catch {
        print("FAIL", error)
        result = 1
      }
      c.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
      preferences.removePersistentDomain(forName: suite)
      try? fm.removeItem(at: home)
      exit(result)
    }
    withExtendedLifetime(c) { app.run() }
  }
}
