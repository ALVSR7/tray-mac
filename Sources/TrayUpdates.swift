import AppKit

@MainActor final class TrayUpdates: NSObject {
  private(set) var installing = false
  private var busy = false
  private var progress: NSPanel?
  private let status = NSTextField(labelWithString: "")

  @objc func check() {
    NSApp.activate()
    guard !busy else { progress?.makeKeyAndOrderFront(nil); return }
    busy = true
    Task { await run() }
  }

  private func showProgress(_ message: String) {
    status.stringValue = message
    if progress != nil { return }
    let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 296, height: 82),
                         styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isReleasedWhenClosed = false
    window.hidesOnDeactivate = false
    let spinner = NSProgressIndicator()
    spinner.style = .spinning
    spinner.controlSize = .small
    spinner.startAnimation(nil)
    status.font = .systemFont(ofSize: 13, weight: .medium)
    let row = NSStackView(views: [spinner, status])
    row.spacing = 10
    row.translatesAutoresizingMaskIntoConstraints = false
    let content = window.contentView!
    content.addSubview(row)
    NSLayoutConstraint.activate([
      row.centerXAnchor.constraint(equalTo: content.centerXAnchor),
      row.centerYAnchor.constraint(equalTo: content.centerYAnchor)
    ])
    window.center()
    window.makeKeyAndOrderFront(nil)
    progress = window
  }

  private func hideProgress() {
    progress?.orderOut(nil)
    progress = nil
  }

  static func alert(_ title: String, _ detail: String, offer: Bool = false) -> NSAlert {
    let dialog = NSAlert()
    dialog.messageText = title
    dialog.informativeText = detail
    dialog.addButton(withTitle: offer ? "Update & Relaunch" : "OK")
    if offer { dialog.addButton(withTitle: "Later").keyEquivalent = "\u{1b}" }
    return dialog
  }

  private func run() async {
    defer { busy = false; installing = false; hideProgress() }
    let feed = UpdateFeed()
    do {
      guard let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
        let number = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
        let build = Int(number) else { throw UpdateError.invalid }
      showProgress("Checking for updates…")
      let result = try await feed.check(version: version, build: build)
      hideProgress()
      guard let release = result else {
        Self.alert("You’re up to date", "Tray \(version) is the latest version available.").runModal()
        return
      }
      let detail = [release.notes, "Tray will build the update on this Mac and reopen."]
        .filter { !$0.isEmpty }.joined(separator: "\n\n")
      let offer = Self.alert("Tray \(release.version) is available", detail, offer: true)
      guard offer.runModal() == .alertFirstButtonReturn else { return }
      showProgress("Downloading update…")
      let data = try await feed.source(for: release)
      showProgress("Building Tray \(release.version)…")
      let installer = UpdateInstall(app: Bundle.main.bundleURL, release: release, installedBuild: build)
      installing = true
      try await installer.install(data) { url in
        self.showProgress("Reopening Tray…")
        return await UpdateInstall.relaunch(url)
      }
      installing = false
      NSApp.terminate(nil)
    } catch {
      installing = false
      hideProgress()
      let reason = (error as? UpdateError) ?? .feed
      Self.alert("Couldn’t update Tray", reason.localizedDescription).runModal()
    }
  }
}
