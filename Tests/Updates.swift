#if UPDATE_TESTS
import AppKit
import CryptoKit

@main enum UpdateChecks {
  @MainActor static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
      do { try await checks(); exit(0) }
      catch { print("Failed", error); exit(1) }
    }
    app.run()
  }

  static func reject(_ action: () async throws -> Void) async {
    do { try await action(); fatalError("Expected rejection") } catch {}
  }

  @MainActor static func checks() async throws {
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent("Tray Updates " + UUID().uuidString)
    try fm.createDirectory(at: base, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: base) }
    let controller = Controller()
    let menu = controller.trayMenu()
    let check = menu.item(withTitle: "Check for Updates…")!
    precondition(check.target === controller.updates && check.action == #selector(TrayUpdates.check))
    precondition(menu.index(of: check) == menu.numberOfItems - 2)
    let alert = TrayUpdates.alert("Tray 1.2 is available", "New in this release.", offer: true)
    precondition(alert.buttons.map(\.title) == ["Update & Relaunch", "Later"])
    precondition(alert.buttons[1].keyEquivalent == "\u{1b}")
    print("PASS menu action and offer, Later and Escape")

    func tag(_ version: String) -> Data {
      Data("{\"tag_name\":\"v\(version)\",\"draft\":false,\"prerelease\":false}".utf8)
    }
    for version in ["1.0", "1.1", "1.1.0"] {
      let current = try await UpdateFeed(fetch: { _,_ in (200, tag(version)) }).check(version:"1.1",build:5)
      precondition(current == nil)
    }
    let none = try await UpdateFeed(fetch: { url,_ in
      url.lastPathComponent == "latest" ? (404, Data()) : (200, Data("[]".utf8))
    }).check(version:"1.1", build:5)
    precondition(none == nil)
    for result in [(403, Data()), (404, Data()), (200, tag("../bad")), (200, Data("{}".utf8))] {
      await reject { _ = try await UpdateFeed(fetch: { _,_ in result }).check(version:"1.1", build:5) }
    }
    print("PASS empty, current, older, invalid version, missing repository, API failure")
    let app = base.appendingPathComponent("Tray.app")
    let info = app.appendingPathComponent("Contents/Info.plist")
    try fm.createDirectory(at: info.deletingLastPathComponent(), withIntermediateDirectories: true)
    func plist(_ version: String, _ build: String) throws -> Data {
      try PropertyListSerialization.data(fromPropertyList: [
        "CFBundleIdentifier":UpdatePackage.identifier, "CFBundleExecutable":"Tray",
        "CFBundleVersion":build,"CFBundleShortVersionString":version,
        "CFBundlePackageType":"APPL", "LSUIElement":true, "CFBundleName":"Tray"
      ], format:.xml,options:0)
    }
    let old = try plist("1.1","5")
    try old.write(to:info)
    let key = Curve25519.Signing.PrivateKey()
    let publicKey = key.publicKey.rawRepresentation
    let encoder = JSONEncoder()
    func package(_ files: [String:Data]) throws -> (UpdatePackage, Data, Data) {
      let source = try encoder.encode(files)
      let release = UpdatePackage(product:UpdatePackage.identifier, version:"1.10", build:6,
        notes:"New in this release.", digest:Data(SHA256.hash(data:source)))
      let message = try encoder.encode(release)
      let signed = try encoder.encode(UpdatePackage.Envelope(message:message, signature:key.signature(for:message)))
      return (release, source, signed)
    }
    var files = ["Info.plist":try plist("1.10","6")]
    for file in UpdatePackage.resources { files["Resources/"+file] = Data([1,2,3]) }
    files["Sources/App.swift"] = Data("""
      import AppKit
      @main struct App {
        @MainActor static func main() {
          let app = NSApplication.shared
          app.setActivationPolicy(.accessory)
          Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { _ in exit(0) }
          app.run()
        }
      }
      """.utf8)
    let (_, source, signed) = try package(files)
    var calls = [String]()
    let feed = UpdateFeed(fetch: { url,_ in
      calls.append(url.lastPathComponent)
      switch url.lastPathComponent {
      case "latest": return (200, tag("1.10"))
      case "Tray-update.json": return (200, signed)
      case "Tray-source.json": return (200, source)
      default: fatalError()
      }
    },key:publicKey)
    let release = try await feed.check(version:"1.1",build:5)!
    precondition(calls == ["latest","Tray-update.json"])
    let download = try await feed.source(for:release)
    precondition(download == source && calls.last == "Tray-source.json")
    await reject { _ = try UpdatePackage.verify(signed, version:"1.10",installedBuild:5) }
    await reject { _ = try UpdatePackage.verify(signed, version:"1.10",installedBuild:6,key:publicKey) }
    await reject { _ = try UpdatePackage.verify(signed, version:"1.2",installedBuild:5,key:publicKey) }
    await reject { _ = try release.files(source + Data([0])) }
    for path in ["../elsewhere", "Sources/../Bad.swift", "build.sh"] {
      let (bad, data, _) = try package(files.merging([path:Data()]) { a,_ in a })
      await reject { _ = try bad.files(data) }
    }
    print("PASS explicit source download, signature, digest, version, rollback and path checks")
    func assertOriginal() throws {
      let data = try Data(contentsOf:info)
      let items = try fm.contentsOfDirectory(atPath:base.path)
      precondition(data == old && items == ["Tray.app"])
    }
    var broken = files
    broken["Sources/App.swift"] = Data("not Swift".utf8)
    let (invalid, payload, _) = try package(broken)
    do {
      try await UpdateInstall(app:app,release:invalid,installedBuild:5).install(payload) { _ in fatalError() }
      fatalError("Broken build installed")
    } catch UpdateError.build {}
    try assertOriginal()
    let wrongBuild = UpdateInstall(app:app,release:release,installedBuild:4)
    await reject { try await wrongBuild.install(download) { _ in fatalError() } }
    try assertOriginal()
    let installer = UpdateInstall(app:app,release:release,installedBuild:5)
    do {
      try await installer.install(download) { _ in false }
      fatalError("Failed launch did not roll back")
    } catch UpdateError.launch {}
    try assertOriginal()
    print("PASS failed build and failed launch preserve original and clean up staging")
    try await installer.install(download) { url in await UpdateInstall.relaunch(url) }
    let installed = try Data(contentsOf:info)
    precondition(installed == files["Info.plist"])
    print("PASS build, sign, atomic replacement and real relaunch of temporary accessory app")
    if CommandLine.arguments.contains("--live") {
      let result = try await UpdateFeed().check(version:"1.1", build:5)
      print("PASS live GitHub check",result?.version ?? "no new release")
    }
  }
}
#endif
