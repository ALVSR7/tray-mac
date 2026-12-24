import AppKit
import ImageIO
import UniformTypeIdentifiers

// Identity includes the file revision: don't send a new file that reused an old name.
struct Original: Codable, Hashable {
  let url: URL
  let inode: UInt64
  let size: Int64
  let seconds: Int
  let nanos: Int

  init?(_ url: URL) {
    var s = stat()
    guard lstat(url.path, &s) == 0, (s.st_mode & S_IFMT) == S_IFREG else { return nil }
    self.url = url
    inode = s.st_ino
    size = s.st_size
    seconds = s.st_mtimespec.tv_sec
    nanos = s.st_mtimespec.tv_nsec
  }
  var current: Bool { Original(url) == self }
  // The same path can be spelled two ways (/var and /private/var), so compare the file itself.
  func isSameFile(as other: Original) -> Bool {
    inode == other.inode && size == other.size && seconds == other.seconds && nanos == other.nanos
      && url.lastPathComponent == other.url.lastPathComponent
  }
  func thumbnail(limit: Int = 480) -> CGImage? {
    guard size > 0, current,
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      CGImageSourceGetStatus(source) == .statusComplete,
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: limit,
          kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary),
      CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
      current
    else { return nil }
    return image
  }
}

struct Incoming {
  let file: Original
  let image: CGImage
}

struct Folders {
  let mac: URL
  let downloads: URL
  var shared: Bool { mac.standardizedFileURL.path == downloads.standardizedFileURL.path }
  var locations: [URL] { shared ? [downloads] : [mac, downloads] }
  func label(for url: URL) -> String {
    if !shared && mac.lastPathComponent == downloads.lastPathComponent {
      return url.deletingLastPathComponent().lastPathComponent + "/" + url.lastPathComponent
    }
    return url.lastPathComponent
  }
  static var standard: Folders {
    let fm = FileManager.default
    let value =
      UserDefaults.standard.persistentDomain(forName: "com.apple.screencapture")?["location"]
      as? String
    let desktop = fm.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    let location = value.map { ($0 as NSString).expandingTildeInPath }.flatMap { path in
      path.hasPrefix("/") ? URL(fileURLWithPath: path, isDirectory: true) : nil
    }
    return Folders(
      mac: (location ?? desktop).standardizedFileURL,
      downloads: fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0].standardizedFileURL)
  }
  enum Kind { case mac, drop }
  private func attribute(_ url: URL, _ key: String) -> String? {
    var buffer = [UInt8](repeating: 0, count: 2048)
    let count = getxattr(url.path, key, &buffer, buffer.count, 0, XATTR_NOFOLLOW)
    return count < 0 ? nil : String(decoding: buffer.prefix(count), as: UTF8.self)
  }
  private func agent(_ url: URL) -> String {
    let quarantine = attribute(url, "com.apple.quarantine")?.lowercased().split(
      separator: ";", omittingEmptySubsequences: false)
    return (quarantine?.count ?? 0) > 2 ? String(quarantine![2]) : ""
  }
  private static let dropAgents = [
    "sharingd", "airdrop", "com.apple.sharingd", "com.apple.airdrop",
  ]
  func confirmedDrop(_ url: URL) -> Bool {
    Self.dropAgents.contains(agent(url))
  }
  func classify(_ url: URL, in folder: URL) -> Kind? {
    let name = url.deletingPathExtension().lastPathComponent.lowercased()
    let agent = agent(url)
    if folder.path == downloads.path && Self.dropAgents.contains(agent) {
      return .drop
    }
    if folder.path == mac.path && attribute(url, "com.apple.metadata:kMDItemIsScreenCapture") != nil
    {
      return .mac
    }
    guard agent.isEmpty else { return nil }
    if folder.path == mac.path && (name.hasPrefix("screenshot ") || name.hasPrefix("screen shot "))
    {
      return .mac
    }
    // Same-account transfers can lack quarantine metadata. Keep this fallback narrow.
    if folder.path == downloads.path
      && (name.hasPrefix("screenshot ")
        || (["png", "heic", "heif", "jpeg", "jpg"].contains(url.pathExtension.lowercased())
          && name.range(of: "^img_[0-9]{4,}([ _()-].*)?$", options: .regularExpression) != nil))
    {
      return .drop
    }
    return nil
  }
}

