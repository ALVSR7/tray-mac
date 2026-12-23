import AppKit

// One-time bridge for installs that predate Check for Updates.
// Compiled separately by the source installer. Never shipped inside Tray.app.
@main @MainActor enum Upgrade {
  struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
  }

  struct Copy: Equatable {
    let inode: UInt64
    let version: String
    let build: Int

    init(_ app: URL) throws {
      let fm = FileManager.default
      let plist = app.appendingPathComponent("Contents/Info.plist")
      let executable = app.appendingPathComponent("Contents/MacOS/Tray")
      guard app.lastPathComponent == "Tray.app",
        let attr = try? fm.attributesOfItem(atPath: app.path),
        attr[.type] as? FileAttributeType == .typeDirectory,
        let id = attr[.systemFileNumber] as? NSNumber,
        let bytes = try? Data(contentsOf: plist),
        let info = try? PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String:Any],
        info["CFBundleIdentifier"] as? String == UpdatePackage.identifier,
        info["CFBundleExecutable"] as? String == "Tray",
        info["CFBundlePackageType"] as? String == "APPL",
        let version = info["CFBundleShortVersionString"] as? String,
        let number = info["CFBundleVersion"] as? String, let build = Int(number), build > 0,
        executable.resolvingSymlinksInPath().path == app.deletingLastPathComponent()
          .resolvingSymlinksInPath().appendingPathComponent("Tray.app/Contents/MacOS/Tray").path,
        fm.isExecutableFile(atPath: executable.path)
      else { throw Failure("Couldn’t identify a valid Tray installation at \(app.path).") }
      inode = id.uint64Value
      self.version = version
      self.build = build
    }
  }

  static func target() throws -> URL {
    let fm = FileManager.default
    let override = ProcessInfo.processInfo.environment["TRAY_INSTALL_DIR"]
    let folders = override.flatMap { $0.isEmpty ? nil : [URL(fileURLWithPath: $0)] }
      ?? [fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
          URL(fileURLWithPath: "/Applications")]
    let apps = folders.map { $0.appendingPathComponent("Tray.app") }
      .filter { fm.fileExists(atPath: $0.path) }
    guard let app = apps.first else {
      throw Failure("Couldn’t find Tray in Applications. Use the install command for a new copy.")
    }
    guard apps.count == 1 else {
      throw Failure("Found Tray in both Applications folders. Move the unused copy aside and try again.")
    }
    return app
  }

  static func running(_ app: URL) throws -> NSRunningApplication? {
    let instances = NSRunningApplication.runningApplications(withBundleIdentifier: UpdatePackage.identifier)
      .filter { !$0.isTerminated }
    guard let found = instances.first else { return nil }
    guard instances.count == 1, found.bundleURL?.resolvingSymlinksInPath().path ==
      app.resolvingSymlinksInPath().path else {
      throw Failure("Another copy of Tray is running. Quit that copy and try again.")
    }
    return found
  }

  static func upgrade(_ built: URL) async throws {
    let app = try target()
    let old = try Copy(app), new = try Copy(built)
    guard new.build > old.build,
      try UpdatePackage.components(old.version).lexicographicallyPrecedes(UpdatePackage.components(new.version))
    else {
      print("Tray \(old.version) is already installed. Choose Check for Updates… in the menu bar.")
      return
    }

    // Stage beside the installed app so the swap is atomic even when /tmp is on another volume.
    let fm = FileManager.default
    let folder = app.deletingLastPathComponent().appendingPathComponent(".tray-backup-\(UUID().uuidString)")
    let backup = folder.appendingPathComponent("Tray.app")
    try fm.createDirectory(at: folder, withIntermediateDirectories: false,
                           attributes: [.posixPermissions: 0o700])
    var keep = false
    defer { if !keep { try? fm.removeItem(at: folder) } }
    try fm.copyItem(at: built, to: backup)
    let staged = try Copy(backup)
    let verify = Process()
    verify.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    verify.arguments = ["--verify", "--deep", "--strict", backup.path]
    try verify.run()
    verify.waitUntilExit()
    guard verify.terminationStatus == 0, try Copy(app) == old else {
      throw Failure("Verification failed or Tray changed while building. Please retry.")
    }

    let previous = try running(app)
    if let previous {
      print("Closing Tray \(old.version)…")
      guard previous.terminate() else { throw Failure("Tray couldn’t quit. Please try again.") }
      for _ in 0..<100 where !previous.isTerminated {
        try await Task.sleep(for: .milliseconds(100))
      }
      guard previous.isTerminated else { throw Failure("Tray is still busy. Please try again.") }
    }
    guard try running(app) == nil, try Copy(app) == old, try Copy(backup) == staged else {
      throw Failure("Tray changed during the update. Please try again.")
    }
    guard renamex_np(app.path, backup.path, UInt32(RENAME_SWAP)) == 0 else {
      if previous != nil { _ = await UpdateInstall.relaunch(app) }
      throw Failure("Couldn’t replace Tray. The original is still in Applications.")
    }
    keep = true
    print("Backup: \(backup.path)")
    guard await UpdateInstall.relaunch(app) else {
      guard (try? Copy(app)) == staged, (try? Copy(backup)) == old,
        renamex_np(app.path, backup.path, UInt32(RENAME_SWAP)) == 0 else {
        throw Failure("Automatic recovery failed. Your original app is at \(backup.path).")
      }
      keep = false
      if previous != nil { _ = await UpdateInstall.relaunch(app) }
      throw Failure("The new version didn’t open. Restored Tray \(old.version).")
    }
    print("Tray \(new.version) is running. For future updates, choose Check for Updates… in the menu bar.")
  }

  static func main() {
    let application = NSApplication.shared
    application.setActivationPolicy(.prohibited)
    Task { @MainActor in
      do {
        guard CommandLine.arguments.count == 2 else { throw Failure("Use bash build.sh update.") }
        try await upgrade(URL(fileURLWithPath: CommandLine.arguments[1]))
        exit(0)
      } catch {
        print("Update stopped. \(error.localizedDescription)")
        exit(1)
      }
    }
    application.run()
  }
}
