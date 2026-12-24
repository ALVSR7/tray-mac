import AppKit
import ImageIO
import UniformTypeIdentifiers

// Never derive clipboard pixels from the display image. Offer the source UTI
// first, then a lossless compatibility representation, then the file itself.
enum Transfer {
  struct Payload: Sendable {
    let file: Original
    let type: String
    let bytes: Data
    var png: Data?
  }
  static func object(_ file: Original) -> Payload? {
    guard file.current, let bytes = try? Data(contentsOf: file.url),
      file.current, let source = CGImageSourceCreateWithData(bytes as CFData, nil),
      let type = CGImageSourceGetType(source) as String?,
      CGImageSourceGetStatus(source) == .statusComplete
    else { return nil }
    var item = Payload(file: file, type: type, bytes: bytes)
    if type != UTType.png.identifier, let full = CGImageSourceCreateImageAtIndex(source, 0, nil) {
      let png = NSMutableData()
      if let writer = CGImageDestinationCreateWithData(
        png, UTType.png.identifier as CFString, 1, nil)
      {
        let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let orientation = metadata?[kCGImagePropertyOrientation as String] as? Int ?? 1
        CGImageDestinationAddImage(
          writer, full, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        if CGImageDestinationFinalize(writer) { item.png = png as Data }
      }
    }
    return item
  }
  static func prepare(_ files: [Original]) -> [Payload]? {
    guard !files.isEmpty else { return nil }
    var items = [Payload]()
    for file in files {
      guard !Task.isCancelled, let item = autoreleasepool(invoking: { object(file) }) else { return nil }
      items.append(item)
    }
    return items
  }
  @discardableResult
  @MainActor static func write(
    _ payloads: [Payload], to board: NSPasteboard, ifUnchanged change: Int? = nil
  ) -> Bool {
    var items = [NSPasteboardItem]()
    for p in payloads {
      let item = NSPasteboardItem()
      guard p.file.current, item.setData(p.bytes, forType: .init(p.type)) else { return false }
      if let png = p.png { item.setData(png, forType: .png) }
      guard item.setString(p.file.url.absoluteString, forType: .fileURL) else { return false }
      items.append(item)
    }
    guard !items.isEmpty else { return false }
    // Building pasteboard items for a large batch can outlast a newer copy in another app.
    if let change, board.changeCount != change { return false }
    board.clearContents()
    return board.writeObjects(items)
  }
}

struct Shot: Identifiable {
  let id: Int
  let file: Original
  let preview: NSImage
  let phone: Bool
  init(_ incoming: Incoming, id: Int, phone: Bool) {
    self.id = id
    self.phone = phone
    file = incoming.file
    preview = NSImage(cgImage: incoming.image, size: .zero)
  }
}
struct History {
  struct Record: Codable {
    let phone: Bool
    let files: [Original]
    var receivedAt: Date?
  }
  let defaults: UserDefaults
  static let key = "history.v1"
  static let limit = 200
  func save(_ groups: [Batch]) {
    let records = groups.map {
      Record(phone: $0.phone, files: $0.shots.map(\.file), receivedAt: $0.receivedAt)
    }
    if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Self.key) }
  }
  func restore() -> [([Incoming], Bool, Date?)] {
    guard let data = defaults.data(forKey: Self.key),
      let records = try? JSONDecoder().decode([Record].self, from: data)
    else { return [] }
    return records.compactMap { record in
      let items = record.files.compactMap { file in
        file.thumbnail().map { Incoming(file: file, image: $0) }
      }
      return items.isEmpty ? nil : (items, record.phone, record.receivedAt)
    }
  }
}
struct Batch: Identifiable {
  var id: Int
  let phone: Bool
  var shots: [Shot]
  let receivedAt: Date?
  // Inbox rows only: AirDrops of one photo each, shown together.
  var loose = false
  // Mac tiles and single photos share a row, never a copy or drag action.
  var isBatch: Bool { phone && shots.count > 1 && !loose }
}
