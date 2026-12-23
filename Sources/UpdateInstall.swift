import AppKit
import Foundation

// Keep the installed app in place through compilation, and swap two sibling-volume
// bundles atomically. The running app stays alive until the replacement has launched.
struct UpdateInstall {
  let app: URL
  let release: UpdatePackage
  let installedBuild: Int
  private let fm = FileManager.default

  private func run(_ path: String, _ args: [String], error: UpdateError) throws {
    try Task.checkCancellation()
    let task = Process()
    task.executableURL = URL(fileURLWithPath: path)
    task.arguments = args
    task.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                        "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory()]
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    do { try task.run() } catch _ { throw error }
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw error }
  }

  private func build(_ files: [String: Data], into stage: URL, app target: URL) throws {
    try run("/usr/bin/xcrun", ["--sdk", "macosx", "--find", "swiftc"], error: .tools)
    let contents = target.appendingPathComponent("Contents")
    let executable = contents.appendingPathComponent("MacOS/Tray")
    for dir in [executable.deletingLastPathComponent(), contents.appendingPathComponent("Resources/Tour"),
                stage.appendingPathComponent("Sources")] {
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    var sources = [String]()
    for (name, bytes) in files {
      let swift = name.hasPrefix("Sources/")
      let file = (swift ? stage : contents).appendingPathComponent(name)
      try bytes.write(to: file, options: .withoutOverwriting)
      if swift { sources.append(file.path) }
    }
    try run("/usr/bin/xcrun", ["--sdk", "macosx", "swiftc", "-target", "arm64-apple-macos26.0",
      "-swift-version", "5", "-parse-as-library", "-O", "-module-cache-path",
      stage.appendingPathComponent("cache").path] + sources.sorted() + ["-o", executable.path],
      error: .build)
    try run("/usr/bin/codesign", ["--force", "--sign", "-", target.path], error: .build)
    try run("/usr/bin/codesign", ["--verify", "--strict", "--deep", target.path], error: .build)
  }

  private func directoryID(_ url: URL) -> UInt64? {
    guard let attrs = try? fm.attributesOfItem(atPath: url.path),
      attrs[.type] as? FileAttributeType == .typeDirectory else { return nil }
    return (attrs[.systemFileNumber] as? NSNumber)?.uint64Value
  }

  private func identity() throws -> UInt64 {
    guard app.lastPathComponent == "Tray.app", let inode = directoryID(app),
      let info = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
      let plist = try? PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any],
      plist["CFBundleIdentifier"] as? String == UpdatePackage.identifier,
      let number = plist["CFBundleVersion"] as? String, let current = Int(number),
      current == installedBuild, current < release.build else { throw UpdateError.location }
    return inode
  }

  func install(_ data: Data, launch: @escaping @MainActor (URL) async -> Bool) async throws {
    let files = try release.files(data)
    let original = try identity()
    let stage = app.deletingLastPathComponent().appendingPathComponent(".tray-update-\(UUID().uuidString)")
    let candidate = stage.appendingPathComponent("Tray.app")
    do { try fm.createDirectory(at: stage, withIntermediateDirectories: false,
                                attributes: [.posixPermissions: 0o700]) }
    catch { throw UpdateError.location }
    var clean = true
    defer { if clean { try? fm.removeItem(at: stage) } }
    do { try build(files, into: stage, app: candidate) }
    catch let error as UpdateError { throw error }
    catch { throw UpdateError.build }
    try Task.checkCancellation()
    guard try identity() == original, let replacement = directoryID(candidate),
      renamex_np(app.path, candidate.path, UInt32(RENAME_SWAP)) == 0 else { throw UpdateError.location }
    // Never roll back over a different copy installed by someone else during launch.
    guard await launch(app) else {
      guard directoryID(app) == replacement, directoryID(candidate) == original,
        renamex_np(app.path, candidate.path, UInt32(RENAME_SWAP)) == 0 else {
        clean = false
        throw UpdateError.recovery(candidate)
      }
      throw UpdateError.launch
    }
  }

  @MainActor static func relaunch(_ url: URL) async -> Bool {
    let options = NSWorkspace.OpenConfiguration()
    options.createsNewApplicationInstance = true
    options.activates = false
    guard let new = try? await NSWorkspace.shared.openApplication(at: url, configuration: options),
      new.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return false }
    for _ in 0..<150 {
      if new.isTerminated { return false }
      if new.isFinishedLaunching {
        try? await Task.sleep(for: .milliseconds(500))
        return !new.isTerminated
      }
      try? await Task.sleep(for: .milliseconds(100))
    }
    new.terminate()
    return false
  }
}
