import Foundation

struct UpdateFeed {
  struct Tag: Decodable {
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
  }
  typealias Fetch = (URL, Int) async throws -> (Int, Data)
  private static let api = URL(string: "https://api.github.com/repos/zachpogrob/tray-mac/releases")!
  private static let assets = URL(string: "https://github.com/zachpogrob/tray-mac/releases/download")!
  private let fetch: Fetch
  private let key: Data

  init(fetch: @escaping Fetch = UpdateFeed.download, key: Data = UpdatePackage.publicKey) {
    self.fetch = fetch
    self.key = key
  }

  static func download(_ url: URL, limit: Int) async throws -> (Int, Data) {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 15
    config.timeoutIntervalForResource = 90
    config.httpShouldSetCookies = false
    config.urlCredentialStorage = nil
    let session = URLSession(configuration: config)
    defer { session.finishTasksAndInvalidate() }
    var request = URLRequest(url: url)
    request.setValue("Tray-Mac-Updater", forHTTPHeaderField: "User-Agent")
    let (file, response) = try await session.download(for: request)
    defer { try? FileManager.default.removeItem(at: file) }
    guard let http = response as? HTTPURLResponse, http.url?.scheme == "https" else {
      throw UpdateError.feed
    }
    guard http.statusCode == 200 else { return (http.statusCode, Data()) }
    guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit else {
      throw UpdateError.invalid
    }
    return (200, try Data(contentsOf: file))
  }

  private func asset(_ name: String, version: String, limit: Int) async throws -> Data {
    let url = Self.assets.appendingPathComponent("v" + version).appendingPathComponent(name)
    let (status, data) = try await fetch(url, limit)
    guard status == 200 else { throw UpdateError.feed }
    return data
  }

  func check(version: String, build: Int) async throws -> UpdatePackage? {
    let (status, body) = try await fetch(Self.api.appendingPathComponent("latest"), 512_000)
    if status == 404 {
      // A repository with no releases also returns 404. Don't hide a missing repository or API error.
      let (code, list) = try await fetch(Self.api.appending(queryItems: [.init(name: "per_page", value: "1")]), 512_000)
      guard code == 200, let tags = try? JSONDecoder().decode([Tag].self, from: list),
        tags.allSatisfy({ $0.prerelease || $0.draft }) else { throw UpdateError.feed }
      return nil
    }
    guard status == 200, let tag = try? JSONDecoder().decode(Tag.self, from: body),
      !tag.draft, !tag.prerelease, tag.tag_name.first == "v" else { throw UpdateError.feed }
    let candidate = String(tag.tag_name.dropFirst())
    guard try UpdatePackage.components(version).lexicographicallyPrecedes(UpdatePackage.components(candidate))
      else { return nil }
    let data = try await asset(UpdatePackage.manifestName, version: candidate, limit: 32_768)
    return try UpdatePackage.verify(data, version: candidate, installedBuild: build, key: key)
  }

  func source(for release: UpdatePackage) async throws -> Data {
    try await asset(UpdatePackage.sourceName, version: release.version, limit: UpdatePackage.maxSource)
  }
}