// Confine directory snapshots, decoding, and coalescing to one background queue.
final class Intake {
  let folders: Folders
  let receivedDrop: (Set<Original>, Double) -> Void
  private var downloadPaths: Set<URL>?
  let deliver: ([Incoming], Bool) -> Void
  let unavailable: (URL) -> Void
  let removed: ([Original]) -> Void
  private let queue = DispatchQueue(label: "local.zach.Tray.intake", qos: .userInitiated)
  private var sources = [DispatchSourceFileSystemObject]()
  private var known = [URL: [URL: Original]]()
  private var candidates = [URL: (file: Original, since: Double, started: Double, folder: URL)]()
  private var ready = [Incoming]()
  private var expected = [Original]()
  private var lastDrop = 0.0
  private var scheduled = false
  private var running = false
  private var now: Double { ProcessInfo.processInfo.systemUptime }
  init(
    folders: Folders, unavailable: @escaping (URL) -> Void, removed: @escaping ([Original]) -> Void,
    receivedDrop: @escaping (Set<Original>, Double) -> Void = { _, _ in },
    deliver: @escaping ([Incoming], Bool) -> Void
  ) {
    self.folders = folders
    self.unavailable = unavailable
    self.removed = removed
    self.receivedDrop = receivedDrop
    self.deliver = deliver
  }
  func start(onReady: @escaping () -> Void = {}) {
    queue.async { [self] in
      guard !running else { return }
      running = true
      for folder in folders.locations {
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else {
          unavailable(folder)
          continue
        }
        let source = DispatchSource.makeFileSystemObjectSource(
          fileDescriptor: fd, eventMask: [.write, .rename, .delete, .revoke], queue: queue)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in
          guard let self, self.running else { return }
          let event = source
          if !event.data.intersection([.rename, .delete, .revoke]).isEmpty {
            event.cancel()
            self.unavailable(folder)
          } else {
            self.scan(folder)
          }
        }
        sources.append(source)
        source.resume()
        scan(folder)
      }
      onReady()
    }
  }
  // Files coming back from the Trash are already in the Inbox, so they are not new arrivals.
  func expect(_ files: [Original]) {
    queue.async { [self] in expected += files }
  }
  func stop() {
    queue.async { [self] in
      running = false
      sources.forEach { $0.cancel() }
      sources = []
    }
  }
  deinit { sources.forEach { $0.cancel() } }
  private func scan(_ folder: URL) {
    guard
      let entries = try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    else {
      unavailable(folder)
      return
    }
    // Look only at newly added Downloads entries, including non-images. Never
    // use a filename guess to dismiss a window, or wait for thumbnail decoding.
    if folder.path == folders.downloads.path {
      let paths = Set(entries.map(\.absoluteURL))
      if let previous = downloadPaths {
        let time = now
        let added = paths.subtracting(previous).filter { url in
          guard !expected.isEmpty, let file = Original(url) else { return true }
          return !expected.contains { $0.isSameFile(as: file) }
        }
        let tagged = added.filter(folders.confirmedDrop)
        let arrivals = Set(tagged.compactMap(Original.init))
        if !arrivals.isEmpty { receivedDrop(arrivals, time) }
        // A directory notification can precede the transfer marker.
        let unmarked = added.subtracting(tagged)
        if !unmarked.isEmpty {
          queue.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, self.running else { return }
            let late = Set(unmarked.filter(self.folders.confirmedDrop).compactMap(Original.init))
            if !late.isEmpty { self.receivedDrop(late, time) }
          }
        }
      }
      downloadPaths = paths
    }
    var snapshot = [URL: Original]()
    for entry in entries
    where ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "webp", "avif"].contains(
      entry.pathExtension.lowercased())
    {
      let url = entry.absoluteURL
      snapshot[url] = Original(url)
    }
    let previous = known.updateValue(snapshot, forKey: folder)
    guard let previous else { return }  // Never surface existing Desktop or Downloads contents.
    let gone = previous.compactMap { url, file in snapshot[url] != file ? file : nil }
    if !gone.isEmpty { removed(gone) }
    for (url, file) in snapshot where previous[url] != file {
      if let index = expected.firstIndex(where: { $0.isSameFile(as: file) }) {
        expected.remove(at: index)
        continue
      }
      candidates[url] = (file, now, now, folder)
    }
    schedule()
  }
  private func schedule() {
    guard !scheduled, !candidates.isEmpty || !ready.isEmpty else { return }
    scheduled = true
    queue.asyncAfter(deadline: .now() + 0.09) { [weak self] in self?.settle() }
  }
  private func settle() {
    scheduled = false
    guard running else { return }
    // Prefer deterministic ordering when several captures finish together.
    for (url, entry) in candidates.sorted(by: {
      $0.key.lastPathComponent.localizedStandardCompare($1.key.lastPathComponent)
        == .orderedAscending
    }) {
      guard let file = Original(url), now - entry.started < 30 else {
        candidates[url] = nil
        continue
      }
      let folder = entry.folder
      if file != entry.file {
        candidates[url] = (file, now, entry.started, folder)
        known[folder]?[url] = file
        continue
      }
      guard now - entry.since >= 0.085 else { continue }
      guard let kind = folders.classify(url, in: folder) else {
        if now - entry.since > 1.5 { candidates[url] = nil }
        continue
      }
      guard let preview = file.thumbnail() else { continue }
      candidates[url] = nil
      let item = Incoming(file: file, image: preview)
      if kind == .mac {
        deliver([item], false)
      } else {
        ready.removeAll { $0.file.url == url }
        ready.append(item)
        lastDrop = now
      }
    }
    if !ready.isEmpty && now - lastDrop >= 0.45 {
      let group = ready.filter { $0.file.current }.sorted {
        $0.file.url.lastPathComponent.localizedStandardCompare($1.file.url.lastPathComponent)
          == .orderedAscending
      }
      ready = []
      if !group.isEmpty { deliver(group, true) }
    }
    schedule()
  }
}
