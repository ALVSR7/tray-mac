import CryptoKit
import Foundation

enum UpdateError: LocalizedError {
  case feed, invalid, tools, build, location, launch, recovery(URL)
  var errorDescription: String? {
    switch self {
    case .feed: return "Couldn’t reach Tray’s releases on GitHub. Try again later."
    case .invalid: return "Tray couldn’t verify this update. Your app hasn’t changed."
    case .tools: return "Install or update Xcode Command Line Tools, then try again."
    case .build: return "The new version didn’t build. You can keep using this version."
    case .location: return "Tray needs a writable Applications folder to update. Move it to your home Applications folder and reopen it."
    case .launch: return "The new version didn’t open. Your previous version is still in place."
    case .recovery(let url): return "Couldn’t restore Tray automatically. Your previous app is at \(url.path)."
    }
  }
}

struct UpdatePackage: Codable {
  // Only the release tool has access to the matching Keychain item.
  static let publicKey = Data(base64Encoded: "JGAlpToHpB7ckvQ3t9Dxq5CgH5p7gLdUpwvN5l0Z6O4=")!
  #if UPDATE_TESTS
    static let identifier = "org.example.TrayUpdateFixture"
  #else
    static let identifier = "local.zach.ScreenshotTray"
  #endif
  static let manifestName = "Tray-update.json"
  static let sourceName = "Tray-source.json"
  static let maxSource = 16 * 1024 * 1024
  static let resources = ["Tray.icns", "Tour/bridge.jpg", "Tour/p3.jpg", "Tour/p4.jpg", "Tour/p5.jpg"]
  struct Envelope: Codable { let message: Data; let signature: Data }
  let product: String
  let version: String
  let build: Int
  let notes: String
  let digest: Data

  static func components(_ version: String) throws -> [Int] {
    let parts = version.split(separator: ".", omittingEmptySubsequences: false)
    guard (2...3).contains(parts.count) else { throw UpdateError.invalid }
    let numbers = try parts.map { part -> Int in
      guard let n = Int(part), n >= 0, n < 1_000_000, String(n) == part else {
        throw UpdateError.invalid
      }
      return n
    }
    return numbers.count == 2 ? numbers + [0] : numbers
  }

  static func verify(_ data: Data, version: String, installedBuild: Int,
                     key: Data = publicKey) throws -> Self {
    let decoder = JSONDecoder()
    guard data.count <= 32_768,
      let envelope = try? decoder.decode(Envelope.self, from: data),
      let verifier = try? Curve25519.Signing.PublicKey(rawRepresentation: key),
      verifier.isValidSignature(envelope.signature, for: envelope.message),
      let release = try? decoder.decode(Self.self, from: envelope.message),
      release.product == identifier, release.version == version, release.build > installedBuild,
      release.digest.count == 32, release.notes.count <= 700
    else { throw UpdateError.invalid }
    _ = try components(version)
    return release
  }

  // No archive extraction, links, executable scripts, or build instructions from the network.
  func files(_ source: Data) throws -> [String: Data] {
    guard source.count <= Self.maxSource, Data(SHA256.hash(data: source)) == digest,
      let files = try? JSONDecoder().decode([String: Data].self, from: source),
      let info = files["Info.plist"],
      let plist = try? PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any],
      plist["CFBundleIdentifier"] as? String == product, plist["CFBundleExecutable"] as? String == "Tray",
      plist["CFBundleShortVersionString"] as? String == version,
      plist["CFBundleVersion"] as? String == String(build), files["Sources/App.swift"] != nil
    else { throw UpdateError.invalid }
    let assets = Set(Self.resources.map { "Resources/" + $0 } + ["Info.plist"])
    guard assets.isSubset(of: files.keys), files.keys.allSatisfy({ path in
      assets.contains(path) || path.range(of: #"\ASources/[A-Za-z][A-Za-z0-9_]*\.swift\z"#, options: .regularExpression) != nil
    }) else { throw UpdateError.invalid }
    return files
  }
}
