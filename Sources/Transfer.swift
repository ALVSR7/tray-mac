import AppKit
import ImageIO
import UniformTypeIdentifiers

// Converting a photo to PNG can take half a second, so it never holds up a copy. It runs in the
// background and is handed over only when an app asks for that format.
final class PNGPromise: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
  private static let queue: OperationQueue = {
    let q = OperationQueue()
    q.maxConcurrentOperationCount = 3
    q.qualityOfService = .userInitiated
    return q
  }()
  private let work: BlockOperation
  private let box: Box
  private final class Box: @unchecked Sendable { var png: Data? }
  init(_ file: Original, eager: Bool) {
    let box = Box()
    self.box = box
    work = BlockOperation {
      autoreleasepool {
        guard file.current, let bytes = try? Data(contentsOf: file.url), file.current else { return }
        box.png = Transfer.png(bytes)
      }
    }
    super.init()
    if eager { Self.queue.addOperation(work) }
  }
  var value: Data? {
    if !work.isExecuting && !work.isFinished && !Self.queue.operations.contains(work) {
      Self.queue.addOperation(work)
    }
    work.waitUntilFinished()
    return box.png
  }
  func pasteboard(
    _ board: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType
  ) {
    if let png = value { item.setData(png, forType: type) }
  }
}

// Never derive clipboard pixels from the display image. Offer the source UTI
// first, then a lossless compatibility representation, then the file itself.
enum Transfer {
  // Past this many, PNGs are made only on request, to keep memory in check.
  static let eagerLimit = 6
  struct Payload: Sendable {
    let file: Original
    let type: String
    let bytes: Data
    var png: PNGPromise?
  }
  static func png(_ bytes: Data) -> Data? {
    guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
      let full = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    let png = NSMutableData()
    guard
      let writer = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
    let orientation = metadata?[kCGImagePropertyOrientation as String] as? Int ?? 1
    CGImageDestinationAddImage(
      writer, full, [kCGImagePropertyOrientation: orientation] as CFDictionary)
    return CGImageDestinationFinalize(writer) ? png as Data : nil
  }
  static func object(_ file: Original, eager: Bool = true) -> Payload? {
    guard file.current, let bytes = try? Data(contentsOf: file.url),
      file.current, let source = CGImageSourceCreateWithData(bytes as CFData, nil),
      let type = CGImageSourceGetType(source) as String?,
      CGImageSourceGetStatus(source) == .statusComplete
    else { return nil }
    var item = Payload(file: file, type: type, bytes: bytes)
    if type != UTType.png.identifier { item.png = PNGPromise(file, eager: eager) }
    return item
  }
  static func prepare(_ files: [Original]) -> [Payload]? {
    guard !files.isEmpty else { return nil }
    let eager = files.count <= eagerLimit
    var items = [Payload]()
    for file in files {
      guard !Task.isCancelled,
        let item = autoreleasepool(invoking: { object(file, eager: eager) })
      else { return nil }
      items.append(item)
    }
    return items
  }
  static func paths(_ files: [URL]) -> String {
    let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-./,:@%+=~"))
    return files.map { url in
      url.path.unicodeScalars.map { c in
        plain.contains(c) || !c.isASCII ? String(c) : "\\" + String(c)
      }.joined()
    }.joined(separator: " ") + " "
  }
  @discardableResult
  @MainActor static func write(
    _ payloads: [Payload], to board: NSPasteboard, ifUnchanged change: Int? = nil
  ) -> Bool {
    var items = [NSPasteboardItem]()
    for p in payloads {
      let item = NSPasteboardItem()
      guard p.file.current, item.setData(p.bytes, forType: .init(p.type)) else { return false }
      if let png = p.png { item.setDataProvider(png, forTypes: [.png]) }
      guard item.setString(p.file.url.absoluteString, forType: .fileURL) else { return false }
      items.append(item)
    }
    guard !items.isEmpty else { return false }
    // A terminal pastes text only, and takes one image at most. These are the words it would get
    // from dragging the files in, so a whole batch pastes too. One image alone needs no help.
    if payloads.count > 1 { items[0].setString(paths(payloads.map(\.file.url)), forType: .string) }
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
  let id: Int
  let phone: Bool
  var shots: [Shot]
  let receivedAt: Date?
  // A pair of Mac tiles shares a row, never a copy or drag action.
  var isBatch: Bool { phone && shots.count > 1 }
}
